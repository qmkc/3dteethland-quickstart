# One-click run (Windows): executes inference on the quickstart sample scan
# and renders the result to a PNG under quickstart\output\, using the isolated
# environment install.ps1 set up under .\.runtime\. Run .\scripts\install.ps1 first if you haven't.

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path $PSScriptRoot -Parent
Set-Location $ProjectRoot

$MambaRoot = Join-Path $ProjectRoot ".runtime\micromamba"
$EnvName   = "3dteethland"

$envPython = Join-Path $MambaRoot "envs\$EnvName\python.exe"
if (-not (Test-Path $envPython)) {
    Write-Error "找不到虛擬環境，請先執行 .\scripts\install.ps1"
    exit 1
}

Remove-Item -Recurse -Force quickstart\output\* 2>$null

Write-Host "=== 執行推論（quickstart 範例掃描檔） ==="
& $envPython infer.py landmarks --config teethland/config/config_local.yaml --devices 1

Write-Host ""
Write-Host "=== 產生渲染圖 ==="
& $envPython render_result.py

Write-Host ""
Write-Host "完成！結果都在 quickstart\output\ 底下（牙齒分割 .json、關鍵點 __kpt.json、渲染圖 _render.png）。"
