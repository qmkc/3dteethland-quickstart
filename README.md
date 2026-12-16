# ToothInstanceNet

Welcome to the repository of our solution to the [3DTeethLand challenge](https://www.synapse.org/Synapse:syn57400900/wiki/).

![alt text](docs/method.png 'ToothInstanceNet')

## Install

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

> **Very new GPUs (e.g. RTX 50-series / Blackwell, `sm_120`):** the pinned `torch==2.3.0+cu121` has no kernels for these architectures. Install a newer `torch`/`torchvision`/`torchaudio` build (e.g. the `cu128` wheels) and a matching `torch_scatter` from the [PyG wheel index](https://data.pyg.org/whl/) instead. When compiling the Cuda kernels, if your system `nvcc` doesn't recognize your GPU's architecture yet, build with `TORCH_CUDA_ARCH_LIST="9.0+PTX"` (or whatever the highest architecture your `nvcc` supports is) — the driver JIT-compiles the embedded PTX forward-compatibly at runtime. If `nvcc` rejects your system's default `g++` as too new, point it at an older one it does support, e.g. `CXX=/usr/bin/g++-12 NVCC_PREPEND_FLAGS='-ccbin /usr/bin/g++-12' pip install -v -e . --no-build-isolation`.

## Inference

Please specify the root directory where your scans are stored using the `root` keyword in `teethland/config/config.yaml`. The file names of the scans are expected to contain whether they are of the lower or upper jaw as `STEM_(lower|upper).(stl|ply|obj)`. Please rename the scans using this format to get the correct FDI labels.

Then, download the checkpoints from [here](https://drive.google.com/drive/folders/1MIPNtsM3rW_VAUtD8RBPOso1IxyJZgdF?usp=sharing) and specify their paths using the `checkpoint_path` keywords in `teethland/config/config.yaml`.

Finally, run the model with

```bash
python infer.py landmarks --devices DEVICES
```

where `DEVICES` can be set to use multiple GPUs for inference. The tooth instance segmentations will be saved next to the scan as `STEM_(lower|upper).json` and the detected landmarks will be saved next to the scan as `STEM_(lower|upper)__kpt.json`.

### Quick test with public sample data

Don't have any scans handy? The [3DTeethLand data wiki](https://www.synapse.org/Synapse:syn57400900/wiki/) links to a small, fully public sample scan (no login or data-use agreement needed) you can run inference on right away:

```bash
curl -L "https://osf.io/download/vr38s/" -o teeth3ds_sample.zip
unzip teeth3ds_sample.zip -d data/
```

This extracts one upper-jaw scan (`data/teeth3ds_sample/01F4JV8X/01F4JV8X_upper.obj`) in the expected `STEM_(lower|upper).obj` naming. Point `root` in `teethland/config/config.yaml` at `data/teeth3ds_sample`, fill in the checkpoint paths, and run the `infer.py` command above.

## Cite

```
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

```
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

```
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
