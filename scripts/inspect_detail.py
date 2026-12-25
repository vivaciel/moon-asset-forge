"""Compare a detail, its assembly and a player-distance view from real Forge packs."""
import argparse
import json
from pathlib import Path

import numpy as np

if __package__:
    from .observe import Scene, observe, read, WorldBounds
    from .perspective import camera, unit, vector
    from .inspector.preview_pack import bundle, program
else:
    from observe import Scene, observe, read, WorldBounds
    from perspective import camera, unit, vector
    from inspector.preview_pack import bundle, program


def bounds(scene, key):
    """Use actual vertices of the original branch in world space, not estimates."""
    lo, hi = np.full(3, np.inf), np.full(3, -np.inf)
    for node in scene.table.values():
        if key not in node.chain or node.mesh is None:
            continue
        p = np.einsum("ij,kj->ik", node.mesh[0], node.pose[:3, :3]) + node.pose[:3, 3]
        lo, hi = np.minimum(lo, p.min(0)), np.maximum(hi, p.max(0))
    if not np.isfinite(lo).all() or np.linalg.norm(hi-lo) < 1e-9:
        raise ValueError(f"{key}: no measurable mesh for automatic framing")
    return (lo+hi)/2, np.linalg.norm(hi-lo)/2


def detail_views(scene, watch, whole, distance, direction=(.38, .22, 1), width=360, height=240):
    if not np.isfinite(distance) or distance <= 0 or min(width, height) < 1:
        raise ValueError("expected positive viewing distance and image dimensions")
    axis = unit(vector(direction))
    views = []
    branch = {key: bounds(scene, key) for key in {whole, watch}}
    for name, key, fov in [("whole", whole, 38), ("detail", watch, 31), ("play", whole, 50)]:
        center, radius = branch[key]
        angle = np.arctan(np.tan(np.radians(fov/2)) * min(1, width/height))
        m = distance if name == "play" else 1.08*radius/np.sin(angle)
        views.append(dict(name=name, eye=(center + axis*m).tolist(), target=center.tolist(),
                          near=min(.05, float(m)*.05), fov=fov, width=width, height=height))
    return views


def cost(scene, key):
    return sum(len(n.mesh[3]) for n in scene.table.values() if key in n.chain and n.mesh is not None)


def changes(before, after, watch, whole):
    """Compare all loaded nodes and actual shader inputs, including shared finishes."""
    rows = []
    equal = {}

    def same_mesh(a, b):
        if a is None or b is None:
            return a is b
        pair = id(a), id(b)
        if pair not in equal:
            equal[pair] = all(np.array_equal(x, y) for x, y in zip(a, b))
        return equal[pair]

    for key in sorted(before.table.keys() | after.table.keys()):
        a, b = before.table.get(key), after.table.get(key)
        fields = []
        entry = dict(id=key, scope="watch" if any(watch in n.chain for n in (a, b) if n)
                     else "whole" if any(whole in n.chain for n in (a, b) if n) else "other")
        if a is None or b is None:
            fields.append("added" if a is None else "removed")
        else:
            fields.extend(k for k in sorted(a.row.keys() | b.row.keys()) if a.row.get(k) != b.row.get(k))
            if not np.array_equal(a.pose, b.pose):
                fields.append("worldPose")
            if "mesh" not in fields and not same_mesh(a.mesh, b.mesh):
                fields.append("mesh")
            if a.material_info != b.material_info or "material" in fields:
                entry["finish"] = [dict(name=n.row.get("material"), definition=n.material_info) for n in (a, b)]
                fields.append("finish")
        if fields:
            rows.append(dict(entry, fields=fields))
    return rows


