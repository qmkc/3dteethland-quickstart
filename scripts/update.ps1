# Pulls the latest code from the repo.
#
# Usage (PowerShell):
#   .\scripts\update.ps1

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path $PSScriptRoot -Parent
Set-Location $ProjectRoot

Write-Host "=== 更新程式碼 ==="
git pull

Write-Host ""
Write-Host "完成！如果套件相依（requirements.txt）有變動，請重新執行 .\scripts\install.ps1。"
