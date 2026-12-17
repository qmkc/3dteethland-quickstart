# One-click setup for Windows: installs everything this project needs into a
# project-local, isolated environment (its own micromamba env under
# .\.runtime\, its own Python/CUDA build tools inside that env) so it does
# NOT touch any system Python or system CUDA toolkit you might already have
# for other projects.
#
# The ONE thing this script cannot make project-local is the C++ compiler
# (MSVC): CUDA's nvcc on Windows must call a system-registered Visual Studio
# "cl.exe", there is no portable/project-local alternative (this is a
# Windows+CUDA limitation, not a choice this script makes). If it's missing,
# this script installs "Visual Studio Build Tools" (just the C++ workload,
# not the full Visual Studio IDE) system-wide via winget. It is the standard,
# official way to get a Windows CUDA toolchain, and it's fully uninstallable
# later from "Add or remove programs" like any other app -- it does not
# conflict with other Python/micromamba/CUDA setups you may have.
#
# Usage (run from anywhere, paths below are resolved to the repo root):
#   .\scripts\install.ps1
#
# Safe to re-run: every step skips itself if already done.

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"  # Invoke-WebRequest's progress bar makes large downloads extremely slow on Windows PowerShell 5.1
$ProjectRoot = Split-Path $PSScriptRoot -Parent
Set-Location $ProjectRoot

$RuntimeDir    = Join-Path $ProjectRoot ".runtime"
$MambaRoot     = Join-Path $RuntimeDir "micromamba"
$MicromambaExe = Join-Path $RuntimeDir "micromamba.exe"
$EnvName       = "3dteethland"
$env:MAMBA_ROOT_PREFIX = $MambaRoot

Write-Host "=== 1/7: 檢查 git ==="
# Not using winget here: it ships by default on Windows 11, but Windows 10
# only has it if "App Installer" happened to be updated via the Store, which
# isn't guaranteed on an older/unpatched machine -- so this downloads the
# official installer directly instead, which works the same on Windows 10 and 11.
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host "找不到 git，下載官方安裝程式..."
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/git-for-windows/git/releases/latest"
    $asset = $release.assets | Where-Object { $_.name -match "64-bit\.exe$" } | Select-Object -First 1
    $gitInstaller = Join-Path $env:TEMP $asset.name
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $gitInstaller
    Start-Process -FilePath $gitInstaller -ArgumentList "/VERYSILENT /NORESTART /NOCANCEL /SP- /SUPPRESSMSGBOXES" -Wait
    Remove-Item $gitInstaller
    $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "User")
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        Write-Warning "git 安裝完成，但這個視窗的 PATH 還沒更新 -- 請關閉目前的 PowerShell 視窗，重新開一個再執行一次 .\install.ps1。"
        exit 1
    }
} else {
    Write-Host "git 已安裝: $(git --version)"
}

Write-Host ""
Write-Host "=== 2/7: 檢查 NVIDIA GPU，決定 torch / CUDA 版本組合 ==="
if (-not (Get-Command nvidia-smi -ErrorAction SilentlyContinue)) {
    Write-Error "找不到 nvidia-smi，代表這台電腦沒有 NVIDIA 顯示卡驅動。這個專案的核心運算（pointops）是 CUDA-only，沒有 NVIDIA GPU 無法執行。請確認：1) 這台電腦有獨立 NVIDIA 顯卡 2) 已安裝官方 NVIDIA 驅動程式。"
    exit 1
}
$gpuLine = (nvidia-smi --query-gpu=name,compute_cap --format=csv,noheader | Select-Object -First 1)
$gpuName, $computeCap = $gpuLine -split ",\s*"
Write-Host "偵測到 GPU: $gpuName (compute capability $computeCap)"
$isNewGpu = [double]$computeCap -ge 9.0