def inspect_detail(before, after, watch, output, *, whole=None, views=None, distance=None,
                   direction=(.38, .22, 1), width=360, height=240, world=None, image=True, three=None):
    """Write the chosen cameras, per-view observations and a compact comparison."""
    scenes = [s if isinstance(s, Scene) else Scene(s) for s in (before, after)]
    if watch not in scenes[0].table:
        raise ValueError(f"unknown target: {watch}")
    whole = whole or scenes[0].table[watch].chain[0]
    for scene in scenes:
        if watch not in scene.table or whole not in scene.table[watch].chain:
            raise ValueError(f"expected {watch} under {whole} in both inputs")
    if (views is None) == (distance is None):
        raise ValueError("supply a player distance or an explicit views list")
    if views is None:
        views = detail_views(scenes[0], watch, whole, distance, direction, width, height)
    if not isinstance(views, list) or not views:
        raise ValueError("expected named cameras")
    specs, names = [], set()
    for view in views:
        if not isinstance(view, dict):
            raise ValueError("expected named camera objects")
        spec = dict({"width": width, "height": height, "near": .05}, **view)
        camera(spec)
        name = spec["name"]
        if not isinstance(name, str) or not name or name in names:
            raise ValueError("expected unique nonempty camera names")
        if three and spec.get("up", [0, 1, 0]) != [0, 1, 0]:
            raise ValueError("inspector requires +Y up")
        names.add(name)
        specs.append(spec)
    opts = dict(fog=False, fixedViews=True, views=specs)
    if world:
        world = WorldBounds(world)
    if image:
        from PIL import Image
    if three:
        engine = program(three)
    out = Path(output)
    out.mkdir(parents=True)
    write(out / "views.json", opts)
    delta = changes(*scenes, watch, whole)
    summary = dict(watch=watch, whole=whole, scope="loaded packs, opaque CPU colour",
                   complete=True, appearanceVerified=False, changed=len(delta),
                   outsideWatch=sum(row["scope"] != "watch" for row in delta),
                   materialChanges=sum("finish" in row for row in delta),
                   hostCheck="check roughness and metallic in the inspector",
                   triangles={name: [cost(scene, key) for scene in scenes]
                              for name, key in [("whole", whole), ("detail", watch)]},
                   views=[], report=str(out / "report.json"), cameras=str(out / "views.json"))
    if three:
        summary["host"] = {}
        for side, scene in zip(("before", "after"), scenes):
            page = out / (side+".html")
            page.write_text(bundle(scene.packs, opts, engine), encoding="utf-8")
            summary["host"][side] = str(page)
    measurements = []
    for i, spec in enumerate(specs, 1):
        row = dict(name=spec["name"], visible=[], warnings=[])
        pair = {}
        for side, scene in zip(("before", "after"), scenes):
            report, rgb = observe(scene, spec, watch=[watch], world=world)
            pair[side] = report
            if image:
                report["image"] = f"{i:03}-{side}.png"
                Image.fromarray(rgb).save(out / report["image"])
            target = report["targets"][0]
            row["visible"].append(target["visiblePixels"])
            reasons = [k for k in ("tiedPixels", "nearClipped", "screenClipped") if target[k]]
            if not target["visiblePixels"] or target["status"] == "unknown":
                reasons.append(target["status"])
            if not report["complete"]:
                summary["complete"] = False
                reasons.append("missingResources")
            if "coverage" in report and report["coverage"]["status"] != "covered":
                reasons.append("coverage:" + report["coverage"]["status"])
            row["warnings"].extend(side + ":" + r for r in reasons)
            if side == "before":
                first = rgb.astype(np.int16)
        row["changedPixels10"] = int((np.abs(first-rgb).max(2) >= 10).sum())
        if not row["warnings"]:
            del row["warnings"]
        summary["views"].append(row)
        measurements.append(pair)
    write(out / "report.json", dict(summary, changes=delta, observations=measurements))
    return summary


def write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, allow_nan=False, indent=2) + "\n", encoding="utf-8")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--before", nargs="+", type=Path, required=True)
    p.add_argument("--after", nargs="+", type=Path, required=True)
    p.add_argument("--watch", required=True, help="instance path or zone/path")
    p.add_argument("--whole", help="enclosing instance, defaults to the top-level ancestor")
    m = p.add_mutually_exclusive_group(required=True)
    m.add_argument("--views", type=Path, help="fixed named cameras as in sightline.py")
    m.add_argument("--distance", type=float, help="play view eye-to-target distance in metres")
    p.add_argument("--direction", type=float, nargs=3, default=[.38, .22, 1], help="world vector from target toward eye")
    p.add_argument("--width", type=int, default=360)
    p.add_argument("--height", type=int, default=240)
    p.add_argument("--world", type=Path, help="shared world manifest for coverage")
    p.add_argument("--three", type=Path, help="optional local three-0.174.0.tgz for WebGL inspector pages")
    p.add_argument("--no-image", action="store_true")
    p.add_argument("-o", "--output", type=Path, required=True)
    args = vars(p.parse_args())
    try:
        with np.errstate(over="raise", invalid="raise", divide="raise"):
            if args["views"]:
                args["views"] = read(args["views"])["views"]
            args["image"] = not args.pop("no_image")
            print(json.dumps(inspect_detail(**args), ensure_ascii=False, allow_nan=False))
    except (ValueError, TypeError, OSError, KeyError, ArithmeticError, ImportError, AttributeError) as err:
        p.error(str(err))


if __name__ == "__main__":
    main()
