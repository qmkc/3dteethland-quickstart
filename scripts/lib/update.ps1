# Pulls the latest code from the repo.
#
# Usage (PowerShell):
#   .\scripts\update.bat

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Set-Location $ProjectRoot

$RepoUrl = "https://github.com/qmkc/3dteethland-quickstart.git"
$Branch  = "main"

if (-not (Test-Path ".git")) {
    Write-Host "這個資料夾沒有 .git（看起來是用 ZIP 下載的），自動設定成 git 專案以便之後更新..."
    Write-Host "注意：這會把現有檔案對齊到目前最新版本，如果你手動改過裡面的檔案，這些修改會被覆蓋。"
    git init -q
    git symbolic-ref HEAD "refs/heads/$Branch"
    git remote add origin $RepoUrl
    git fetch -q origin $Branch
    # --hard (not just reset): the ZIP could be from an older commit than the
    # remote's current tip, so the working tree needs to actually match what
    # we just fetched, not only the index -- a plain reset leaves old files in
    # place and the next `git pull` fails on the resulting "fake" local diff.
    git reset -q --hard "origin/$Branch"
    git branch -q --set-upstream-to="origin/$Branch" $Branch
}

Write-Host "=== 更新程式碼 ==="
git pull

Write-Host ""
Write-Host "完成！如果套件相依（requirements.txt）有變動，請重新執行 .\scripts\install.ps1。"
