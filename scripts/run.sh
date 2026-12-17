#!/usr/bin/env bash
# One-click run: executes inference on the quickstart sample scan and
# renders the result to render_result.png, using the isolated environment
# install.sh set up under ./.runtime/. Run ./scripts/install.sh first if you haven't.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

ENV_NAME="3dteethland"
ENV_PREFIX="$PWD/.runtime/micromamba/envs/$ENV_NAME"

if [ ! -x "$ENV_PREFIX/bin/python" ]; then
  echo "找不到環境，請先執行 ./scripts/install.sh" >&2
  exit 1
fi

export PATH="$ENV_PREFIX/bin:$PATH"

echo "=== 執行推論（quickstart 範例掃描檔） ==="
python infer.py landmarks --config teethland/config/config_local.yaml --devices 1

echo
echo "=== 產生渲染圖 render_result.png ==="
python render_result.py

echo
echo "完成！結果："
echo "  quickstart/output/01F4JV8X/01F4JV8X_upper.json  (牙齒分割)"
echo "  quickstart/output/01F4JV8X_upper__kpt.json        (關鍵點)"
echo "  render_result.png                                  (可視化圖片)"
