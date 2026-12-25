# ToothInstanceNet

Welcome to the repository of our solution to the [3DTeethLand challenge](https://www.synapse.org/Synapse:syn57400900/wiki/).

![alt text](docs/method.png 'ToothInstanceNet')

## 一鍵安裝與執行 (Windows / Linux)

> **簡易版 - Windows 食用說明**：請看 **[Windows 安裝與使用說明](INSTALL-WINDOWS.md)**，
> 只需要下載 ZIP、解壓縮、雙擊就能完成安裝與執行。

不想手動設定環境的話，直接跑：

```bash
./scripts/install.sh   # Linux
./scripts/run.sh
```

```powershell
.\scripts\install.bat  # Windows：在檔案總管雙擊也可以執行
.\scripts\run.bat
```

這兩個腳本會把 Python、C++/CUDA 編譯工具都裝在專案資料夾內的獨立環境（`.runtime/`），不會動到你電腦上原本的設定，並自動下載模型權重與範例掃描檔，執行完會在 `quickstart/output/` 底下產生渲染圖（`<scan>_render.png`）。詳情見腳本內的註解。
**需要 NVIDIA 獨立顯卡**（這個模型的核心運算是 CUDA-only）。Windows 上編譯需要的 C++ 編譯器（MSVC + Windows SDK）也會直接從 Microsoft 下載到專案的 `.runtime\msvc` 資料夾，不需要安裝 Visual Studio，也不需要系統管理員權限；第一次安裝時會顯示 Microsoft 的授權條款並請你確認。

之後要拿最新的程式碼，執行：

```bash
./scripts/update.sh   # Linux
```

```powershell
.\scripts\update.bat  # Windows：在檔案總管雙擊也可以執行
```

## Install (手動安裝)

First, setup a Conda environment.

```bash
conda create -n 3dteethland python=3.10
conda activate 3dteethland
```

Conda isn't required — any Python 3.10 virtual environment works (e.g. `python3.10 -m venv .venv`, or a Python 3.10 install via [mise](https://mise.jdx.dev/)/pyenv).

Then, install the Pip requirements.

```bash
pip install -r requirements.txt
```

Lastly, compile and install the Cuda kernels.

```bash
pip install -v -e .
```

> **`ModuleNotFoundError: No module named 'pkg_resources'` when importing `pytorch_lightning`:** the pinned `pytorch-lightning==2.3.3` still does `import pkg_resources`, which newer `setuptools` (≥81) no longer ships. Fix with `pip install "setuptools<81"` before/after installing `requirements.txt`.
> **Very new GPUs (e.g. RTX 50-series / Blackwell, `sm_120`):** the pinned `torch==2.3.0+cu121` has no kernels for these architectures. Install a newer `torch`/`torchvision`/`torchaudio` build (e.g. the `cu128` wheels) and a matching `torch_scatter` from the [PyG wheel index](https://data.pyg.org/whl/) instead. When compiling the Cuda kernels, if your system `nvcc` doesn't recognize your GPU's architecture yet, build with `TORCH_CUDA_ARCH_LIST="9.0+PTX"` (or whatever the highest architecture your `nvcc` supports is) — the driver JIT-compiles the embedded PTX forward-compatibly at runtime. If `nvcc` rejects your system's default `g++` as too new, point it at an older one it does support, e.g. `CXX=/usr/bin/g++-12 NVCC_PREPEND_FLAGS='-ccbin /usr/bin/g++-12' pip install -v -e . --no-build-isolation`.

## Inference

Please specify the root directory where your scans are stored using the `root` keyword in `teethland/config/config.yaml`. The file names of the scans are expected to contain whether they are of the lower or upper jaw as `STEM_(lower|upper).(stl|ply|obj)`. Please rename the scans using this format to get the correct FDI labels.

Then, download the checkpoints from [here](https://drive.google.com/drive/folders/1MIPNtsM3rW_VAUtD8RBPOso1IxyJZgdF?usp=sharing) and specify their paths using the `checkpoint_path` keywords in `teethland/config/config.yaml`.

Finally, run the model with

```bash
python infer.py landmarks --devices DEVICES
```

where `DEVICES` can be set to use multiple GPUs for inference. By default (`out_dir: ''`), the tooth instance segmentations are saved next to the scan as `STEM_(lower|upper).json` and the detected landmarks are saved next to the scan as `STEM_(lower|upper)__kpt.json`, **overwriting** any file already there with that name (e.g. ground-truth annotations shipped with a dataset). Set `out_dir` in the config to a different directory to write the predictions there instead and leave the input data untouched.

### 分牙 (一次匯入多筆 STL，輸出每顆牙齒)

把牙模 STL 放進同一個資料夾（檔名需為 `STEM_lower.stl` 或 `STEM_upper.stl`），執行：

```bash
./scripts/run_with_split.sh --input input --out-dir output   # Linux；Windows: .\scripts\run_with_split.bat --input input --out-dir output
# 不給參數時預設 input -> output；原本的 run.sh / run.bat（範例掃描檔 + 渲染圖）不受影響
```

輸出每筆一個資料夾，內含每顆牙齒的分牙模型，最後印出完整執行時間與平均每筆時間：

```
output/
  01_O52P1SZT_lower/FDI_31.stl, FDI_32.stl, ...
  02_ODC3F7X8_lower/...
```

### Quick test with public sample data

Don't have any scans handy? See [`quickstart/README.md`](quickstart/README.md) for a small, fully public sample scan (no login or data-use agreement needed) and a ready-made config (`teethland/config/config_local.yaml`) that writes predictions to `quickstart/output/` instead of overwriting the input.

## Cite

```bibtex
@inproceedings{toothinstancenet,
  title = {ToothInstanceNet: Comprehensive Information from Intra-oral Scans by Integration of Large-Context and High-Resolution Predictions},
  booktitle = {Supervised and Semi-supervised Multi-structure Segmentation and Landmark Detection in Dental Data},
  pages = {229--240},
  year = {2025},
  month = {05},
  doi = {10.1007/978-3-031-88977-6_21},
  author = {Niels {van Nistelrooij} and Shankeeth Vinayahalingam}
}
```

```bibtex
@article{mixed_ios,
  title = {Automated detection and numbering of primary and permanent teeth in digital impressions of children using artificial intelligence},
  journal = {Journal of Dentistry},
  volume = {161},
  pages = {105976},
  year = {2025},
  month = {07},
  doi = {10.1016/j.jdent.2025.105976},
  author = {Niels {van Nistelrooij} and Haline Cunha de Medeiros Maia and Lingyun Cao and Shankeeth Vinayahalingam and Bas Loomans and Maximiliano Sergio Cenci and Fausto Medeiros Mendes}
}
```

```bibtex
@article{partial_ios,
  title = {Fully Automated Tooth Segmentation and Labeling for Both Full- and Partial-Arch Intraoral Scans Using Deep Learning},
  journal = {International Dental Journal},
  volume = {75},
  number = {5},
  pages = {100950},
  year = {2025},
  month = {08},
  doi = {10.1016/j.identj.2025.100950},
  author = {Lingyun Cao and Niels {van Nistelrooij} and Jiaqi Liu and Shankeeth Vinayahalingam and Maximiliano Sergio Cenci and Tong Xi and Bas A.C. Loomans}
}
```
