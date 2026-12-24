"""Compare one target along a fixed set of player cameras, without averaging away losses."""
import argparse
import json
from pathlib import Path

import numpy as np

if __package__:
    from .observe import Scene, observe, read
    from .perspective import camera
else:
    from observe import Scene, observe, read
    from perspective import camera


def same_target(before, after, key):
    """Conservative check: even a depth change can leave the 2D silhouette unchanged."""
    def meshes(scene):
        return {k: n for k, n in scene.table.items() if key in n.chain and n.mesh is not None}

    a, b = meshes(before), meshes(after)
    return a.keys() == b.keys() and all(
        np.array_equal(n.pose, b[k].pose)
        and np.array_equal(n.mesh[0], b[k].mesh[0])
        and np.array_equal(n.mesh[3], b[k].mesh[3])
        for k, n in a.items())


def measure(scene, key, spec, image):
    masks = {}
    watch = [key] if key in scene.table else []
    report, rgb = observe(scene, spec, watch, image=image, projections=masks)
    target = report["targets"][0] if watch else dict(
        status="missingTarget", visiblePixels=None, projectedPixels=None, visibleRatio=None, occluders=[])
    target["complete"] = report["complete"]
    reasons = []
    if not report["complete"]:
        reasons.append("missingModels")
    if not target["projectedPixels"] or target["status"] == "unknown":
        reasons.append(target["status"])
    else:
        reasons.extend(k for k in ("nearClipped", "screenClipped", "tiedPixels") if target[k])
    return report, target, masks.get(key), rgb, reasons


def compare(before, after, watch, views, output=None):
    """Accept path lists or prepared Scenes. views is an ordered list of named cameras."""
    names = set()
    if not isinstance(views, list) or not views:
        raise ValueError("expected a nonempty views array")
    for spec in views:
        camera(spec)
        name = spec.get("name")
        if not isinstance(name, str) or not name.strip() or name in names:
            raise ValueError("each camera needs a unique nonempty name")
        names.add(name)

    scenes = [p if isinstance(p, Scene) else Scene(p) for p in (before, after)]
    old, new = scenes
    if watch not in old.table and watch not in new.table:
        raise ValueError(f"unknown target: {watch}")
    shared = []
    if old.zones != new.zones:
        shared.append("zonesChanged")
    if not same_target(old, new, watch):
        shared.append("targetGeometryChanged")
    result = dict(watch=watch, improved=[], regressed=[], unchanged=[], uncertain=[], views=[])
    if output is not None:
        from PIL import Image
        output = Path(output)
        output.mkdir(parents=True)

    for i, spec in enumerate(views, 1):
        name = spec["name"]
        row = dict(name=name, reasons=shared.copy())
        masks = []
        for side, scene in zip(("before", "after"), scenes):
            report, item, mask, rgb, reasons = measure(scene, watch, spec, output is not None)
            if i == 1:
                fields = ("packs", "instances", "triangles", "missingCount", "missing")
                result[side] = {k: report[k] for k in fields}
            row["camera"] = report["camera"]
            row[side] = item
            masks.append(mask)
            row["reasons"].extend(f"{side}:{why}" for why in reasons)
            if output is not None:
                item["image"] = f"{i:03}-{side}.png"
                Image.fromarray(rgb).save(output / item["image"])
        if not np.array_equal(*masks):
            row["reasons"].append("projectionChanged")
        change = "uncertain"
        if not row["reasons"]:
            delta = row["after"]["visiblePixels"] - row["before"]["visiblePixels"]
            change = "improved" if delta > 0 else "regressed" if delta < 0 else "unchanged"
        row["change"] = change
        result[change].append(name)
        result["views"].append(row)
    if output is not None:
        (output / "report.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n",
                                            encoding="utf-8")
    return result


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--before", nargs="+", type=Path, required=True)
    p.add_argument("--after", nargs="+", type=Path, required=True)
    p.add_argument("--watch", required=True, help="id or zone/id, includes children")
    p.add_argument("--views", type=Path, required=True, help="JSON object with a views array")
    p.add_argument("-o", "--output", type=Path, help="new directory for per-view PNGs and report.json")
    args = p.parse_args()
    try:
        with np.errstate(over="raise", invalid="raise", divide="raise"):
            result = compare(args.before, args.after, args.watch, read(args.views)["views"], args.output)
        print(json.dumps(result, ensure_ascii=False, allow_nan=False))
    except (OSError, ValueError, KeyError, TypeError, ArithmeticError, ImportError, AttributeError) as exc:
        p.error(str(exc))


if __name__ == "__main__":
    main()
