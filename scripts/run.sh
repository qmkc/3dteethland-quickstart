#!/usr/bin/env bash
# One-click run: executes inference on the quickstart sample scan and
# renders the result to a PNG under quickstart/output/, using the isolated
# environment install.sh set up under ./.runtime/. Run ./scripts/install.sh first if you haven't.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

ENV_NAME="3dteethland"
ENV_PREFIX="$PWD/.runtime/micromamba/envs/$ENV_NAME"

if [ ! -x "$ENV_PREFIX/bin/python" ]; then
  echo "找不到環境，請先執行 ./scripts/install.sh" >&2
  exit 1
fi

export PATH="$ENV_PREFIX/bin:$PATH"

rm -rf quickstart/output
mkdir -p quickstart/output

echo "=== 執行推論（quickstart 範例掃描檔） ==="
python infer.py landmarks --config teethland/config/config_local.yaml --devices 1

echo
echo "=== 產生渲染圖 ==="
python render_result.py

echo
echo "done, in quickstart/output"
