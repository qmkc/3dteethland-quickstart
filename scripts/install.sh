#!/usr/bin/env bash
# One-click setup for Linux: installs everything this project needs into a
# project-local, isolated environment (its own micromamba env under
# ./.runtime/, its own Python/C++ compiler/CUDA build tools inside that env)
# so it does NOT touch any system Python, system GCC, or system CUDA toolkit
# you might already have for other projects. The only things this script
# installs system-wide are `git` (if missing) and the NVIDIA driver check
# (read-only -- it never installs a driver for you, since that needs a
# reboot and admin judgment a script shouldn't make).
#
# Usage (run from anywhere, paths below are resolved to the repo root):
#   ./scripts/install.sh
#
# Safe to re-run: every step skips itself if already done.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

RUNTIME_DIR="$PWD/.runtime"
MICROMAMBA_BIN="$RUNTIME_DIR/bin/micromamba"
export MAMBA_ROOT_PREFIX="$RUNTIME_DIR/micromamba"
ENV_NAME="3dteethland"
ENV_PREFIX="$MAMBA_ROOT_PREFIX/envs/$ENV_NAME"

echo "=== 1/6: 檢查 git ==="
if ! command -v git &>/dev/null; then
  echo "找不到 git，嘗試自動安裝（需要 sudo 密碼）..."
  if command -v apt-get &>/dev/null; then
    sudo apt-get update && sudo apt-get install -y git
    elif command -v dnf &>/dev/null; then
    sudo dnf install -y git
    elif command -v pacman &>/dev/null; then
    sudo pacman -Sy --noconfirm git
  else
    echo "無法自動偵測套件管理員，請手動安裝 git 後重新執行這個腳本。" >&2
    exit 1
  fi
else
  echo "git 已安裝: $(git --version)"
fi

echo
echo "=== 2/6: 檢查 NVIDIA GPU，決定 torch / CUDA 版本組合 ==="
if ! command -v nvidia-smi &>/dev/null; then
  echo "錯誤：找不到 nvidia-smi，代表這台電腦沒有 NVIDIA 顯示卡驅動。" >&2
  echo "這個專案的核心運算（pointops）是 CUDA-only，沒有 NVIDIA GPU 無法執行。" >&2
  echo "請確認：1) 這台電腦有獨立 NVIDIA 顯卡 2) 已安裝官方 NVIDIA 驅動程式。" >&2
  exit 1
fi
GPU_LINE="$(nvidia-smi --query-gpu=name,compute_cap --format=csv,noheader | head -1)"
GPU_NAME="${GPU_LINE%%,*}"
COMPUTE_CAP="$(echo "$GPU_LINE" | awk -F', ' '{print $2}')"
echo "偵測到 GPU: $GPU_NAME (compute capability $COMPUTE_CAP)"
IS_NEW_GPU=$(awk -v cc="$COMPUTE_CAP" 'BEGIN{print (cc+0 >= 9.0) ? "1" : "0"}')

