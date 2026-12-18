# One-click setup for Windows: installs everything this project needs into a
# project-local, isolated environment (its own micromamba env under
# .\.runtime\, its own Python/CUDA build tools inside that env) so it does
# NOT touch any system Python or system CUDA toolkit you might already have
# for other projects.
#
# That includes the C++ compiler (MSVC + Windows SDK) needed to build the
# project's CUDA extension: scripts\lib\portable_msvc.py downloads it straight
# from Microsoft's servers into .runtime\msvc -- no Visual Studio / Build
# Tools install, no admin rights. Microsoft's license terms for it are shown
# (and must be accepted) the first time. Deleting .runtime removes everything.
#
# Usage (run from anywhere, paths below are resolved to the repo root):
#   .\scripts\install.ps1
#
# Safe to re-run: every step skips itself if already done.

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Set-Location $ProjectRoot

function Request-Elevation {
    # Installing git system-wide requires admin
    # rights; their silent installers otherwise fail with no visible error at
    # all (no UAC prompt in --quiet mode, just a non-zero exit code we'd
    # otherwise never see). Relaunch this same script elevated and exit the
    # current, non-elevated process -- safe because every step above this
    # point is idempotent (skips itself if already done), so the elevated
    # rerun just picks up where a plain rerun would anyway.
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        return
    }
    Write-Host "這一步需要系統管理員權限，重新以系統管理員身份啟動（會跳出 UAC 視窗，請按「是」）..."
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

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
    Request-Elevation
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/git-for-windows/git/releases/latest"
    $asset = $release.assets | Where-Object { $_.name -match "64-bit\.exe$" } | Select-Object -First 1
    # Unique filename (not just $asset.name) so a leftover locked file from a
    # prior failed/interrupted run -- e.g. a VS/git installer background
    # process still holding it open -- can't block this download.
    $gitInstaller = Join-Path $env:TEMP "$([guid]::NewGuid().ToString('N'))-$($asset.name)"
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $gitInstaller
    $gitProc = Start-Process -FilePath $gitInstaller -ArgumentList "/VERYSILENT /NORESTART /NOCANCEL /SP- /SUPPRESSMSGBOXES" -Wait -PassThru
    Remove-Item $gitInstaller -ErrorAction SilentlyContinue
    if ($gitProc.ExitCode -ne 0) {
        Write-Error "git 安裝程式回傳錯誤代碼 $($gitProc.ExitCode)，安裝可能失敗了。"
        exit 1
    }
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
    # -q's structured "Key : Value" output is more robust to parse than the
    # default view's fixed-width ASCII table, which can wrap/reflow depending
    # on driver version or terminal width.
    $cudaMatch = [regex]::Match(((nvidia-smi -q) -join "`n"), 'CUDA Version\s*:\s*([0-9]+\.[0-9]+)')
    if (-not $cudaMatch.Success) {
        Write-Warning "無法從 nvidia-smi 偵測驅動支援的 CUDA 版本，假設驅動夠新，改用預設 cu128。"
        $driverCudaVer = $null
        $cudaTag = 128
    } else {
        $driverCudaVer = $cudaMatch.Groups[1].Value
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
    }
    Write-Host "驅動支援 CUDA $(if ($driverCudaVer) { $driverCudaVer } else { '未知' })，改裝 $torchSpec+cu$cudaTag"
} else {
    $torchSpec = $null  # use requirements.txt's own torch==2.3.0 pin as-is
    $cudaTag = 121
}
$cudaVer = "{0}.{1}" -f $cudaTag.ToString().Substring(0,2), $cudaTag.ToString().Substring(2)

Write-Host ""
Write-Host "=== 3/7: 安裝獨立的 micromamba 環境（裝在專案資料夾內，不影響系統） ==="
if (-not (Test-Path $MicromambaExe)) {
    New-Item -ItemType Directory -Force -Path $RuntimeDir | Out-Null
    Write-Host "下載 micromamba..."
    Invoke-WebRequest -Uri "https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-win-64" -OutFile $MicromambaExe
} else {
    Write-Host "獨立 micromamba 已存在於 $MicromambaExe，略過安裝。"
}

$envPython = Join-Path $MambaRoot "envs\$EnvName\python.exe"
if (-not (Test-Path $envPython)) {
    Write-Host "建立虛擬環境 '$EnvName' (Python 3.10)..."
    & $MicromambaExe create -y -n $EnvName -c conda-forge python=3.10
} else {
    Write-Host "虛擬環境 '$EnvName' 已存在，略過建立。"
}

$envScripts = Join-Path $MambaRoot "envs\$EnvName\Scripts"
$envLibrary = Join-Path $MambaRoot "envs\$EnvName\Library"
$env:Path = "$envLibrary\bin;$envScripts;$(Join-Path $MambaRoot "envs\$EnvName");$env:Path"

