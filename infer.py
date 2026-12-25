import argparse
import json
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path
from time import perf_counter

sys.path.append(os.getcwd())

import pytorch_lightning as pl
import yaml
from pytorch_lightning.loggers import TensorBoardLogger
from teethland import sysinfo
from teethland.datamodules import (
    TeethAlignDataModule,
    TeethInstFullDataModule,
    TeethMixedFullDataModule,
)
from teethland.models import AlignNet, FullNet


def predict(stage: str, mixed: bool, panoptic: bool, attributes: bool, devices: int, config: str):
    with open(config, 'r') as f:
        config = yaml.safe_load(f)

    pl.seed_everything(config['seed'], workers=True)

    config['datamodule']['batch_size'] = 1
    if stage == 'align':
        dm = TeethAlignDataModule(
            seed=config['seed'], **config['datamodule'],
            out_dir=Path(config['out_dir']),
        )
    elif mixed:
        dm = TeethMixedFullDataModule(
            seed=config['seed'], **config['datamodule'],
        )
        config['model']['instseg'] = config['model']['mixedseg']
    else:
        dm = TeethInstFullDataModule(
            seed=config['seed'], **config['datamodule'],
        )
    
    single_tooth = f'binseg{"_attributes" if attributes else ""}' if stage == 'highres' else 'landmarks'
    config['model']['single_tooth'] = config['model'][single_tooth]
    if stage == 'align':
        model = AlignNet.load_from_checkpoint(
            in_channels=dm.num_channels,
            **config['model']['align'],
            out_dir=Path(config['out_dir']),
        )
    else:
        model = FullNet(
            in_channels=dm.num_channels,
            num_classes=dm.num_classes,
            is_panoptic=panoptic,
            with_attributes=attributes,
            **config['model'],
            out_dir=Path(config['out_dir']),
        )

    logger = TensorBoardLogger(
        save_dir=config['work_dir'],
        name='',
        version=f'{single_tooth}_{config["version"]}',
        default_hp_metric=False,
    )
    logger.log_hyperparams(config)

    trainer = pl.Trainer(
        accelerator='gpu',
        devices=devices,
        logger=logger,
        log_every_n_steps=1,
    )
    sysinfo.reset_peak_memory()
    time = perf_counter()
    trainer.predict(model, datamodule=dm)
    print('Total inference time:', perf_counter() - time)

    print_system_report()


def print_system_report():
    width = 40

    def section(title):
        print('=' * (width + 10))
        print(title)
        print('=' * (width + 10))

    def info(label, text, indent=2):
        print(f'{" " * indent}{label:<{width - indent}s}{text}')

    print()
    section('System')
    for label, text in sysinfo.system_info().items():
        info(label, text)

    section('Peak memory during inference')
    for label, text in sysinfo.peak_memory().items():
        info(label, text)
    print('=' * (width + 10))


def split_scan(mesh_file: Path, seg_file: Path, out_dir: Path) -> int:
    """Write one STL per FDI label of the segmented scan; returns tooth count."""
    import numpy as np
    import pymeshlab

    ms = pymeshlab.MeshSet()
    ms.load_new_mesh(str(mesh_file))
    mesh = ms.current_mesh()
    mesh.compact()
    vertices = mesh.vertex_matrix()
    faces = mesh.face_matrix()

    seg = json.loads(seg_file.read_text(encoding="utf-8"))
    instances = np.asarray(seg["instances"])
    labels = np.asarray(seg["labels"])
    if len(labels) != len(vertices):
        raise RuntimeError(f"{mesh_file.name}: 頂點數 ({len(vertices)}) 與分割結果 ({len(labels)}) 不一致")

    # a face belongs to the tooth that the majority of its vertices belong to
    # (the first vertex wins when all three differ)
    inst_f = instances[faces]
    face_inst = np.where(inst_f[:, 1] == inst_f[:, 2], inst_f[:, 1], inst_f[:, 0])
    out_dir.mkdir(parents=True, exist_ok=True)

    count = 0
    for inst in np.unique(instances):
        if inst < 0:
            continue
        fdi = int(np.bincount(labels[instances == inst]).argmax())
        tooth_faces = faces[face_inst == inst]
        if fdi <= 0 or len(tooth_faces) == 0:
            continue
        used, inverse = np.unique(tooth_faces, return_inverse=True)
        tooth = pymeshlab.MeshSet()
        tooth.add_mesh(
            pymeshlab.Mesh(
                vertex_matrix=vertices[used],
                face_matrix=inverse.reshape(-1, 3).astype(np.int32),
            )
        )
        tooth.save_current_mesh(str(out_dir / f"FDI_{fdi}.stl"), binary=True)
        count += 1
    return count