# $torchSpec/$cudaTag pin exactly what we will both (a) pip-install torch as,
# and (b) install matching conda-forge cuda-nvcc/cuda-cudart-dev as -- these
# two MUST be the same CUDA major.minor, otherwise building the project's own
# pointops CUDA extension fails with a "detected CUDA version mismatches the
# version used to compile PyTorch" error.
if ($isNewGpu) {
    Write-Host "偵測到較新的 GPU 架構 (compute capability $computeCap >= 9.0)，requirements.txt 釘住的 torch==2.3.0+cu121 不支援這張卡 (缺少對應的 CUDA kernel)。"
    # torch itself has newer wheels than this, but torch-scatter (a required
    # dependency, from data.pyg.org) stops publishing prebuilt wheels after
    # torch 2.7.1 -- so 2.7.1 is the newest torch version we can use that is
    # both new enough to support this GPU and still has a torch-scatter wheel.
    $torchSpec = "torch==2.7.1"
    $driverCudaVer = ((nvidia-smi) -join "`n" | Select-String -Pattern 'CUDA Version:\s*([0-9]+\.[0-9]+)').Matches[0].Groups[1].Value
    $major, $minor = $driverCudaVer -split '\.'
    $driverCudaTag = [int]"$major$minor"
    if ($driverCudaTag -ge 128) {
        $cudaTag = 128
    } elseif ($driverCudaTag -ge 126) {
        $cudaTag = 126
    } else {
        Write-Error "驅動只支援到 CUDA $driverCudaVer，但這張 GPU 架構需要 CUDA 12.6 以上的驅動程式才能執行 torch 2.7.1。請更新 NVIDIA 驅動程式後重新執行。"
        exit 1
    }
    Write-Host "驅動支援 CUDA $driverCudaVer，改裝 $torchSpec+cu$cudaTag"
} else {
    $torchSpec = $null  # use requirements.txt's own torch==2.3.0 pin as-is
    $cudaTag = 121
}
$cudaVer = "{0}.{1}" -f $cudaTag.ToString().Substring(0,2), $cudaTag.ToString().Substring(2)

Write-Host ""
Write-Host "=== 3/7: 檢查 / 安裝 C++ 編譯器 (Visual Studio Build Tools) ==="
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vcvars = $null
if (Test-Path $vswhere) {
    $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($vsPath) { $vcvars = Join-Path $vsPath "VC\Auxiliary\Build\vcvarsall.bat" }
}
if (-not $vcvars -or -not (Test-Path $vcvars)) {
    # Direct from Microsoft's stable bootstrapper URL (not winget -- same
    # reasoning as git above, this works identically on Windows 10 and 11).
    Write-Host "找不到含 C++ 工具的 Visual Studio，下載 Build Tools 安裝程式（只裝 C++ 元件，不是整個 IDE，約 5-10 分鐘）..."
    $buildToolsInstaller = Join-Path $env:TEMP "vs_buildtools.exe"
    Invoke-WebRequest -Uri "https://aka.ms/vs/17/release/vs_buildtools.exe" -OutFile $buildToolsInstaller
    Start-Process -FilePath $buildToolsInstaller -ArgumentList "--quiet --wait --norestart --nocache --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended" -Wait
    Remove-Item $buildToolsInstaller
    $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $vsPath) {
        Write-Error "Visual Studio Build Tools 安裝後仍找不到 C++ 工具，請手動執行一次 https://aka.ms/vs/17/release/vs_buildtools.exe 確認安裝過程沒有錯誤。"
        exit 1
    }
    $vcvars = Join-Path $vsPath "VC\Auxiliary\Build\vcvarsall.bat"
}
Write-Host "使用 vcvarsall.bat: $vcvars"

function Import-VCVarsEnv {
    param([string]$VcVarsPath)
    $tempFile = [System.IO.Path]::GetTempFileName()
    cmd.exe /c "`"$VcVarsPath`" x64 && set > `"$tempFile`"" | Out-Null
    Get-Content $tempFile | ForEach-Object {
        if ($_ -match '^([^=]+)=(.*)$') {
            [System.Environment]::SetEnvironmentVariable($matches[1], $matches[2], "Process")
        }
    }
    Remove-Item $tempFile
}
Import-VCVarsEnv -VcVarsPath $vcvars

Write-Host ""
Write-Host "=== 4/7: 安裝獨立的 micromamba 環境（裝在專案資料夾內，不影響系統） ==="
if (-not (Test-Path $MicromambaExe)) {
    New-Item -ItemType Directory -Force -Path $RuntimeDir | Out-Null
    Write-Host "下載 micromamba..."
    Invoke-WebRequest -Uri "https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-win-64" -OutFile $MicromambaExe
} else {
    Write-Host "獨立 micromamba 已存在於 $MicromambaExe，略過安裝。"
}

$envList = & $MicromambaExe env list
if (-not ($envList -match "\b$EnvName\b")) {
    Write-Host "建立虛擬環境 '$EnvName' (Python 3.10)..."
    & $MicromambaExe create -y -n $EnvName -c conda-forge python=3.10
} else {
    Write-Host "虛擬環境 '$EnvName' 已存在，略過建立。"
}

