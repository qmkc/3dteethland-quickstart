#!/usr/bin/env bash
# One-click run with split (run_with_split): 分牙。一次匯入輸入資料夾內所有 STL 牙模，每筆輸出一個資料夾（內含每顆牙齒的 STL），
# 使用 install.sh 在 ./.runtime/ 裝好的獨立環境。
# 用法：./scripts/run_with_split.sh [--input 輸入資料夾 (預設 input)] [--out-dir 輸出資料夾 (預設 output)] [--keep-intermediate]
# 參數直接傳給 infer.py，後面的會覆蓋預設值。
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

ENV_NAME="3dteethland"
ENV_PREFIX="$PWD/.runtime/micromamba/envs/$ENV_NAME"

if [ ! -x "$ENV_PREFIX/bin/python" ]; then
  echo "找不到環境，請先執行 ./scripts/install.sh" >&2
  exit 1
fi

export PATH="$ENV_PREFIX/bin:$PATH"
python infer.py landmarks --config teethland/config/config_local.yaml --devices 1 --input input --out-dir output --keep-intermediate "$@"
# 計時之外額外產生 html
OUT_DIR=output
args=("$@")
for ((i = 0; i < ${#args[@]} - 1; i++)); do [ "${args[i]}" = "--out-dir" ] && OUT_DIR="${args[i+1]}"; done
python infer.py landmarks --html-only --out-dir "$OUT_DIR"
