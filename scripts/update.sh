#!/usr/bin/env bash
# Pulls the latest code from the repo.
#
# Usage:
#   ./scripts/update.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

REPO_URL="https://github.com/qmkc/3dteethland-quickstart.git"
BRANCH="main"

if [ ! -d .git ]; then
  echo "這個資料夾沒有 .git（看起來是用 ZIP 下載的），自動設定成 git 專案以便之後更新..."
  echo "注意：這會把現有檔案對齊到目前最新版本，如果你手動改過裡面的檔案，這些修改會被覆蓋。"
  git init -q
  git symbolic-ref HEAD "refs/heads/$BRANCH"
  git remote add origin "$REPO_URL"
  git fetch -q origin "$BRANCH"
  # --hard (not just reset): the ZIP could be from an older commit than the
  # remote's current tip, so the working tree needs to actually match what
  # we just fetched, not only the index -- a plain reset leaves old files in
  # place and the next `git pull` fails on the resulting "fake" local diff.
  git reset -q --hard "origin/$BRANCH"
  git branch -q --set-upstream-to="origin/$BRANCH" "$BRANCH"
fi

echo "=== 更新程式碼 ==="
git pull

echo
echo "完成！如果套件相依（requirements.txt）有變動，請重新執行 ./scripts/install.sh。"
