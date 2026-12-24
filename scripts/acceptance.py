"""End-to-end CLI checks with a standard-library-only layout and OBJ reader."""
from copy import deepcopy
import json
import math
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXE = ROOT / "_build/native/debug/build/cmd/forge/forge.exe"


def run(*args, error=None):
    result = subprocess.run([EXE, *args], text=True, capture_output=True, timeout=20)
    if error is None:
        assert result.returncode == 0, (result.stdout, result.stderr)
    else:
        assert result.returncode == 1 and error in result.stdout, (error, result)
    return result.stdout


def read(name):
    return json.loads((ROOT / "examples" / (name + ".json")).read_text())


def export(data, op="layout", error=None):
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp) / "input.json"
        path.write_text(json.dumps(data))
        report = run(op, path, temp, error=error)
        if error:
            return
        layout = (path.parent / "layout.json").read_bytes()
        mesh = (path.parent / "scene.obj").read_bytes() if op == "build" else None
        return json.loads(report), layout, mesh


def nodes(data):
    items = json.loads(export(data)[1])["instances"]
    return {n["id"]: n for n in items}


def compare(a, b):
    assert a.keys() == b.keys()
    for name in a:
        for field in ("position", "rotation", "scale", "parent", "asset", "seed"):
            assert a[name][field] == b[name][field], (name, field)


def geometry(raw, v_count, f_count, extent):
    vertices = []
    faces = []
    for line in raw.decode().splitlines():
        tag, *parts = line.split()
        if tag == "v":
            v = list(map(float, parts))
            assert len(v) == 6 and all(map(math.isfinite, v))
            assert all(0 <= c <= 1 for c in v[3:])
            vertices.append(v[:3])
        if tag == "f":
            face = list(map(int, parts))
            assert len(face) == len(set(face)) == 3 and min(face) >= 1 and max(face) <= v_count
            faces.append(face)
    assert (len(vertices), len(faces)) == (v_count, f_count)
    for axis, length in zip(zip(*vertices), extent):
        assert math.isclose(max(axis) - min(axis), length, abs_tol=1e-8)


def transform(node, point):
    x, y, z, w = node["rotation"]
    a, b, c = [s * p for s, p in zip(node["scale"], point)]
    rotated = [(1-2*y*y-2*z*z)*a + 2*(x*y-z*w)*b + 2*(x*z+y*w)*c,
               2*(x*y+z*w)*a + (1-2*x*x-2*z*z)*b + 2*(y*z-x*w)*c,
               2*(x*z-y*w)*a + 2*(y*z+x*w)*b + (1-2*x*x-2*y*y)*c]
    return [r + t for r, t in zip(rotated, node["position"])]


def exchange():
    simple = read("paving")
    compare(nodes(simple), nodes(read("external")))
    export(read("external"), "build", "missing mesh for game/stone")
    geometry(export(simple, "build")[2], 96, 144, [0.72, 0.06, 0.48])
    weave = read("weave")
    geometry(export(weave, "build")[2], 96, 144, [0.72, 0.06, 0.48])
    weave["scene"][0].update(position=[1, 2, 3], yaw=90, scale=2)
    result = nodes(weave)
    child = result["path/r0c0/a"]
    assert len(result) == 18 and child["asset"] == "blue" and child["parent"] == "path/r0c0"
    world = transform(result[child["parent"]], transform(child, [0, 0, 0]))
    assert all(math.isclose(x, y) for x, y in zip(world, [1.12, 2, 2.76]))
    weave["assets"][1]["anchor"] = [0, 0, -0.06]
    assert nodes(weave)["path/r0c0/a"]["position"] == [0, 0, 0]
    assert "exceeds group size" in export(weave)[0]["warnings"][0]
    veg = nodes(read("vegetation"))
    compare(veg, nodes(read("vegetation-external")))
    assert len(veg) == 158
    print("OK  OBJ, parent transforms, external paving and vegetation")


