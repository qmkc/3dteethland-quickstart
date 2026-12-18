# One-click run (Windows): executes inference on the quickstart sample scan
# and renders the result to a PNG under quickstart\output\, using the isolated
# environment install.ps1 set up under .\.runtime\. Run .\scripts\install.bat first if you haven't.

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Set-Location $ProjectRoot

$MambaRoot = Join-Path $ProjectRoot ".runtime\micromamba"
$EnvName   = "3dteethland"

$envPython = Join-Path $MambaRoot "envs\$EnvName\python.exe"
if (-not (Test-Path $envPython)) {
    Write-Error "找不到虛擬環境，請先執行 .\scripts\install.ps1"
    exit 1
}

# Start from an empty output folder (it doesn't exist yet on a fresh checkout,
# and with ErrorActionPreference=Stop a missing path would abort the script).
if (Test-Path quickstart\output) { Remove-Item -Recurse -Force quickstart\output }
New-Item -ItemType Directory -Force -Path quickstart\output | Out-Null

Write-Host "=== 執行推論（quickstart 範例掃描檔） ==="
& $envPython infer.py landmarks --config teethland/config/config_local.yaml --devices 1
if ($LASTEXITCODE -ne 0) {
    Write-Error "推論失敗（infer.py 回傳代碼 $LASTEXITCODE），請看上面的錯誤訊息。"
    exit 1
}

Write-Host ""
Write-Host "=== 產生渲染圖 ==="
& $envPython render_result.py
if ($LASTEXITCODE -ne 0) {
    Write-Error "產生渲染圖失敗（render_result.py 回傳代碼 $LASTEXITCODE），請看上面的錯誤訊息。"
    exit 1
}

Write-Host ""
Write-Host "完成！結果都在 quickstart\output\ 底下（牙齒分割 .json、關鍵點 __kpt.json、渲染圖 _render.png）。"
