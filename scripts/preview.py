"""Optional independent OBJ inspection. Needs trimesh, NumPy and Pillow."""
from pathlib import Path
import argparse
import hashlib
import json
import os
import re
from collections import Counter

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


def raster(points, faces, width, height, *, probe=None):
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
        inside = (u >= -1e-8) & (v >= -1e-8) & (u + v <= 1.00000001)
        if probe is not None:
            # Keep one real in-frame sample per instance, before depth testing.
            owners, samples = probe
            owner = owners[i]
            if samples[owner] is None:
                pixel = inside.argmax()
                if inside.flat[pixel]:
                    samples[owner] = (top + pixel // inside.shape[1], left + pixel % inside.shape[1])
        hit = inside & (d > z[region])
        z[region][hit] = d[hit]
        ids[region][hit] = i
        weights[region][hit] = np.stack((1-u[hit]-v[hit], u[hit], v[hit]), axis=1)
    return z, ids, weights


def load(path, *, quiet=False):
    obj = trimesh.load(path, process=False, force="mesh")
    assert obj.visual.kind == "vertex" and obj.is_winding_consistent
    assert obj.area_faces.min() > 0
    if not quiet:
        print(obj.bounds, len(obj.vertices), len(obj.faces))
    return obj


LIGHT = unit(np.array([-0.55, 0.93, 0.34]))


def face_probe(ranges, count):
    # Trimesh loads the single Forge mesh with process=False in export order.
    if (not isinstance(ranges, list) or not 1 <= len(ranges) <= 20000
            or any(not isinstance(r, list) or len(r) != 2 or type(r[0]) is not int
                   or not 0 < r[0] <= count or not isinstance(r[1], str) for r in ranges)):
        raise ValueError("invalid face ranges")
    lengths = np.diff([0] + [r[0] for r in ranges])
    if ranges[-1][0] != count or np.any(lengths <= 0):
        raise ValueError("face ranges do not match OBJ")
    return np.repeat(np.arange(len(ranges), dtype=np.int32), lengths), [None] * len(ranges)


def hidden_samples(probe, ids, ranges, capture=None):
    # The last bin absorbs the -1 background. Offscreen and subpixel
    # geometry without a sample is not evidence of occlusion.
    owners, samples = probe
    visible = np.zeros(len(owners) + 1, dtype=bool)
    visible[ids] = True
    seen = set(np.unique(owners[visible[:-1]]))
    selected = capture.get("selected") if capture is not None else None
    if selected is not None:
        if any(ranges[i][1] == selected for i in seen):
            capture["visibility"] = "visible"
            return None
        capture["visibility"] = "unsampled"
    groups = {}
    for i, point in enumerate(samples):
        if point is None or i in seen or ids[point] < 0:
            continue
        name = ranges[i][1]
        if selected is not None:
            if name != selected:
                continue
            capture["visibility"] = "hidden"
        # Only group the displayed examples, never merge the actual masks.
        # Numbered copies can sit behind several different surfaces.
        family = re.sub(r"(?:[_/-]-?[0-9]+)+$", "", name)
        front = ranges[owners[ids[point]]][1]
        groups.setdefault(family, []).append((name, front))
    if not groups:
        return None
    examples = []
    for group in sorted(groups.values(), key=len, reverse=True)[:3]:
        front = Counter(f for _, f in group).most_common(1)[0][0]
        name = next(n for n, f in group if f == front)
        examples.append({"id": name, "behind": front, "count": len(group)})
    return {"count": sum(map(len, groups.values())), "examples": examples,
            "hint": "本机位有投影但未露出。按编号归组，behind 是示例采样点前方的物件。贴面搜「贴在上面」。"}


def protected_faces(count, ranges, keep):
    if not keep:
        return None
    if not ranges:
        raise ValueError("--keep 需要从配方出图，或沿用同一 OBJ 的预览记录")
    owners, _ = face_probe(ranges, count)
    chosen = np.zeros(len(ranges), dtype=bool)
    for name in keep:
        hits = [i for i, (_, key) in enumerate(ranges)
                if key == name or key.startswith(name + "/")]
        if not hits:
            raise ValueError(f"--keep 找不到可绘制的主体 {name}")
        chosen[hits] = True
    return chosen[owners]


def render(obj, view, light_view, paint=None, options=None, *, ranges=None, capture=None,
           mist=0, protected=None):
    points, faces = np.asarray(obj.vertices), np.asarray(obj.faces)
    light = LIGHT
    sun = project(points, light_view, 2048, 2048)
    shadow = raster(sun, faces, 2048, 2048)[0]
    width, height = 2400, 1800
    style = (paint or {}).get("print", {})
    if options is None:
        options = style.get("settings")
    if "pixel" in style:
        cells = int(300/style["pixel"] + .5)
        width, height = 4*cells, 3*cells
    camera = project(points, view, width, height)
    probe = face_probe(ranges, len(faces)) if ranges is not None else None
    depth, ids, weights = raster(camera, faces, width, height, probe=probe)
    if probe is not None and capture is not None:
        summary = hidden_samples(probe, ids, ranges, capture)
        if summary:
            capture["occlusion"] = summary
    frame = np.full((height, width, 3), [247, 245, 238], dtype=np.uint8)
    source = colors = np.asarray(obj.visual.vertex_colors)[:, :3]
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
            shades = colors[tri]
            if protected is not None and paint is not None:
                chosen = protected[index]
                shades[chosen] = source[tri[chosen]]
            rgb = np.einsum('ijk,ij->ik', shades, w)
            surface = None
            if style.get("height") or style.get("valley") or style.get("brush") or style.get("pigment"):
                surface = np.einsum('ijk,ij->ik', points[tri], w)
            yield block, mask, index, visible, rgb, surface

    if options is not None:
        paint_pixels(frame, ids, depth, obj.face_normals, strength, paint, options, samples(),
                     axes=basis(view["eye"]), span=light_view["width"], protected=protected,
                     elevation=(points[:,1].min(),points[:,1].max()))
    else:
        if paint is not None:
            frame[:] = paint["paper"]
        for block, mask, index, visible, rgb, _ in samples():
            shade = 0.63 + visible * (0.08 + 0.52 * strength[index])
            frame[block][mask] = np.clip(rgb * shade[:, None], 0, 255)
    if mist:
        # Camera-space depth is in pixels. A fixed camera retains the same
        # fade after editing, even if the nearest visible surface changes.
        paper = paint["paper"] if paint else np.array([247, 245, 238])
        air = paper * .72 + np.array([130, 192, 235]) * .28
        for row in range(0, height, 100):
            block = slice(row, row+100)
            mask = ids[block] >= 0
            if protected is not None:
                mask[mask] = ~protected[ids[block][mask]]
            t = np.clip(.5 - 1.6 * depth[block][mask] / width, 0, 1)
            amount = (mist * t*t * (3-2*t))[:, None]
            tone = frame[block][mask]
            frame[block][mask] = np.rint(tone + (air-tone)*amount)
    mode = Image.Resampling.NEAREST if "pixel" in style else Image.Resampling.LANCZOS
    return Image.fromarray(frame).resize((1200, 900), mode)


def compare(objects, view, output, paint=None, options=None, *, frame_with=(),
            same_look=False, fixed_light=None, capture=None, left_look=None, ranges=None, layers=None):
    # Fit both the orthographic camera and the shadow map to the same set
    # of vertices. Reference meshes never participate in drawing or shadows.
    points = np.concatenate([obj.vertices for obj in (*objects, *frame_with)])
    camera = frame(points, view["eye"], 4/3)
    camera.update(view)
    light = fixed_light or frame(points, LIGHT, 1)
    if fixed_light is not None:
        # A newly added object can be off camera but still cast a shadow.
        # Refit the shadow map for both sides if it no longer covers the mesh.
        projected = project(points, light, 2048, 2048)[:, :2]
        if projected.min() < 1 or projected.max() >= 2047:
            light = frame(points, LIGHT, 1)
    if capture is not None:
        capture.update(camera=camera, light=light)
    pictures = []
    for i, obj in enumerate(objects):
        look = (paint, options)
        if i < len(objects) - 1:
            if left_look is not None:
                look = left_look
            elif not same_look:
                look = (None, None)
        pictures.append(render(obj, camera, light, *look, capture=capture,
                               ranges=ranges if i == len(objects) - 1 else None,
                               **(layers[i] if layers else {})))
    if len(objects) == 1:
        image = pictures[0]
    else:
        pair = Image.new("RGB", (2400, 900), (247, 245, 238))
        for i, picture in enumerate(pictures):
            pair.paste(picture, (1200*i, 0))
        image = pair.resize((1800, 675), Image.Resampling.LANCZOS)
    if capture is None:
        image.save(output)
    else:
        with output.open("xb") as stream:
            image.save(stream, format="PNG")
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


def saved_frame(record, key):
    value = record.get(key)
    if not isinstance(value, dict) or set(value) != {"eye", "center", "width"}:
        raise ValueError(f"invalid saved {key}")
    for field in ("eye", "center"):
        v = value[field]
        if (not isinstance(v, list) or len(v) != 3 or
                any(type(x) not in (int, float) or not np.isfinite(x) for x in v)):
            raise ValueError(f"invalid saved {key} {field}")
    unit(value["eye"])
    width = value["width"]
    if type(width) not in (float, int) or not np.isfinite(width) or width <= 0:
        raise ValueError(f"invalid saved {key} width")
    return value


def save_preview(args):
    """Two models share a look. The same OBJ can compare two looks."""
    from print_shading import palette, settings
    dest, record = args.output, args.save_view
    if (not dest or dest.suffix.lower() != ".png" or record.suffix.lower() != ".json"
            or args.views or args.path.is_dir()):
        raise ValueError("--save-view needs an OBJ, --output NEW.png and a new JSON path")
    for path in (dest, record):
        if path.exists() or path.is_symlink():
            raise ValueError(f"choose a new output path: {path}")
    previous = {}
    if args.like:
        previous = json.loads(args.like.read_bytes())
        if not isinstance(previous, dict) or previous.get("format") != "forge-preview@1":
            raise ValueError("expected preview.json from a previous build")
    if previous and args.eye is None:
        view = saved_frame(previous, "camera")
        light = saved_frame(previous, "light")
    else:
        view = {"eye": args.eye or [0.39, 0.88, 1]}
        light = None

    def card(name, override):
        if override is None:
            value = previous.get(name)
        elif str(override) == "none":
            value = None
        else:
            value = json.loads(override.read_bytes())
            if value is None:
                raise ValueError(f"invalid {name} file")
        if value is not None and not isinstance(value, dict):
            raise ValueError(f"invalid {name} card")
        return value

    art = card("art", args.art)
    render_card = card("render", args.render)
    plain = False
    if art and art.get("print"):
        if args.art and not args.render:
            render_card = None
        plain = str(args.render) == "none" or (
            not args.art and not args.render and previous.get("paletteOnly", False))
    paint = palette(art, plain=plain) if art is not None else None
    options = settings(render_card) if render_card is not None else None
    capture = dict(format="forge-preview@1", art=art, render=render_card)
    if plain:
        capture["paletteOnly"] = True
    if args.detail_view:
        detail = args.detail_view
        view = dict(eye=view["eye"], center=detail["center"], width=detail["width"])
        capture["selected"] = detail["id"]
    # Relative hints only. A snapshot is never authority to read a recipe.
    capture["model"] = os.path.relpath(args.path, record.parent)
    if args.recipe:
        capture["recipe"] = os.path.relpath(args.recipe, record.parent)
    elif (args.like and isinstance(previous.get("model"), str)
          and isinstance(previous.get("recipe"), str)
          and os.path.abspath(args.like.parent / previous["model"]) == os.path.abspath(args.path)):
        capture["recipe"] = os.path.relpath(args.like.parent / previous["recipe"], record.parent)
    left_look = None
    inputs = [args.compare, args.path] if args.compare else [args.path]
    same = args.compare and args.compare.samefile(args.path)
    if same:
        model = load(args.path, quiet=True)
        objects = [model, model]
        if args.art or args.render or args.mist is not None or args.keep:
            old_art, old_render = previous.get("art"), previous.get("render")
            left_look = (palette(old_art, plain=previous.get("paletteOnly", False)) if old_art is not None else None,
                         settings(old_render) if old_render is not None else None)
            capture["comparison"] = "looks"
    else:
        objects = [load(p, quiet=True) for p in inputs]
        if args.compare:
            capture["comparison"] = "models"
    ranges = json.loads(args.face_ranges.read_bytes()) if args.face_ranges else None
    mist = args.mist if args.mist is not None else previous.get("mist", 0)
    keep = args.keep if args.keep is not None else previous.get("keep", [])
    if args.keep == ["none"]:
        keep = []
    layers = []
    for i, (path, obj) in enumerate(zip(inputs, objects)):
        reference = i == 0 and left_look is not None
        level = previous.get("mist", 0) if reference else mist
        keys = previous.get("keep", []) if reference else keep
        if type(level) not in (float, int) or not 0 <= level <= 1:
            raise ValueError("--mist 应在 0 到 1 之间")
        if not isinstance(keys, list) or not all(isinstance(k, str) and k for k in keys):
            raise ValueError("invalid --keep IDs")
        # Never transfer triangle indices to a different OBJ.
        rows = ranges if i == len(objects)-1 or same else None
        if rows or keys or previous.get("faceRanges"):
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            if not rows and digest == previous.get("modelHash"):
                rows = previous.get("faceRanges")
            if rows and i == len(objects)-1:
                capture.update(modelHash=digest, faceRanges=rows)
        layers.append(dict(mist=level, protected=protected_faces(len(obj.faces), rows, keys)))
    if mist:
        capture["mist"] = mist
    if keep:
        capture["keep"] = keep
    refs = [load(p, quiet=True) for p in args.frame_with or ()]
    with record.open("x", encoding="utf8") as stream:
        try:
            compare(objects, view, dest, paint, options, frame_with=refs,
                    same_look=True, fixed_light=light, capture=capture, left_look=left_look,
                    ranges=ranges, layers=layers)
            json.dump(capture, stream, ensure_ascii=False, allow_nan=False, indent=2)
            stream.write("\n")
        except BaseException:
            record.unlink(missing_ok=True)
            raise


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
    parser.add_argument("--mist", type=float, help=argparse.SUPPRESS)
    parser.add_argument("--keep", action="append", help=argparse.SUPPRESS)
    parser.add_argument("--face-ranges", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("--detail-view", type=json.loads, help=argparse.SUPPRESS)
    parser.add_argument("--save-view", type=Path, help="save camera and look; compare models or two looks on the same OBJ")
    parser.add_argument("--recipe", type=Path, help="record a source hint with --save-view")
    parser.add_argument("--like", type=Path, help="reuse a saved preview with --save-view")
    args = parser.parse_args()
    if args.save_view:
        try:
            save_preview(args)
        except (ValueError, OSError, TypeError, OverflowError, AssertionError, AttributeError) as exc:
            parser.error(str(exc) or "expected a valid Forge vertex-color OBJ")
        raise SystemExit(0)
    if args.like or args.recipe:
        parser.error("--like and --recipe require --save-view NEW.json")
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
