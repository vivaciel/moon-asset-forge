"""Compare one target along a fixed set of player cameras, without averaging away losses."""
import argparse
from collections import Counter
import json
from pathlib import Path

import numpy as np

if __package__:
    from .observe import Scene, WorldBounds, observe, print_brief, read
    from .perspective import camera
else:
    from observe import Scene, WorldBounds, observe, print_brief, read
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


def measure(scene, key, spec, image, world):
    masks = {}
    watch = [key] if key in scene.table else []
    report, rgb = observe(scene, spec, watch, image=image, projections=masks, world=world)
    target = report["targets"][0] if watch else dict(
        status="missingTarget", visiblePixels=None, projectedPixels=None, visibleRatio=None, occluders=[])
    target["complete"] = report["complete"]
    reasons = []
    if "coverage" in report:
        coverage = target["coverage"] = report["coverage"]
        if world is not None and coverage["status"] != "covered":
            reasons.append("missingZones" if coverage["status"] == "missing" else "coverageUnknown")
    if not report["complete"]:
        reasons.append("missingModels")
    if not target["projectedPixels"] or target["status"] == "unknown":
        reasons.append(target["status"])
    else:
        reasons.extend(k for k in ("nearClipped", "screenClipped", "tiedPixels") if target[k])
    return report, target, masks.get(key), rgb, reasons


def compare(before, after, watch, views, output=None, *, image=True,
            world=None, before_world=None, after_world=None):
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

    if world is not None:
        if before_world is not None or after_world is not None:
            raise ValueError("use --world or a before/after pair")
        before_world = after_world = WorldBounds(world)
    elif before_world is not None or after_world is not None:
        if before_world is None or after_world is None:
            raise ValueError("supply both --before-world and --after-world")
        before_world, after_world = WorldBounds(before_world), WorldBounds(after_world)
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
    render_images = output is not None and image
    if render_images:
        from PIL import Image
    if output is not None:
        output = Path(output)
        output.mkdir(parents=True)

    for i, spec in enumerate(views, 1):
        name = spec["name"]
        row = dict(name=name, reasons=shared.copy())
        masks = []
        for side, scene, bounds in (("before", old, before_world), ("after", new, after_world)):
            report, item, mask, rgb, reasons = measure(scene, watch, spec, render_images, bounds)
            if i == 1:
                fields = ("packs", "instances", "triangles", "missingCount", "missing")
                result[side] = {k: report[k] for k in fields}
            row["camera"] = report["camera"]
            row[side] = item
            masks.append(mask)
            row["reasons"].extend(f"{side}:{why}" for why in reasons)
            if render_images:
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


def _examples(result, brief, sides, shared):
    """Bound the number shown, scanning the entire route for late failures."""
    rows = result["views"]
    first = {}
    reasons = Counter()
    coverage = {s: Counter() for s in sides}
    for row in rows:
        first.setdefault(row["change"], row)
        reasons.update(row["reasons"])
        for side in sides:
            target = row[side]
            if target.get("tiedPixels"):
                first.setdefault("tie", row)
            if "coverage" in target:
                status = target["coverage"]["status"]
                coverage[side][status] += 1
                if status != "covered":
                    first.setdefault(status, row)
    priority = ("regressed", "uncertain", "missing", "unknown", "tie", "improved", "unchanged")
    selected = {first[key]["name"]: first[key] for key in priority if key in first}
    classes = ("regressed", "uncertain", "improved", "unchanged")
    brief.update(total=len(rows), counts={k: len(result[k]) for k in classes},
                 omitted=len(rows)-len(selected), reasonCounts=dict(reasons))
    if not shared:
        brief["coverageCounts"] = {s: dict(coverage[s]) for s in sides}
    for key in classes:
        brief[key] = [name for name, row in selected.items() if row["change"] == key]
    return selected.values()


def brief_sightline(result):
    """Keep all short routes. On longer routes, count every view before sampling."""
    sides = ("before", "after")
    # Coverage is independent of missing meshes. A world comparison without a
    # manifest is still local even when every camera is classified unchanged.
    rows = result["views"]
    coverage = [row[s].get("coverage") for row in rows for s in sides]
    shared = all(c == coverage[0] for c in coverage)
    brief = dict(watch=result["watch"])
    if len(rows) > 8:
        rows = _examples(result, brief, sides, shared)
    else:
        brief.update({k: result[k] for k in ("improved", "regressed", "unchanged", "uncertain")})
    brief.update(scope="visible pixel counts only",
                 columns=["beforeVisible", "beforeProjected", "afterVisible", "afterProjected"], pixels={})
    brief["complete"] = all(result[s]["missingCount"] == 0 for s in sides)
    for side in sides:
        if result[side]["missingCount"]:
            brief[side] = {k: result[side][k] for k in ("missingCount", "missing")}
    if shared and coverage[0]:
        brief["coverage"] = coverage[0]
    for row in rows:
        name = row["name"]
        brief["pixels"][name] = [row[s][k] for s in sides for k in ("visiblePixels", "projectedPixels")]
        issues = {}
        if row["reasons"]:
            issues["reasons"] = row["reasons"]
        for side in sides:
            t = row[side]
            fields = {k: t[k] for k in ("nearClipped", "screenClipped", "tiedPixels") if t.get(k)}
            if not shared and "coverage" in t:
                brief.setdefault("coverageByView", {}).setdefault(name, {})[side] = t["coverage"]
            if fields:
                issues[side] = fields
        if issues:
            brief.setdefault("issues", {})[name] = issues
        if row["change"] == "regressed" and row["after"]["occluders"]:
            brief.setdefault("mainOccluder", {})[name] = row["after"]["occluders"][0]
    return brief


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--before", nargs="+", type=Path, required=True)
    p.add_argument("--after", nargs="+", type=Path, required=True)
    p.add_argument("--world", type=Path, help="world.json shared by both versions for zone coverage")
    p.add_argument("--before-world", type=Path, help="before world.json, requires --after-world")
    p.add_argument("--after-world", type=Path, help="after world.json, requires --before-world")
    p.add_argument("--watch", required=True, help="id or zone/id, includes children")
    p.add_argument("--views", type=Path, required=True, help="JSON object with a views array")
    p.add_argument("--brief", action="store_true",
                   help="summarize routes over 8 views by counts and examples; -o saves full report.json")
    p.add_argument("--no-image", action="store_true", help="with -o, save only report.json")
    p.add_argument("-o", "--output", type=Path, help="new directory for per-view PNGs and report.json")
    args = p.parse_args()
    try:
        with np.errstate(over="raise", invalid="raise", divide="raise"):
            result = compare(args.before, args.after, args.watch, read(args.views)["views"], args.output,
                             image=not args.no_image, world=args.world,
                             before_world=args.before_world, after_world=args.after_world)
        if args.brief:
            print_brief(brief_sightline(result), args.output)
        else:
            print(json.dumps(result, ensure_ascii=False, allow_nan=False))
    except (OSError, ValueError, KeyError, TypeError, ArithmeticError, ImportError, AttributeError) as exc:
        p.error(str(exc))


if __name__ == "__main__":
    main()
