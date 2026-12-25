"""Observe one recipe pack or several world packs from a player camera."""
import argparse
from dataclasses import dataclass
import json
from pathlib import Path

import numpy as np

if __package__:
    from .zone_coverage import WorldBounds, read
    from .perspective import Frame, transform, unit, vector
else:
    from zone_coverage import WorldBounds, read
    from perspective import Frame, transform, unit, vector


@dataclass
class Node:
    zone: str
    row: dict
    pose: np.ndarray
    chain: tuple
    mesh: object
    tint: np.ndarray
    missing: str = ""
    material_info: object = None

    def identity(self, source=None):
        key = self.row["id"]
        result = dict(zone=self.zone, id=key, asset=self.row["asset"])
        if source:
            args = [str(source)]
            if self.zone:
                args.append(self.zone)
            result["find"] = ["world-find" if self.zone else "find", *args, "--id", key]
            result["focus"] = ["world-focus" if self.zone else "focus", *args, key]
        return result


def linear(rgb):
    if not np.isfinite(rgb).all() or rgb.min() < 0 or rgb.max() > 1:
        raise ValueError("invalid sRGB colour")
    return np.where(rgb <= .04045, rgb / 12.92, ((rgb + .055) / 1.055)**2.4)


def prototype(path):
    raw = read(path)
    pos, rgb, normal = [np.asarray(raw[k], float).reshape(-1, 3)
                        for k in ("positions", "colors", "normals")]
    faces = np.asarray(raw["indices"]).reshape(-1, 3)
    if (faces.dtype.kind not in "iu" or not len(faces) or faces.min() < 0
            or faces.max() >= len(pos) or not np.isfinite(pos).all()
            or pos.shape != rgb.shape or pos.shape != normal.shape
            or not np.isfinite(normal).all()):
        raise ValueError(f"{path}: invalid prototype")
    return pos, linear(rgb), normal, faces


class Scene:
    """Reusable snapshot. Reload explicitly when packs change."""
    def __init__(self, packs):
        self.packs = [Path(p) for p in packs]
        self.table, self.zone_records = _load(self.packs)
        self.zones = set(self.zone_records)


def load(packs):
    return Scene(packs).table


def _load(packs):
    if not packs:
        raise ValueError("expected at least one pack")
    nodes, zones, cache = {}, {}, {}
    for file in packs:
        pack = read(file)
        if (pack["packVersion"], pack["unit"], pack["rotation"], pack["up"],
                pack["handedness"], pack["forward"]) != (1, "m", "XYZW", "+Y", "right", "-Z"):
            raise ValueError(f"{file}: unsupported pack")
        zone = pack["zone"]
        name = zone["id"] if zone else None
        if name in zones or (len(packs) > 1 and not name):
            raise ValueError(f"{file}: expected distinct world zones")
        zones[name] = zone
        base = transform(zone) if zone else np.eye(4)
        rows = {r["id"]: r for r in pack["instances"]}
        if len(rows) != len(pack["instances"]):
            raise ValueError(f"{file}: duplicate id")
        meshes = {}
        root = file.parent.resolve()
        for key, rel in pack["meshes"].items():
            path = (file.parent / rel).resolve()
            if root not in path.parents or path.suffix != ".json":
                raise ValueError(f"{file}: unexpected mesh path")
            if path not in cache:
                cache[path] = prototype(path) if path.is_file() else None
            meshes[key] = cache[path]

        def visit(key, depth=0):
            full = name + "/" + key if name else key
            if full in nodes:
                return full
            if depth > 64 or key not in rows:
                raise ValueError(f"{full}: cyclic or missing parent")
            row = rows[key]
            parent = nodes[visit(row["parent"], depth+1)] if row["parent"] else None
            pose = np.einsum("ij,jk->ik", parent.pose if parent else base, transform(row))
            chain = (parent.chain if parent else ()) + (full,)
            mesh, missing = None, ""
            material = None
            tint = np.ones(3)
            if "external" in row:
                missing = row["external"] + "@" + row["version"]
            elif "mesh" in row:
                mesh = meshes.get(row["mesh"])
                if mesh is None:
                    missing = "mesh:" + row["mesh"]
                material = pack["materials"][row["material"]]
                tint = linear(vector(material["baseColor"]))
            nodes[full] = Node(name, row, pose, chain, mesh, tint, missing, material)
            return full

        for key in rows:
            visit(key)
    return dict(sorted(nodes.items())), zones