$envPython = Join-Path $MambaRoot "envs\$EnvName\python.exe"
$envScripts = Join-Path $MambaRoot "envs\$EnvName\Scripts"
$env:Path = "$envScripts;$(Join-Path $MambaRoot "envs\$EnvName");$env:Path"

Write-Host ""
Write-Host "=== 5/7: 安裝獨立的 CUDA $cudaVer 建置工具（裝在這個虛擬環境內，不是系統） ==="
# Pinned to $cudaVer (matching the torch build decided above): an unpinned
# cuda-nvcc always grabs conda-forge's latest release, which drifts ahead of
# whatever CUDA runtime torch itself was compiled against, and that mismatch
# breaks building pointops.
& $MicromambaExe install -y -n $EnvName -c conda-forge -c nvidia "cuda-nvcc=$cudaVer.*" "cuda-cudart-dev=$cudaVer.*" | Out-Null

Write-Host ""
Write-Host "=== 6/7: 安裝 Python 套件與編譯 CUDA 算子 ==="
& $envPython -m pip install --upgrade pip
if ($isNewGpu) {
    $reqNoTorch = Join-Path $RuntimeDir "requirements_no_torch.txt"
    Get-Content requirements.txt | Where-Object { $_ -notmatch '^--extra-index-url|^torch(audio|vision)?==|^torch==|^torch_scatter' } | Set-Content $reqNoTorch
    & $envPython -m pip install -r $reqNoTorch
    & $envPython -m pip install $torchSpec torchvision torchaudio --index-url "https://download.pytorch.org/whl/cu$cudaTag"
    $torchVer = & $envPython -c "import torch; print(torch.__version__.split('+')[0])"
    & $envPython -m pip install --force-reinstall --no-deps torch-scatter -f "https://data.pyg.org/whl/torch-$torchVer+cu$cudaTag.html"
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "torch-scatter 自動安裝失敗，可能是這個 torch 版本還沒有對應 wheel，請回報這個訊息。"
    }
    $env:TORCH_CUDA_ARCH_LIST = "$computeCap+PTX"
} else {
    & $envPython -m pip install -r requirements.txt
}

& $envPython -m pip install -v -e . --no-build-isolation

Write-Host ""
Write-Host "=== 7/7: 下載模型權重與範例資料 ==="
$ckptOk = (Test-Path "checkpoints\instseg_full.ckpt") -and (Test-Path "checkpoints\landmarks_full.ckpt") -and (Test-Path "checkpoints\3dteethseg_align_all.ckpt")
if (-not $ckptOk) {
    Write-Host "下載模型權重檔（約 430MB，來自 README 中的公開 Google Drive 資料夾）..."
    & $envPython -m pip install -q gdown
    New-Item -ItemType Directory -Force -Path checkpoints | Out-Null
    & $envPython -m gdown --folder "1MIPNtsM3rW_VAUtD8RBPOso1IxyJZgdF" -O checkpoints/ --continue
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "自動下載權重失敗（可能是 Google Drive 流量限制）。請手動從以下連結下載並放進 checkpoints\ 資料夾："
        Write-Warning "  https://drive.google.com/drive/folders/1MIPNtsM3rW_VAUtD8RBPOso1IxyJZgdF"
    }
    # gdown --folder nests the download inside a subfolder named after the
    # actual Drive folder (not flat into -O's target), so pull the .ckpt
    # files back up a level to where infer.py expects them.
    Get-ChildItem -Path checkpoints -Recurse -Filter *.ckpt | Where-Object { $_.DirectoryName -ne (Resolve-Path checkpoints).Path } | ForEach-Object {
        Move-Item $_.FullName -Destination "checkpoints\$($_.Name)" -Force
    }
    Get-ChildItem -Path checkpoints -Directory | Where-Object { (Get-ChildItem $_.FullName -Recurse -File).Count -eq 0 } | Remove-Item -Recurse -Force
} else {
    Write-Host "模型權重已存在，略過下載。"
}

if (-not (Test-Path "quickstart\input\teeth3ds_sample\01F4JV8X\01F4JV8X_upper.obj")) {
    Write-Host "下載公開範例掃描檔..."
    New-Item -ItemType Directory -Force -Path quickstart\input | Out-Null
    Invoke-WebRequest -Uri "https://osf.io/download/vr38s/" -OutFile quickstart\teeth3ds_sample.zip
    Expand-Archive -Path quickstart\teeth3ds_sample.zip -DestinationPath quickstart\input -Force
} else {
    Write-Host "範例掃描檔已存在，略過下載。"
}

Write-Host ""
Write-Host "安裝完成！執行 .\scripts\run.ps1 來測試推論。"