LANDMARK_COLORS = {
    "Mesial": (255, 0, 0),
    "Distal": (0, 0, 255),
    "Cusp": (0, 255, 0),
    "FacialPoint": (255, 255, 0),
    "OuterPoint": (255, 0, 255),
    "InnerPoint": (0, 255, 255),
}
TOOTH_COLORS = [
    (174, 199, 232), (152, 223, 138), (31, 119, 180), (255, 187, 120),
    (188, 189, 34), (140, 86, 75), (255, 152, 150), (214, 39, 40),
    (197, 176, 213), (148, 103, 189), (196, 156, 148), (23, 190, 207),
    (247, 182, 210), (219, 219, 141), (255, 127, 14), (158, 218, 229),
    (44, 160, 44), (112, 128, 144), (227, 119, 194), (82, 84, 163),
]  # fmt: skip


def write_html(mesh_file: Path, seg_file: Path, kpt_file: Path, out_file: Path):
    """Self-contained interactive 3D view (template: teethland/html_viewer.html)."""
    import base64

    import numpy as np
    import pymeshlab

    ms = pymeshlab.MeshSet()
    ms.load_new_mesh(str(mesh_file))
    mesh = ms.current_mesh()
    mesh.compact()
    vertices = mesh.vertex_matrix()
    faces = mesh.face_matrix()
    center = (vertices.min(0) + vertices.max(0)) / 2

    seg = json.loads(seg_file.read_text(encoding="utf-8"))
    instances = np.asarray(seg["instances"])
    labels = np.asarray(seg["labels"])
    palette = np.array(TOOTH_COLORS, dtype=np.uint8)
    colors = np.full((len(vertices), 3), 160, dtype=np.uint8)
    teeth = []
    for inst in np.unique(instances):
        if inst < 0:
            continue
        mask = instances == inst
        colors[mask] = palette[inst % len(palette)]
        fdi = int(np.bincount(labels[mask]).argmax())
        teeth.append({"fdi": fdi, "at": (vertices[mask].mean(0) - center).tolist()})

    names = list(LANDMARK_COLORS)
    classes = [{"name": k, "color": list(v)} for k, v in LANDMARK_COLORS.items()]
    landmarks = []
    if kpt_file.exists():
        for obj in json.loads(kpt_file.read_text(encoding="utf-8"))["objects"]:
            if obj["class"] in names:
                landmarks.append(
                    {
                        "kind": names.index(obj["class"]),
                        "at": (np.asarray(obj["coord"]) - center).tolist(),
                    }
                )

    def b64(a):
        return base64.b64encode(np.ascontiguousarray(a).tobytes()).decode()

    data = {
        "name": out_file.stem,
        "vertices": b64((vertices - center).astype(np.float32)),
        "faces": b64(faces.astype(np.uint32)),
        "colors": b64(colors),
        "teeth": teeth,
        "classes": classes,
        "landmarks": landmarks,
    }
    payload = json.dumps(data, separators=(",", ":")).replace("<", "\\u003c")
    page = (Path(__file__).parent / "teethland" / "html_viewer.html").read_text(encoding="utf-8")
    head, tail = page.split("__DATA__")
    out_file.parent.mkdir(parents=True, exist_ok=True)
    out_file.write_text(head + payload + tail, encoding="utf-8")


