"""One authoring round trip through the installed CLI, starting in an empty project."""
import argparse
import json
import math
from pathlib import Path
from shutil import copyfile
from statistics import median
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import perf_counter

from focus import ROOT, obj, read, rows, run, save

BLUE = [12, 60, 210]
LAMP = "lamps/east"
CAMERA = dict(eye=[7.4, 4.1, 9.0], target=[4, 1.55, 3], width=720, height=420, fov=32)


def audit(path, cost):
    """Count what the host would draw. Each mesh file counts only once on disk."""
    p = read(path)
    files = {k: path.parent / v for k, v in p["meshes"].items()}
    faces = {k: len(read(v)["indices"]) // 3 for k, v in files.items()}
    assert {r["mesh"] for r in p["instances"]} == set(files)
    assert sum(faces[r["mesh"]] for r in p["instances"]) == cost["triangles"]
    assert path.stat().st_size + sum(f.stat().st_size for f in files.values()) == cost["bytes"]
    assert len(files) == cost["prototypes"] == 4
    assert cost["reused"] == 31 and len(rows(p)) == 35
    return rows(p)


def compare_files(a, b):
    for name in ["pack.json", *read(a / "pack.json")["meshes"].values()]:
        assert (a / name).read_bytes() == (b / name).read_bytes(), name


def lamp_error(directory, position):
    # Find the actual eight vertices by the hand-edited colour, independent of ordering.
    points = [v[:3] for v in obj(directory)[0] if math.dist(v[3:], [x / 255 for x in BLUE]) < 1e-9]
    assert len(points) == 8
    xs, ys, zs = zip(*points)
    assert math.isclose(max(ys) - min(ys), 0.36)
    assert len([y for y in ys if y == max(ys)]) == 4
    tip = [(min(xs) + max(xs)) / 2, max(ys), (min(zs) + max(zs)) / 2]
    return math.dist(tip, position)


def on_skin(folder, nodes):
    # All 32 tile origins and both suspension points should be actual panel vertices.
    pack = read(folder / "pack.json")
    skin = nodes["roof"]
    xyz = read(folder / pack["meshes"][skin["mesh"]])["positions"]
    verts = [[a + b for a, b in zip(xyz[i:i+3], skin["position"])] for i in range(0, len(xyz), 3)]
    errors = []
    for row in nodes.values():
        if row["asset"] == "skin":
            continue
        pos = list(row["position"])
        if row["asset"] == "lamp":
            assert row["rotation"] == [0, 0, 0, 1]
            pos[1] += row["size"][1]
        errors.append(min(math.dist(v, pos) for v in verts))
    assert len(errors) == 34 and max(errors) < 1e-9
    return max(errors)


def exercise(d, repeat, observe):
    def call(*args):
        return json.loads(run(*args, cwd=d))

    def discover(term, kind):
        return next(h["next"] for h in call("search", term)["hits"] if h["kind"] == kind)

    def follow(path, **values):
        guide = call("guide", "--short", path)
        assert guide["unchecked"] and guide["provide"].keys() == values.keys()
        return call(*(values.get(arg, arg) for arg in guide["next"]))

    for word, feature in [("曲面", "surface"), ("外观调整", "style"), ("远景", "detail")]:
        assert discover(word, "technique") == [feature, "--example"]
    assert ["style", "--example"] in [h["next"] for h in call("search", "--full", "画风")["hits"]]
    assert not call("search", "画风")["hits"]  # No art directory in this fresh project.
    src = call(*discover("贴面", "technique"))
    src["scene"][0]["position"] = [4, 1, 3]
    save(d / "start.json", src)
    # An author can bring a single card to a fresh project, with no example library.
    (d / "styles").mkdir()
    amber = "styles/curved-glaze@1.json"
    copyfile(ROOT / amber, d / amber)
    assert discover("曲面釉", "style") == ["style", "curved-glaze@1"]
    follow(amber, FILE="start.json", NEW="amber")
    call("detail", "amber/result.json", "light", "--style", "amber/style.json", "--level", "far")
    roof = rows(read(d / "light/pack.json"))["roof"]
    assert roof["material"] == "amber" and roof["params"]["lift"] == 0.95
    call("method-save", "start.json", "panel@1", "--about", '{"tags":["双弯试件"]}')
    method = call(*discover("双弯试件", "method"))
    assert method["surfaces"] == ["skin"] and not method["missingCode"]
    assert "forge/surface@1" in call("method", "panel@1", "--deps")["code"]
    call("pack", "start.json", "raw")
    call("locate", "start.json", "--id", LAMP, "--save", "pick")
    call("try-edit", "pick", json.dumps({"color": BLUE}), "trial")
    assert call("accept", "trial", "raw/pack.json", "chosen")["unchanged"] == 34
    patch = {"assets": {"skin": {"params": {"span": 5, "lift": 0.72}}}}
    call("method-use", "panel@1", "larger", json.dumps(patch))
    call("rebuild", "chosen/record.json", "larger/result.json", "revived", "--follow-mount")
    original = rows(read(d / "chosen/pack.json"))
    revised = rows(read(d / "revived/pack.json"))
    assert original[LAMP]["position"] != revised[LAMP]["position"]
    assert revised[LAMP]["params"]["color"] == BLUE
    assert all(original[k]["seed"] == revised[k]["seed"] for k in original)
    copyfile(d / "revived/result.json", d / "shared.json")
    zones = [dict(id=z, recipe="shared.json", width=8, depth=6, position=[8*i, 0, 0])
             for i, z in enumerate(("west", "east"))]
    save(d / "world.json", dict(format=1, seed=19, zones=zones))
    card = {"format": "forge-style@1", "id": "glaze@1", "purpose": "分区试釉",
            "materials": {"glaze": {"roughness": 0.2, "baseColor": [1, 0.63, 0.3]}},
            "layers": [dict(zone="west", id="roof", params=dict(lift=1.1, color=[154,71,24]), material="glaze"),
                       dict(zone="west", asset="tile", params=dict(color=[201,117,52]), material="glaze"),
                       dict(zone="west", asset="lamp", params=dict(color=[226,170,44]))]}
    policy = dict(format="forge-detail@1", id="pins@1", purpose="对齐试件全部挂点",
                  assets=dict(skin=dict(params=dict(stepsU=16, stepsV=8))))
    (d / "policies").mkdir()
    for folder, data in [("styles", card), ("policies", policy)]:
        save(d / folder / (data["id"] + ".json"), data)
    assert call(*discover("分区试釉", "style"))["card"] == card
    assert call(*discover("试件全部挂点", "detail"))["policy"] == policy
    locked = {p: p.read_bytes() for p in d.glob("*.json")}
    call("style", "world.json", "glaze@1", "styled")
    assert follow("styled", ZONE_DIR="styled/west") == call("guide", "--short", "styled/west/result.json")
    for zone in ("west", "east"):
        call("world-pack", "world.json", "before", zone)
        call("world-build", "world.json", "before", zone)
        call("world-pack", "styled/world.json", "after", zone, "styled/" + zone + "/style.json")
        call("world-build", "styled/world.json", "after", zone)
        a, b = [read(d / stage / ("pack-" + zone + ".json")) for stage in ("before", "after")]
        for p in (a, b):
            p["zone"].pop("recipe")  # Only the location of the detached copy has changed.
        if zone == "east":
            assert a == b
            for f in ["east/scene.obj", *a["meshes"].values()]:
                assert (d / "before" / f).read_bytes() == (d / "after" / f).read_bytes()
        else:
            old, new = rows(a), rows(b)
            assert old.keys() == new.keys() and all(old[k]["seed"] == new[k]["seed"] for k in old)
            assert old["roof"]["mesh"] != new["roof"]["mesh"]
            assert old["roof"]["sockets"] != new["roof"]["sockets"]
            assert old["roof"]["material"] == "default" and new["roof"]["material"] == "glaze"
            assert b["materials"]["glaze"]["roughness"] == 0.2
            assert old[LAMP]["mesh"] == new[LAMP]["mesh"] and new[LAMP]["params"]["color"] == BLUE
            assert new["lamps/west"]["params"]["color"] == [226,170,44]
            assert old[LAMP]["position"] != new[LAMP]["position"]
    explain = lambda key: call("style", "--explain", "styled/west/report.json", key)["instance"]
    assert explain(LAMP)["paramsFrom"]["color"] == "edits"
    assert explain("roof")["paramsFrom"]["lift"] == "layers[0]"
    src = "styled/west/result.json"
    style = "styled/west/style.json"
    locked.update({p: p.read_bytes() for p in (d / "styled").rglob("*.json")})
    pin = call("surface", src, "roof", "0.875", "1")["frames"][0]["world"]["position"]
    error = lamp_error(d / "after/west", pin)
    assert error < 1e-9
    call("pack", src, "reference", style)
    follow("styled/west", NEW="handoff")
    compare_files(d / "reference", d / "handoff")
    assert follow("policies/pins@1.json", FILE="start.json", NEW="policy-view")["level"] == "far"
    costs = {}
    for level in ("near", "far", "restored"):
        args = ["detail", src, level, "--style", style, "--policy", "pins@1"]
        cost = call(*args, "--level", "far" if level == "far" else "near")
        nodes = audit(d / level / "pack.json", cost)
        assert nodes[LAMP]["params"]["color"] == BLUE
        assert all(nodes[k] == new[k] for k in new if k != "roof")
        for k in ("id", "position", "seed", "size", "rotation", "scale", "anchor", "sockets", "material"):
            assert nodes["roof"][k] == new["roof"][k]
        costs[level] = {k: cost[k] for k in ("triangles", "prototypes", "reused", "bytes")}
        costs[level]["maxAnchorErrorM"] = on_skin(d / level, nodes)
    assert all(costs["far"][k] < costs["near"][k] for k in ("triangles", "bytes"))
    compare_files(d / "near", d / "reference")
    compare_files(d / "near", d / "restored")
    call("detail", src, "default-far", "--style", style, "--level", "far")
    compare_files(d / "far", d / "default-far")
    run("detail", src, "refused", "--style", style, "--policy",
        '{"id":"limited@1","budget":{"triangles":1}}', cwd=d, error="budget exceeded")
    assert not (d / "refused").exists() and all(p.read_bytes() == content for p, content in locked.items())
    timings = {"near": [], "far": []}
    for i in range(repeat):
        for level in (("near", "far") if i % 2 == 0 else ("far", "near")):
            start = perf_counter()
            call("detail", src, level + str(i), "--style", style, "--policy", "pins@1", "--level", level)
            timings[level].append(round(1000*(perf_counter()-start), 3))
    for name, values in timings.items():
        costs[name]["medianMs"] = median(values)
    if observe:
        save(d / "camera.json", CAMERA)
        for folder in ("chosen", "revived", "near", "far", "restored"):
            subprocess.run([sys.executable, ROOT / "scripts/observe.py", folder + "/pack.json", "--camera",
                            "camera.json", "-o", folder + "-view", "--brief"], cwd=d, check=True, stdout=subprocess.PIPE)
        assert (d / "near-view/view.png").read_bytes() == (d / "restored-view/view.png").read_bytes()
    result = dict(instances=35, objTipErrorM=error, unchangedEast=35, cost=costs, timesMs=timings)
    save(d / "result.json", result)
    print(json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--keep", type=Path)
    p.add_argument("--repeat", type=int, default=1)
    p.add_argument("--observe", action="store_true")
    args = p.parse_args()
    if args.repeat < 1:
        p.error("repeat must be positive")
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    if args.keep:
        args.keep.mkdir()
        exercise(args.keep.resolve(), args.repeat, args.observe)
    else:
        with TemporaryDirectory() as tmp:
            exercise(Path(tmp), args.repeat, args.observe)
