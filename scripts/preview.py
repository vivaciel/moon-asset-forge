"""Optional independent OBJ inspection. Needs trimesh, NumPy and Pillow."""
from pathlib import Path
import argparse

import numpy as np
import trimesh
from PIL import Image


def unit(v):
    return v / np.linalg.norm(v)


def project(points, direction, width, height):
    side = unit(np.cross([0, 1, 0], direction))
    up = np.cross(direction, side)
    p = np.einsum("ij,kj->ik", points, [side, -up, direction])
    p -= (p.min(axis=0) + p.max(axis=0)) / 2
    scale = 0.91 * min(width / np.ptp(p[:, 0]), height / np.ptp(p[:, 1]))
    return p * scale + [width / 2, height / 2, 0]


def raster(points, faces, width, height):
    # Keep the closest triangle and its barycentric coordinates per pixel.
    z = np.full((height, width), -np.inf)
    ids = np.full(z.shape, -1, dtype=np.int32)
    weights = np.zeros((height, width, 3), dtype=np.float32)
    for i, (a, b, c) in enumerate(points[faces]):
        e, f = b - a, c - a
        det = e[0] * f[1] - e[1] * f[0]
        if abs(det) < 1e-9:
            continue
        left, top = np.ceil(np.minimum(np.minimum(a, b), c)[:2]).astype(int)
        right, bottom = np.maximum(np.maximum(a, b), c)[:2].astype(int)
        if left > right or top > bottom:
            continue
        x = np.arange(left, right + 1) - a[0]
        y = np.arange(top, bottom + 1)[:, None] - a[1]
        u = (x * f[1] - y * f[0]) / det
        v = (y * e[0] - x * e[1]) / det
        d = a[2] + u * e[2] + v * f[2]
        region = np.s_[top:bottom + 1, left:right + 1]
        hit = (u >= -1e-8) & (v >= -1e-8) & (u + v <= 1.00000001) & (d > z[region])
        z[region][hit] = d[hit]
        ids[region][hit] = i
        weights[region][hit] = np.stack((1-u[hit]-v[hit], u[hit], v[hit]), axis=1)
    return z, ids, weights


def render(path, eye):
    obj = trimesh.load(path, process=False, force="mesh")
    assert obj.visual.kind == "vertex" and obj.is_winding_consistent
    assert obj.area_faces.min() > 0
    print(obj.bounds, len(obj.vertices), len(obj.faces))
    points, faces = np.asarray(obj.vertices), np.asarray(obj.faces)
    light = unit(np.array([-0.55, 0.93, 0.34]))
    sun = project(points, light, 2048, 2048)
    shadow = raster(sun, faces, 2048, 2048)[0]
    width, height = 2400, 1800
    camera = project(points, unit(np.array(eye)), width, height)
    _, ids, weights = raster(camera, faces, width, height)
    frame = np.full((height, width, 3), [247, 245, 238], dtype=np.uint8)
    colors = np.asarray(obj.visual.vertex_colors)[:, :3]
    strength = np.clip(np.sum(obj.face_normals * light, axis=1), 0, 1)
    for row in range(0, height, 100):
        block = slice(row, row+100)
        mask = ids[block] >= 0
        index = ids[block][mask]
        tri, w = faces[index], weights[block][mask]
        x, y, z = np.einsum('ijk,ij->ki', sun[tri], w)
        visible = z + 2.2 >= shadow[np.rint(y).astype(int), np.rint(x).astype(int)]
        rgb = np.einsum('ijk,ij->ik', colors[tri], w)
        shade = 0.63 + visible * (0.08 + 0.52 * strength[index])
        frame[block][mask] = np.clip(rgb * shade[:, None], 0, 255)
    return Image.fromarray(frame).resize((1200, 900), Image.Resampling.LANCZOS)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("path", type=Path)
    parser.add_argument("--eye", nargs=3, type=float, default=[0.39, 0.88, 1])
    parser.add_argument("--compare", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if not (args.eye[0] or args.eye[2]):
        parser.error("camera needs a nonvertical view direction")
    first = render(args.path, args.eye)
    output = args.output or args.path.with_suffix(".png")
    if args.compare:
        second = render(args.compare, args.eye)
        pair = Image.new("RGB", (2400, 900), (247, 245, 238))
        pair.paste(first, (0, 0))
        pair.paste(second, (1200, 0))
        pair.resize((1800, 675), Image.Resampling.LANCZOS).save(output)
    else:
        first.save(output)
