#!/usr/bin/env bash
# Pulls the latest code from the repo.
#
# Usage:
#   ./scripts/update.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

echo "=== 更新程式碼 ==="
git pull

echo
echo "完成！如果套件相依（requirements.txt）有變動，請重新執行 ./scripts/install.sh。"