def render(frame, nodes, farthest=None):
    light = unit(np.array([-.45, .84, .32]))
    pending, owners = [], []
    size = count = 0
    for index, node in enumerate(nodes):
        if node.mesh is None:
            continue
        pos, color, normal, faces = node.mesh
        rotation = node.pose[:3, :3]
        xyz = np.einsum("ij,kj->ik", pos, rotation) + (node.pose[:3, 3] - frame.eye)
        xyz = np.einsum("ij,kj->ik", xyz, frame.axes)
        if farthest is not None:
            farthest[index] = xyz[:, 2].max()
        if frame.rgb is not None:
            # Pack v1 allows positive uniform scale.
            sun = np.einsum("ij,kj,k->i", normal, rotation, light) / np.linalg.norm(rotation[:, 0])
            rgb = color * node.tint * (.52 + .63*np.maximum(0, sun[:, None]))
            xyz = np.hstack([xyz, rgb])
        count += len(faces)
        for start in range(0, len(faces), 16384):
            batch = faces[start:start+16384]
            pending.append(xyz[batch])
            owners.append(np.full(len(batch), index, dtype=int))
            size += len(batch)
            if size >= 16384:
                frame.draw(np.concatenate(pending), np.concatenate(owners))
                pending, owners, size = [], [], 0
    if pending:
        frame.draw(np.concatenate(pending), np.concatenate(owners))
    return count


def observe(packs, spec, watch=(), picks=(), regions=(), source=None, image=True, *, projections=None, world=None):
    """Accept paths or Scene. Optionally collect exact projected masks by watch key."""
    scene = packs if isinstance(packs, Scene) else Scene(packs)
    table = scene.table
    nodes = list(table.values())
    for key in watch:
        if key not in table:
            raise ValueError(f"unknown target: {key}")
    groups = [np.array([key in n.chain for n in nodes]) for key in watch]
    frame = Frame(spec, groups, len(nodes), image)
    w, h = frame.width, frame.height
    for x, y, dx, dy in [(*p, 1, 1) for p in picks] + list(regions):
        if min(x, y) < 0 or min(dx, dy) < 1 or x+dx > w or y+dy > h:
            raise ValueError("pick or region outside camera")
    if world is None and source and None not in scene.zones and Path(source).is_file():
        world = source
    if world is not None and None in scene.zones:
        raise ValueError("--world requires world zone packs")
    if world is not None and not isinstance(world, WorldBounds):
        world = WorldBounds(world)
    farthest = np.zeros(len(nodes)) if world is not None else None
    count = render(frame, nodes, farthest)
    owner = frame.owner.reshape(h, w)

    def top(ids):
        freq = np.bincount(ids[ids >= 0])
        return [dict(nodes[i].identity(source), pixels=int(freq[i]))
                for i in np.argsort(-freq, kind="stable")[:5] if freq[i]]

    missing = [dict(n.identity(), resource=n.missing) for n in nodes if n.missing]
    report = dict(camera={"near": .05, "up": [0, 1, 0], **spec}, packs=[str(p) for p in scene.packs],
                  instances=len(nodes), triangles=count, visibleInstances=len(np.unique(owner[owner >= 0])),
                  tiedPixels=int(frame.ties.sum()), scope="loaded meshes, pixel centres",
                  complete=not missing, missingCount=len(missing), missing=missing[:5],
                  targets=[], picks=[], regions=[])
    if not watch and not picks and not regions:
        report["largest"] = top(owner)
    for key, (members, mask) in zip(watch, frame.masks):
        if projections is not None:
            projections[key] = mask.reshape(h, w)
        # A replacement of an ancestor suppresses meshes even on referenced children.
        unknown = [n for n, selected in zip(nodes, members) if n.missing and selected]
        unknown.extend(table[k] for k in table[key].chain[:-1] if table[k].missing)
        hits = frame.owner[mask]
        blocked = hits[~members[hits]]
        total, visible = len(hits), len(hits)-len(blocked)
        if unknown:
            status = "unknown"
        elif total:
            status = "occluded" if not visible else "partial" if len(blocked) else "visible"
        elif frame.in_frame[members].any():
            status = "unsampled"
        elif frame.past_near[members].any():
            status = "outside"
        elif any(n.mesh is not None and sel for n, sel in zip(nodes, members)):
            status = "clipped"
        else:
            status = "empty"
        item = dict(table[key].identity(source), status=status, visiblePixels=visible,
                    projectedPixels=total, visibleRatio=visible/total if total and not unknown else None,
                    nearClipped=bool(frame.near_clipped[members].any()),
                    screenClipped=bool(frame.screen_clipped[members].any()),
                    tiedPixels=int(frame.ties[mask].sum()), occluders=top(blocked))
        if unknown:
            item["unresolved"] = [dict(n.identity(), resource=n.missing) for n in unknown[:5]]
        if total:
            y, x = np.nonzero(mask.reshape(h, w))
            item["projectedBox"] = [int(x.min()), int(y.min()), int(np.ptp(x))+1, int(np.ptp(y))+1]
        report["targets"].append(item)
    for x, y in picks:
        i = owner[y, x]
        picked = nodes[i].identity(source) if i >= 0 else None
        report["picks"].append(dict(x=x, y=y, hit=picked, tied=bool(frame.ties[y*w+x])))
    for x, y, dx, dy in regions:
        ids = owner[y:y+dy, x:x+dx]
        report["regions"].append(dict(box=[x, y, dx, dy], background=int((ids < 0).sum()), hits=top(ids)))
    if world is not None:
        report["coverage"] = world.coverage(scene, frame, report["targets"], farthest)
    elif None not in scene.zones:
        report["coverage"] = dict(status="unknown", reason="worldNotProvided")
    return report, frame.rgb.reshape(h, w, 3) if image else None


