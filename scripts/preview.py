"""Optional independent OBJ inspection. Needs trimesh, NumPy and Pillow."""
from pathlib import Path
import argparse
import json

try:
    import numpy as np
    import trimesh
    from PIL import Image
except ModuleNotFoundError as exc:
    raise SystemExit(f"OBJ preview needs NumPy, Pillow and trimesh ({exc.name} missing). See docs/quick.md.")


def unit(v):
    return v / np.linalg.norm(v)


def basis(eye):
    v = np.asarray(eye, dtype=float)
    if v.shape != (3,) or not np.isfinite(v).all() or not np.linalg.norm(v):
        raise ValueError("eye needs three finite components and non-zero length")
    direction = unit(v)
    axis = [0, 1, 0] if direction[0] or direction[2] else [0, 0, -1]
    side = unit(np.cross(axis, direction))
    return np.array([side, -np.cross(direction, side), direction])


def frame(points, eye, aspect):
    axes = basis(eye)
    p = np.einsum("ij,kj->ik", points, axes)
    center = np.einsum("i,ij->j", (p.min(axis=0) + p.max(axis=0)) / 2, axes)
    span = max(np.ptp(p[:, 0]), np.ptp(p[:, 1]) * aspect) / 0.91
    return {"eye": list(eye), "center": center.tolist(), "width": float(span)}


def project(points, camera, width, height):
    span = float(camera["width"])
    center = np.asarray(camera["center"], dtype=float)
    if span <= 0 or not np.isfinite(span) or center.shape != (3,) or not np.isfinite(center).all():
        raise ValueError("camera requires finite center [x,y,z] and positive width in metres")
    p = np.einsum("ij,kj->ik", points - center, basis(camera["eye"]))
    return p * (width / span) + [width / 2, height / 2, 0]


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
        left, top = max(left, 0), max(top, 0)
        right, bottom = min(right, width-1), min(bottom, height-1)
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


def load(path):
    obj = trimesh.load(path, process=False, force="mesh")
    assert obj.visual.kind == "vertex" and obj.is_winding_consistent
    assert obj.area_faces.min() > 0
    print(obj.bounds, len(obj.vertices), len(obj.faces))
    return obj


LIGHT = unit(np.array([-0.55, 0.93, 0.34]))


def render(obj, view, light_view, paint=None, options=None):
    points, faces = np.asarray(obj.vertices), np.asarray(obj.faces)
    light = LIGHT
    sun = project(points, light_view, 2048, 2048)
    shadow = raster(sun, faces, 2048, 2048)[0]
    width, height = 2400, 1800
    camera = project(points, view, width, height)
    depth, ids, weights = raster(camera, faces, width, height)
    frame = np.full((height, width, 3), [247, 245, 238], dtype=np.uint8)
    colors = np.asarray(obj.visual.vertex_colors)[:, :3]
    strength = np.clip(np.sum(obj.face_normals * light, axis=1), 0, 1)
    if paint is not None or options is not None:
        from print_shading import color_blocks, paint_pixels
        colors = color_blocks(colors, paint)

    def samples():
        for row in range(0, height, 100):
            block = slice(row, row+100)
            mask = ids[block] >= 0
            index = ids[block][mask]
            tri, w = faces[index], weights[block][mask]
            x, y, z = np.einsum('ijk,ij->ki', sun[tri], w)
            visible = z + 2.2 >= shadow[np.rint(y).astype(int), np.rint(x).astype(int)]
            rgb = np.einsum('ijk,ij->ik', colors[tri], w)
            yield block, mask, index, visible, rgb

    if options is not None:
        paint_pixels(frame, ids, depth, obj.face_normals, strength, paint, options, samples())
    else:
        if paint is not None:
            frame[:] = paint["paper"]
        for block, mask, index, visible, rgb in samples():
            shade = 0.63 + visible * (0.08 + 0.52 * strength[index])
            frame[block][mask] = np.clip(rgb * shade[:, None], 0, 255)
    return Image.fromarray(frame).resize((1200, 900), Image.Resampling.LANCZOS)