Write-Host ""
Write-Host "=== 4/7: 安裝專案內的 C++ 編譯器 (MSVC + Windows SDK，裝在 .runtime\msvc，不是系統) ==="
# Not Visual Studio / Build Tools: scripts\lib\portable_msvc.py downloads the
# same MSVC + Windows SDK packages straight from Microsoft's servers and just
# unpacks them under .runtime\msvc -- no VS Installer, no admin/UAC, nothing
# registered system-wide, can't be broken by a half-finished or concurrent
# VS install.
#
# The MSVC version is pinned to what this CUDA version accepts: MSVC 14.40+
# (VS 17.10+) STL headers hard-require CUDA >= 12.4 (error STL1002), and
# CUDA 12.1's nvcc itself rejects _MSC_VER >= 1940 -- so cu121 gets MSVC 14.39.
$msvcDir = Join-Path $RuntimeDir "msvc"
$msvcMax = if ($cudaTag -lt 124) { "14.39" } else { "14.44" }
& $envPython -I (Join-Path $PSScriptRoot "portable_msvc.py") --dest $msvcDir --msvc-max $msvcMax
if ($LASTEXITCODE -ne 0) {
    Write-Error "下載 / 解開 MSVC 編譯器失敗，請看上面的錯誤訊息。可以直接重新執行這個腳本，已下載的檔案會沿用。"
    exit 1
}
$msvcEnv = Get-Content (Join-Path $msvcDir "env.json") -Raw | ConvertFrom-Json
$env:Path    = (($msvcEnv.path) -join ";") + ";$env:Path"
$env:INCLUDE = ($msvcEnv.include) -join ";"
$env:LIB     = ($msvcEnv.lib) -join ";"
Write-Host "使用 MSVC $($msvcEnv.msvc_version) + Windows SDK $($msvcEnv.sdk_version)"
# Tells setuptools / torch.utils.cpp_extension to use the compiler already
# set up in this environment (PATH/INCLUDE/LIB above) instead of trying to
# locate a Visual Studio installation via vswhere -- there isn't one.
$env:DISTUTILS_USE_SDK = "1"

Write-Host ""
Write-Host "=== 5/7: 安裝獨立的 CUDA $cudaVer 建置工具（裝在這個虛擬環境內，不是系統） ==="
# Pinned to $cudaVer (matching the torch build decided above): an unpinned
# cuda-nvcc always grabs conda-forge's latest release, which drifts ahead of
# whatever CUDA runtime torch itself was compiled against, and that mismatch
# breaks building pointops.
& $MicromambaExe install -y -n $EnvName -c conda-forge -c nvidia "cuda-nvcc=$cudaVer.*" "cuda-cudart-dev=$cudaVer.*" | Out-Null

# conda-forge's win-64 CUDA packages install nvcc/headers/libs under
# <env>\Library, not the Program Files layout torch.utils.cpp_extension
# normally expects -- without this, building pointops below fails with
# "CUDA_HOME environment variable is not set".
$env:CUDA_HOME = $envLibrary
$env:CUDA_PATH = $envLibrary
# torch unconditionally looks for cudart.lib etc. under <CUDA_HOME>\lib\x64 on
# Windows, but conda-forge puts them directly under <CUDA_HOME>\lib (no x64
# subfolder) -- MSVC's linker also searches $env:LIB, so add the real
# location there as a fallback instead of fighting torch's hardcoded path.
$env:LIB = "$envLibrary\lib;$env:LIB"
$env:INCLUDE = "$envLibrary\include;$env:INCLUDE"
# nvcc hard-rejects any MSVC host compiler newer than its own whitelist (e.g.
# a brand-new Visual Studio release nvcc predates), even though it usually
# compiles fine in practice. NVCC_APPEND_FLAGS is nvcc's own env var for
# this (mirrors NVCC_PREPEND_FLAGS=-ccbin on the Linux side), so every nvcc
# invocation gets the escape hatch nvcc's own error message recommends.
$env:NVCC_APPEND_FLAGS = "-allow-unsupported-compiler"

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

# ninja lets torch.utils.cpp_extension compile pointops' .cu files in
# parallel; without it torch falls back to distutils, one file at a time.
& $envPython -m pip install ninja
# ninja defaults to (CPU cores + 2) parallel jobs, and each nvcc job on torch's
# headers can take ~2 GB of RAM -- enough to exhaust memory on a 12-thread
# laptop. Cap it at roughly one job per 3 GB currently free (MAX_JOBS is the
# knob torch.utils.cpp_extension passes to ninja); a user-set MAX_JOBS wins.
if (-not $env:MAX_JOBS) {
    $freeGB = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
    $env:MAX_JOBS = [string][Math]::Max(1, [Math]::Min([Environment]::ProcessorCount, [Math]::Floor($freeGB / 3)))
}
Write-Host "編譯平行數 MAX_JOBS=$env:MAX_JOBS（依目前可用記憶體決定，避免記憶體用光）"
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