def brief_observation(report):
    """Project the measured report without recomputing coverage or visibility."""
    def hit(item):
        return {k: item[k] for k in ("zone", "id", "pixels") if k in item}

    brief = {k: report[k] for k in ("complete", "tiedPixels", "coverage") if k in report}
    cam = report["camera"]
    brief["resolution"] = [cam["width"], cam["height"]]
    if not brief["complete"]:
        brief.update(missingCount=report["missingCount"], missing=report["missing"])
    if report["targets"]:
        brief["targets"] = []
        for t in report["targets"]:
            item = dict(hit(t), status=t["status"], visiblePixels=t["visiblePixels"],
                        projectedPixels=t["projectedPixels"])
            for k in ("tiedPixels", "nearClipped", "screenClipped", "unresolved"):
                if t.get(k):
                    item[k] = t[k]
            if t["occluders"]:
                item["occluders"] = [hit(x) for x in t["occluders"]]
            brief["targets"].append(item)
    if report["picks"]:
        brief["picks"] = [dict(p, hit=hit(p["hit"]) if p["hit"] else None) for p in report["picks"]]
    if report["regions"]:
        brief["regions"] = [dict(r, hits=[hit(x) for x in r["hits"]]) for r in report["regions"]]
    if "largest" in report:
        brief["largest"] = [hit(x) for x in report["largest"]]
    return brief


def print_brief(brief, output):
    details = str(output / "report.json") if output else "rerun with --no-image instead of --brief"
    print(json.dumps(dict(brief, details=details), ensure_ascii=False, allow_nan=False, separators=(",", ":")))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("packs", type=Path, nargs="+")
    p.add_argument("--camera", type=Path, required=True)
    p.add_argument("--watch", action="append", default=[], help="id or zone/id, includes children")
    p.add_argument("--pick", type=int, nargs=2, action="append", default=[], metavar=("X", "Y"))
    p.add_argument("--region", type=int, nargs=4, action="append", default=[], metavar=("X", "Y", "W", "H"))
    p.add_argument("--source", type=Path, help="recipe or world path for find/focus arguments")
    p.add_argument("--world", type=Path, help="world.json for coverage of --watch targets (also inferred from a world --source)")
    p.add_argument("--brief", action="store_true", help="compact stdout; -o still saves full report.json")
    p.add_argument("--no-image", action="store_true", help="skip Pillow and PNG")
    p.add_argument("-o", "--output", type=Path, help="new directory for view.png and report.json")
    args = p.parse_args()
    if args.brief and not args.output:
        args.no_image = True
    if not args.output and not args.no_image:
        p.error("supply -o DIR or --no-image")
    try:
        if args.source and args.world and args.source.resolve() != args.world.resolve():
            raise ValueError("use the same world for --source and --world")
        if args.output and args.output.exists():
            raise ValueError(f"{args.output} already exists")
        with np.errstate(over="raise", invalid="raise", divide="raise"):
            report, rgb = observe(args.packs, read(args.camera), args.watch, args.pick,
                                  args.region, args.source or args.world, not args.no_image, world=args.world)
        data = json.dumps(report, ensure_ascii=False, allow_nan=False)
        if args.output:
            args.output.mkdir(parents=True)
            (args.output / "camera.json").write_text(json.dumps(report["camera"]) + "\n", encoding="utf-8")
            if rgb is not None:
                from PIL import Image
                Image.fromarray(rgb).save(args.output / "view.png")
            (args.output / "report.json").write_text(data + "\n", encoding="utf-8")
        if args.brief:
            print_brief(brief_observation(report), args.output)
        else:
            print(data)
    except (OSError, ValueError, KeyError, TypeError, ArithmeticError, ImportError, AttributeError) as exc:
        p.error(str(exc))


if __name__ == "__main__":
    main()