def compare(objects, view, output, paint=None, options=None, *, frame_with=()):
    # Fit both the orthographic camera and the shadow map to the same set
    # of vertices. Reference meshes never participate in drawing or shadows.
    points = np.concatenate([obj.vertices for obj in (*objects, *frame_with)])
    camera = frame(points, view["eye"], 4/3)
    camera.update(view)
    light = frame(points, LIGHT, 1)
    pictures = [render(obj, camera, light) for obj in objects[:-1]]
    pictures.append(render(objects[-1], camera, light, paint, options))
    if len(objects) == 1:
        pictures[0].save(output)
    else:
        pair = Image.new("RGB", (2400, 900), (247, 245, 238))
        for i, picture in enumerate(pictures):
            pair.paste(picture, (1200*i, 0))
        pair.resize((1800, 675), Image.Resampling.LANCZOS).save(output)
    return camera


def review(folder, views_file=None):
    report = json.loads((folder / "report.json").read_bytes())
    intent = json.loads((folder / "intent.json").read_bytes())
    sources = {"selection": ("base", "preview")}
    if report["context"]["before"]["triangles"] is not None:
        sources["context"] = ("before", "after")
    default = [{"scope": key, "eye": [0.39, 0.88, 1]} for key in sources]
    views = json.loads(views_file.read_bytes()) if views_file else intent.get("views", default)
    if not isinstance(views, list) or not views:
        raise ValueError("expected a nonempty views array")
    actual = []
    for i, view in enumerate(views):
        if not isinstance(view, dict) or "eye" not in view:
            raise ValueError(f"views[{i}] needs an eye vector")
        scope = view.get("scope", "selection")
        if scope not in sources or set(view) - {"scope", "eye", "center", "width"}:
            raise ValueError(f"invalid view or unavailable scope at views[{i}]")
        paths = [folder / name / "scene.obj" for name in sources[scope]]
        output = folder / f"{i+1}-{scope}.png"
        actual.append(compare([load(p) for p in paths], {"scope":scope, **view}, output))
        print(output)
    (folder / "views.json").write_text(json.dumps(actual, indent=2) + "\n", encoding="utf8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("path", type=Path, help="OBJ file or focus-review directory")
    parser.add_argument("--eye", nargs=3, type=float, metavar=("X", "Y", "Z"),
                        help="Direction from the model to the camera, +Y up. Only ratios matter. "
                             "For a front view from slightly above, try --eye 0.15 0.45 2.")
    parser.add_argument("--compare", type=Path)
    parser.add_argument("--frame-with", type=Path, nargs="+", metavar="OBJ",
                        help="Fit the camera and shadow map to all supplied models. "
                             "Only the input and optional --compare are drawn.")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--views", type=Path, help="reuse a previous review's views.json")
    parser.add_argument("--art", type=Path, help="art profile, e.g. art/apricot@1.json")
    parser.add_argument("--render", type=Path, help="lighting profile, e.g. render/ink@1.json")
    args = parser.parse_args()
    paint = options = None
    if args.frame_with or args.art or args.render:
        if args.path.is_dir() or not args.output or args.output.suffix.lower() != ".png":
            kind = "--frame-with needs" if args.frame_with else "profiles require"
            parser.error(f"{kind} a scene OBJ and --output NEW.png")
        if args.output.exists() or args.output.is_symlink():
            parser.error("use a new output path")
        for path in args.frame_with or []:
            if path.suffix.lower() != ".obj" or not path.is_file():
                parser.error(f"--frame-with needs existing OBJ files, got {path}")
    if args.art or args.render:
        from print_shading import palette, settings
        try:
            paint = palette(args.art) if args.art else None
            options = settings(args.render) if args.render else None
        except (ValueError, OSError) as exc:
            parser.error(str(exc))
    if args.path.is_dir():
        if args.compare or args.output or args.eye:
            parser.error("set views in intent.json or pass --views for a review directory")
        review(args.path, args.views)
    else:
        if args.views:
            parser.error("--views needs a review directory")
        objects = [load(args.path)]
        if args.compare:
            objects.append(load(args.compare))
        refs = []
        if args.frame_with:
            seen = {p.resolve() for p in (args.path, args.compare) if p}
            for path in args.frame_with:
                if path.resolve() not in seen:
                    try:
                        refs.append(load(path))
                    except (AssertionError, OSError, ValueError, AttributeError) as exc:
                        parser.error(f"--frame-with cannot load {path} as a Forge OBJ: {exc}")
                    seen.add(path.resolve())
        compare(objects, {"eye": args.eye or [0.39, 0.88, 1]},
                args.output or args.path.with_suffix(".png"), paint, options,
                frame_with=refs)