def courtyard():
    yard = read("courtyard")
    assert yard == json.loads(run("yard", "6.24"))
    report, layout, mesh = export(yard, "build")
    assert not report["warnings"] and report["instances"] == 1866
    assert (layout, mesh) == export(yard, "build")[1:]
    geometry(mesh, 19539, 28058, [6.24, 2.332961197670818, 5.04])
    data = json.loads(layout)
    assert data["format"] == 1 and data["unit"] == "m" and data["rotation"] == "XYZW"
    assets = {a["id"] for a in data["assets"]}
    orig = nodes(yard)
    assert len(orig) == 1866
    for n in orig.values():
        assert n["asset"] in assets and (n["parent"] is None or n["parent"] in orig)
        assert math.isclose(sum(q*q for q in n["rotation"]), 1)
    assert math.isclose(orig["north/r1c0"]["position"][0], 0.24)
    assert orig["shed/r1c0"]["position"][1] < orig["shed/r0c0"]["position"][1]
    assert all(orig[k] == v for k, v in nodes(read("vegetation")).items())
    wide = nodes(json.loads(run("yard", "7.2")))
    assert wide["base"]["params"]["width"] == 7.2
    assert "north/r0c29" in wide and "north/r0c29" not in orig
    for change, affected in [("seed", {"lawn"}), ("shared", {"north","west","east","left","right","front"}),
                             ("local", {"rear"}), ("tree", {"gateTree"})]:
        copy = deepcopy(yard)
        scene = {item["id"]:item for item in copy["scene"]}
        if change == "seed":
            scene["lawn"]["seed"] += 1
        elif change == "shared":
            copy["assets"][0]["params"]["color"] = [5, 6, 7]
        elif change == "local":
            del scene["rear"]["override"]
        else:
            del copy["edits"]
        modified = nodes(copy)
        changed = {k.split("/")[0] for k in orig.keys() | modified.keys() if orig.get(k) != modified.get(k)}
        assert changed == affected, (change, changed)
    print("OK  courtyard determinism, dimensions, foundation, seeds and override scope")


def errors():
    for change, msg in [
        (dict(width=-1), "scene[0].width"), (dict(width=10000, depth=10000), "budget"),
        (dict(asset="missing"), "scene[0].asset"), (dict(params={"alternate":True}), "square"),
        (dict(rule="forge/pave@2"), "scene[0].rule"), (dict(params={"gap":-1}), "params.gap"),
        (dict(override={"width":2}), "override.width"), (dict(params={"gpa":1}), "params.gpa")
    ]:
        bad = read("paving")
        bad["scene"][0].update(change)
        export(bad, error=msg)
    bad = read("weave")
    bad["assets"][1]["children"][0]["asset"] = "pair"
    export(bad, error="children[0].asset: cycle")
    bad = read("paving")
    bad["assets"].append(bad["assets"][0])
    export(bad, error="duplicate")
    bad = read("courtyard")
    bad["edits"][0]["id"] = "gone"
    export(bad, error="stale target")
    bad["edits"][0]["id"] = "gateTree"
    bad["edits"][0]["asset"] = "pine"
    export(bad, error="target changed")
    bad = read("courtyard")
    next(n for n in bad["scene"] if n["id"]=="shed")["params"] = {"overlap":0.32}
    export(bad, error="params.overlap")
    bad = read("vegetation")
    bad["scene"][0].update(rule="forge/wall@1.0.0", params={})
    export(bad, error="stackable")
    bad = read("vegetation")
    bad["scene"][0]["params"]["count"] = 1001
    export(bad, error="params.count")
    bad["scene"][0]["params"]["count"] = 1000
    assert "of 1000" in export(bad)[0]["warnings"][0]
    small = read("paving")
    small["scene"][0]["depth"] = 0.47
    assert len(nodes(small)) == 9
    small["scene"][0]["depth"] = 0
    assert not nodes(small)
    export(small, "build", "empty mesh")
    small["scene"][0]["override"] = {"typo": 7}
    export(small, error="scene[0].override.typo")
    unused = read("weave")
    unused["scene"] = []
    unused["assets"][1]["children"][0]["override"] = {"variation": -1}
    export(unused, error="children[0].override.variation")
    print("OK  invalid recipes, reference paths, saturation, partial and empty rows")


if __name__ == "__main__":
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    assert "forge/pave" in run("list", "编织")
    assert json.loads(run("show", "forge/brick@1.0.0"))["params"]["width"]["default"] == 0.24
    exchange()
    courtyard()
    errors()
