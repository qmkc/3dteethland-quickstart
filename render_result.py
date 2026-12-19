"""Render our own infer.py output (instances + FDI labels, plus
landmarks with --landmarks) as a single PNG per scan, similar in spirit to the 'Result' panel in docs/method.png.
"""

import argparse
import json
import sys
from pathlib import Path

import numpy as np
import open3d
import pymeshlab
import torch

palette = torch.tensor(
    [
        [174, 199, 232],
        [152, 223, 138],
        [31, 119, 180],
        [255, 187, 120],
        [188, 189, 34],
        [140, 86, 75],
        [255, 152, 150],
        [214, 39, 40],
        [197, 176, 213],
        [148, 103, 189],
        [196, 156, 148],
        [23, 190, 207],
        [247, 182, 210],
        [219, 219, 141],
        [255, 127, 14],
        [158, 218, 229],
        [44, 160, 44],
        [112, 128, 144],
        [227, 119, 194],
        [82, 84, 163],
    ],
    dtype=torch.uint8,
)

landmark_colors = {
    "Mesial": [1.0, 0.0, 0.0],
    "Distal": [0.0, 0.0, 1.0],
    "Cusp": [0.0, 1.0, 0.0],
    "FacialPoint": [1.0, 1.0, 0.0],
    "OuterPoint": [1.0, 0.0, 1.0],
    "InnerPoint": [0.0, 1.0, 1.0],
}


def render_offscreen(mesh, spheres, center, eye, up, out_path):
    """Filament offscreen renderer: headless via EGL, so Linux only."""
    renderer = open3d.visualization.rendering.OffscreenRenderer(1600, 1200)
    renderer.scene.set_background([1, 1, 1, 1])

    mat = open3d.visualization.rendering.MaterialRecord()
    mat.shader = "defaultLit"
    renderer.scene.add_geometry("mesh", mesh, mat)
    # One merged mesh rather than one geometry per landmark: Filament segfaults
    # in render_to_image() with a few thousand separate geometries.
    if spheres:
        landmarks = open3d.geometry.TriangleMesh()
        for s in spheres:
            landmarks += s
        renderer.scene.add_geometry("landmarks", landmarks, mat)

    renderer.setup_camera(60.0, center.astype(np.float32), eye.astype(np.float32), up.astype(np.float32))
    open3d.io.write_image(str(out_path), renderer.render_to_image())


def render_hidden_window(mesh, spheres, center, eye, up, out_path):
    """Legacy visualizer drawn into an invisible OpenGL window. Used where
    Filament has no headless backend (Windows, macOS: no EGL)."""
    vis = open3d.visualization.Visualizer()
    if not vis.create_window(width=1600, height=1200, visible=False):
        raise RuntimeError("could not create an OpenGL window for rendering")
    try:
        vis.add_geometry(mesh)
        for s in spheres:
            vis.add_geometry(s)
        opt = vis.get_render_option()
        opt.background_color = np.array([1.0, 1.0, 1.0])
        opt.light_on = True

        ctr = vis.get_view_control()
        ctr.change_field_of_view(step=60.0 - ctr.get_field_of_view())
        front = eye - center
        ctr.set_lookat(center)
        ctr.set_front(front / np.linalg.norm(front))
        ctr.set_up(up)
        ctr.set_zoom(0.7)

        vis.poll_events()
        vis.update_renderer()
        img = np.asarray(vis.capture_screen_float_buffer(do_render=True))
    finally:
        vis.destroy_window()
    open3d.io.write_image(str(out_path), open3d.geometry.Image((img * 255).astype(np.uint8)))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=Path("quickstart/output"),
        help="infer.py's out_dir (default: quickstart/output)",
    )
    parser.add_argument(
        "--scan",
        default=None,
        help="scan stem to render, e.g. 01F4JV8X_upper " "(default: render every scan found under --out-dir)",
    )
    parser.add_argument(
        "--landmarks",
        action="store_true",
        help="also draw the predicted landmarks as colored spheres",
    )
    args = parser.parse_args()

    out_dir = args.out_dir
    if args.scan is not None:
        mesh_files = [next(out_dir.glob(f"**/{args.scan}.obj"))]
    else:
        mesh_files = sorted(out_dir.glob("**/*.obj"))
    if not mesh_files:
        raise SystemExit(f"No inference output found under {out_dir} -- run infer.py first.")

    for mesh_file in mesh_files:
        stem = mesh_file.stem
        scan_dir = mesh_file.parent
        seg_file = scan_dir / f"{stem}.json"
        kpt_file = scan_dir / f"{stem}__kpt.json"

        needed = [seg_file, kpt_file] if args.landmarks else [seg_file]
        missing = [f.name for f in needed if not f.exists()]
        if missing:
            print(f"Skipping {stem}: missing {', '.join(missing)}")
            continue

        out_path = scan_dir / f"{stem}_render.png"
        ms = pymeshlab.MeshSet()
        ms.load_new_mesh(str(mesh_file))
        m = ms.current_mesh()
        m.compact()
        vertices = m.vertex_matrix()
        triangles = m.face_matrix()

        seg = json.loads(seg_file.read_text(encoding="utf-8"))
        instances = np.array(seg["instances"])

        mesh = open3d.geometry.TriangleMesh(
            vertices=open3d.utility.Vector3dVector(vertices),
            triangles=open3d.utility.Vector3iVector(triangles),
        )
        mesh.compute_vertex_normals()

        colors = np.full((vertices.shape[0], 3), 160, dtype=np.uint8)
        for inst in np.unique(instances):
            if inst < 0:
                continue
            colors[instances == inst] = palette[inst % palette.shape[0]].numpy()
        mesh.vertex_colors = open3d.utility.Vector3dVector(colors / 255)

        objects = json.loads(kpt_file.read_text(encoding="utf-8"))["objects"] if args.landmarks else []

        spheres = []
        for obj in objects:
            s = open3d.geometry.TriangleMesh.create_sphere(radius=0.4)
            s.translate(obj["coord"])
            s.paint_uniform_color(landmark_colors.get(obj["class"], [0, 0, 0]))
            s.compute_vertex_normals()
            spheres.append(s)

        bbox = mesh.get_axis_aligned_bounding_box()
        center = bbox.get_center()
        extent = bbox.get_extent().max()
        eye = center + np.array([0, 0, extent * 1.8])
        up = np.array([0.0, 1.0, 0.0])

        if sys.platform.startswith("linux"):
            render_offscreen(mesh, spheres, center, eye, up, out_path)
        else:
            render_hidden_window(mesh, spheres, center, eye, up, out_path)
        print("saved", out_path)