# CUDA_TAG/TORCH_SPEC pin exactly what we will both (a) pip-install torch as,
# and (b) install matching conda-forge cuda-nvcc/cuda-cudart-dev as -- these
# two MUST be the same CUDA major.minor, otherwise building the project's own
# pointops CUDA extension fails with a "detected CUDA version mismatches the
# version used to compile PyTorch" error.
if [ "$IS_NEW_GPU" = "1" ]; then
  echo "偵測到較新的 GPU 架構 (compute capability $COMPUTE_CAP >= 9.0)，requirements.txt 釘住的 torch==2.3.0+cu121 不支援這張卡 (缺少對應的 CUDA kernel)。"
  # torch itself has newer wheels than this, but torch-scatter (a required
  # dependency, from data.pyg.org) stops publishing prebuilt wheels after
  # torch 2.7.1 -- so 2.7.1 is the newest torch version we can use that is
  # both new enough to support this GPU and still has a torch-scatter wheel.
  TORCH_SPEC="torch==2.7.1"
  # -q's structured "Key : Value" output is more robust to parse than the
  # default view's fixed-width ASCII table, which can wrap/reflow depending
  # on driver version or terminal width.
  DRIVER_CUDA_VER="$(nvidia-smi -q | grep -oP 'CUDA Version\s*:\s*\K[0-9]+\.[0-9]+' | head -1)"
  if [ -z "$DRIVER_CUDA_VER" ]; then
    echo "警告：無法從 nvidia-smi 偵測驅動支援的 CUDA 版本，假設驅動夠新，改用預設 cu128。" >&2
    CUDA_TAG="128"
  else
    DRIVER_CUDA_TAG="$(awk -v v="$DRIVER_CUDA_VER" 'BEGIN{split(v,a,"."); printf "%d%d", a[1], a[2]}')"
    if [ "$DRIVER_CUDA_TAG" -ge 128 ]; then
      CUDA_TAG="128"
      elif [ "$DRIVER_CUDA_TAG" -ge 126 ]; then
      CUDA_TAG="126"
    else
      echo "錯誤：驅動只支援到 CUDA $DRIVER_CUDA_VER，但這張 GPU 架構需要 CUDA 12.6 以上的驅動程式才能執行 torch 2.7.1。請更新 NVIDIA 驅動程式後重新執行。" >&2
      exit 1
    fi
  fi
  echo "驅動支援 CUDA ${DRIVER_CUDA_VER:-未知}，改裝 $TORCH_SPEC+cu$CUDA_TAG"
else
  TORCH_SPEC=""  # use requirements.txt's own torch==2.3.0 pin as-is
  CUDA_TAG="121"
fi
CUDA_VER="${CUDA_TAG:0:2}.${CUDA_TAG:2}"

echo
echo "=== 3/6: 安裝獨立的 micromamba 環境（裝在專案資料夾內，不影響系統） ==="
if [ ! -x "$MICROMAMBA_BIN" ]; then
  mkdir -p "$RUNTIME_DIR/bin"
  case "$(uname -m)" in
    x86_64) MM_ARCH="linux-64" ;;
    aarch64|arm64) MM_ARCH="linux-aarch64" ;;
    *) echo "不支援的系統架構: $(uname -m)" >&2; exit 1 ;;
  esac
  echo "下載 micromamba..."
  curl -fL -o "$MICROMAMBA_BIN" \
  "https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-${MM_ARCH}"
  chmod +x "$MICROMAMBA_BIN"
else
  echo "獨立 micromamba 已存在於 $MICROMAMBA_BIN，略過安裝。"
fi

if [ ! -d "$ENV_PREFIX" ]; then
  echo "建立虛擬環境 '$ENV_NAME' (Python 3.10)..."
  "$MICROMAMBA_BIN" create -y -n "$ENV_NAME" -c conda-forge python=3.10
else
  echo "虛擬環境 '$ENV_NAME' 已存在，略過建立。"
fi
export PATH="$ENV_PREFIX/bin:$PATH"

echo
echo "=== 4/6: 安裝獨立的 C++ 編譯器與 CUDA $CUDA_VER 建置工具（裝在這個虛擬環境內，不是系統） ==="
# Pinned to CUDA_VER (matching the torch build above): an unpinned cuda-nvcc
# always grabs conda-forge's latest release, which drifts ahead of whatever
# CUDA runtime torch itself was compiled against, and that mismatch breaks
# building pointops.
"$MICROMAMBA_BIN" install -y -n "$ENV_NAME" -c conda-forge -c nvidia gxx_linux-64=12 "cuda-nvcc=$CUDA_VER.*" "cuda-cudart-dev=$CUDA_VER.*" >/dev/null
CXX_BIN="$(find "$ENV_PREFIX/bin" -maxdepth 1 -name '*-conda-linux-gnu-g++' | head -1)"
echo "使用編譯器: $CXX_BIN"

