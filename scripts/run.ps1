# One-click run (Windows): executes inference on the quickstart sample scan
# and renders the result to render_result.png, using the isolated environment
# install.ps1 set up under .\.runtime\. Run .\scripts\install.ps1 first if you haven't.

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

Write-Host "=== 執行推論（quickstart 範例掃描檔） ==="
& $envPython infer.py landmarks --config teethland/config/config_local.yaml --devices 1

Write-Host ""
Write-Host "=== 產生渲染圖 render_result.png ==="
& $envPython render_result.py

Write-Host ""
Write-Host "完成！結果："
Write-Host "  quickstart\output\01F4JV8X\01F4JV8X_upper.json  (牙齒分割)"
Write-Host "  quickstart\output\01F4JV8X_upper__kpt.json        (關鍵點)"
Write-Host "  render_result.png                                  (可視化圖片)"