def split_teeth(input_dir: Path, out_dir: Path, devices: int, config: str, keep: bool):
    """分牙: all STL scans in input_dir -> one folder of per-tooth STLs each."""
    scans = sorted(p for p in input_dir.iterdir() if p.suffix.lower() == ".stl")
    if not scans:
        raise SystemExit(f"{input_dir} 裡面找不到 STL 檔")
    bad = [p.name for p in scans if not re.search(r"_(lower|upper)$", p.stem, re.IGNORECASE)]
    if bad:
        raise SystemExit(
            f'檔名需為 STEM_lower.stl 或 STEM_upper.stl (用來判斷上下顎)，不符合: {", ".join(bad)}'
        )

    start = perf_counter()
    work = Path(tempfile.mkdtemp(prefix="split_teeth_"))
    try:
        in_dir, seg_dir = work / "input", work / "seg"
        in_dir.mkdir()
        for p in scans:
            shutil.copy(p, in_dir / p.name)

        with open(config, "r") as f:
            cfg = yaml.safe_load(f)
        cfg["datamodule"]["root"] = str(in_dir)
        cfg["out_dir"] = str(seg_dir)
        config_file = work / "config.yaml"
        config_file.write_text(yaml.safe_dump(cfg), encoding="utf-8")

        # all scans at once, the model is loaded only once
        predict("landmarks", False, False, False, devices, str(config_file))

        out_dir.mkdir(parents=True, exist_ok=True)
        for i, p in enumerate(scans, 1):
            seg_file = seg_dir / p.with_suffix(".json").name
            if not seg_file.exists():
                print(f"[{i}/{len(scans)}] {p.name}: 推論失敗，略過")
                continue
            folder = out_dir / f"{i:02d}_{p.stem}"
            n = split_scan(seg_dir / p.name, seg_file, folder)
            print(f"[{i}/{len(scans)}] {p.name} -> {folder} ({n} 顆牙)")

        total = perf_counter() - start
        print(f"完整執行時間：{total:.3f}秒")
        print(f"平均每筆：{total / len(scans):.3f}秒")

        if keep:
            shutil.copytree(seg_dir, out_dir / "_intermediate", dirs_exist_ok=True)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def make_html(out_dir: Path):
    """From the intermediate results kept by split_teeth: one html view per scan, then clean up."""
    seg_dir = out_dir / "_intermediate"
    seg_files = sorted(seg_dir.glob("*.json"))
    seg_files = [f for f in seg_files if not f.stem.endswith("__kpt")]
    if not seg_files:
        raise SystemExit(f"{seg_dir} 裡面沒有中間結果，請先用 --keep-intermediate 跑分牙")
    for seg_file in seg_files:
        folders = sorted(out_dir.glob(f"[0-9][0-9]_{seg_file.stem}"))
        name = folders[0].name if folders else seg_file.stem
        out_file = out_dir / "html" / f"{name}.html"
        write_html(seg_dir / f"{seg_file.stem}.stl", seg_file, seg_dir / f"{seg_file.stem}__kpt.json", out_file)
        print("html:", out_file)
    shutil.rmtree(seg_dir, ignore_errors=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('stage', choices=['align', 'instances', 'highres', 'landmarks'])
    parser.add_argument('--mixed', action='store_true')
    parser.add_argument('--panoptic', action='store_true')
    parser.add_argument('--attributes', action='store_true')
    parser.add_argument('--devices', required=False, default=1, type=int)
    parser.add_argument('--config', required=False, default='teethland/config/config.yaml', type=str)
    parser.add_argument(
        "--input",
        type=Path,
        default=None,
        help="分牙: 放 STL 牙模的資料夾；給了就一次處理全部並輸出每顆牙齒",
    )
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=Path("output"),
        help="分牙的輸出資料夾 (預設: output)",
    )
    parser.add_argument(
        "--keep-intermediate",
        action="store_true",
        help="分牙: 保留中間結果 (json、對齊 mesh)",
    )
    parser.add_argument(
        "--html-only",
        action="store_true",
        help="分牙: 用 --keep-intermediate 留下的中間結果產生互動式 3D 檢視 html (不重跑模型)",
    )
    args = parser.parse_args()

    if args.html_only:
        make_html(args.out_dir)
        raise SystemExit(0)
    if args.input is not None:
        split_teeth(args.input, args.out_dir, args.devices, args.config, args.keep_intermediate)
        raise SystemExit(0)

    predict(args.stage, args.mixed, args.panoptic, args.attributes, args.devices, args.config)