echo
echo "=== 5/6: 安裝 Python 套件與編譯 CUDA 算子 ==="
pip install --upgrade pip
if [ "$IS_NEW_GPU" = "1" ]; then
  grep -v -E '^--extra-index-url|^torch(audio|vision)?==|^torch==|^torch_scatter' requirements.txt > "$RUNTIME_DIR/requirements_no_torch.txt" || true
  pip install -r "$RUNTIME_DIR/requirements_no_torch.txt"
  pip install "$TORCH_SPEC" torchvision torchaudio --index-url "https://download.pytorch.org/whl/cu$CUDA_TAG"
  TORCH_VER="$(python -c 'import torch; print(torch.__version__.split("+")[0])')"
  pip install --force-reinstall --no-deps torch-scatter -f "https://data.pyg.org/whl/torch-${TORCH_VER}+cu${CUDA_TAG}.html" \
  || echo "警告：torch-scatter 自動安裝失敗，可能是這個 torch 版本還沒有對應 wheel，請回報這個訊息。"
  export TORCH_CUDA_ARCH_LIST="${COMPUTE_CAP}+PTX"
else
  pip install -r requirements.txt
fi

export CXX="$CXX_BIN"
export NVCC_PREPEND_FLAGS="-ccbin $CXX_BIN"
# ninja lets torch.utils.cpp_extension compile pointops' .cu files in
# parallel; without it torch falls back to distutils, one file at a time.
pip install ninja
# ninja defaults to (CPU cores + 2) parallel jobs, and each nvcc job on torch's
# headers can take ~2 GB of RAM -- enough to exhaust memory on a laptop. Cap it
# at roughly one job per 3 GB currently available (MAX_JOBS is the knob
# torch.utils.cpp_extension passes to ninja); a user-set MAX_JOBS wins.
if [ -z "${MAX_JOBS:-}" ]; then
    CORES=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)
    if [ -r /proc/meminfo ]; then
        # MemAvailable (Linux >= 3.14), else MemFree as a conservative fallback
        AVAIL_GB=$(awk '/^MemAvailable:/ {a=$2} /^MemFree:/ {f=$2} END {print int((a ? a : f) / 1048576)}' /proc/meminfo)
    else
        AVAIL_GB=$(( $(sysctl -n hw.memsize 2>/dev/null || echo 8589934592) / 1073741824 / 2 ))
    fi
    JOBS=$(( ${AVAIL_GB:-0} / 3 ))
    [ "$JOBS" -gt "$CORES" ] && JOBS=$CORES
    [ "$JOBS" -lt 1 ] && JOBS=1
    export MAX_JOBS=$JOBS
fi
echo "Parallel build jobs MAX_JOBS=$MAX_JOBS (based on available memory)"
pip install -v -e . --no-build-isolation

echo
echo "=== 6/6: 下載模型權重與範例資料 ==="
if [ ! -f checkpoints/instseg_full.ckpt ] || [ ! -f checkpoints/landmarks_full.ckpt ] || [ ! -f checkpoints/3dteethseg_align_all.ckpt ]; then
  echo "下載模型權重檔（約 430MB，來自 README 中的公開 Google Drive 資料夾）..."
  pip install -q gdown
  mkdir -p checkpoints
  python -m gdown --folder "1MIPNtsM3rW_VAUtD8RBPOso1IxyJZgdF" -O checkpoints/ --continue || {
    echo "警告：自動下載權重失敗（可能是 Google Drive 流量限制）。" >&2
    echo "請手動從以下連結下載並放進 checkpoints/ 資料夾：" >&2
    echo "  https://drive.google.com/drive/folders/1MIPNtsM3rW_VAUtD8RBPOso1IxyJZgdF" >&2
  }
  # gdown --folder nests the download inside a subfolder named after the
  # actual Drive folder (not flat into -O's target), so pull the .ckpt files
  # back up a level to where infer.py expects them.
  find checkpoints -mindepth 2 -name '*.ckpt' -exec mv -t checkpoints {} +
  find checkpoints -mindepth 1 -type d -empty -delete
else
  echo "模型權重已存在，略過下載。"
fi

if [ ! -f quickstart/input/teeth3ds_sample/01F4JV8X/01F4JV8X_upper.obj ]; then
  echo "下載公開範例掃描檔..."
  mkdir -p quickstart/input
  curl -fL "https://osf.io/download/vr38s/" -o quickstart/teeth3ds_sample.zip
  unzip -q -o quickstart/teeth3ds_sample.zip -d quickstart/input/
else
  echo "範例掃描檔已存在，略過下載。"
fi

echo
echo "安裝完成！執行 ./scripts/run.sh 來測試推論。"
