"""End-to-end CLI checks with a standard-library-only layout and OBJ reader."""
from copy import deepcopy
import json
import math
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXE = ROOT / "_build/native/debug/build/cmd/forge/forge.exe"


def run(*args, error=None, cwd=ROOT):
    result = subprocess.run([EXE, *args], text=True, capture_output=True, timeout=20, cwd=cwd)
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



def project_flow():
    # Discovery starts with a word, no known file paths or source imports.
    groups = [json.loads(row) for row in run("list", "双砖").splitlines()]
    candidate = next(g for g in groups if "编织纹路面" in g["purpose"])
    info = json.loads(run("show", candidate["id"]))
    assert info["assets"][0]["size"] == [0.24, 0.06, 0.24]
    assert len(nodes(info["example"])) == 3
    example = json.loads(run("show", "paths:panel@1"))
    assert example["rules"]["floor"]["defaults"]["alternate"]
    assert len(nodes(example["example"])) == 19

    # Simulate another project, including a live cross-file change and a
    # frozen copy loaded with no catalog files present.
    with tempfile.TemporaryDirectory() as temp:
        cwd = Path(temp)
        bank = cwd / "project"
        bank.mkdir()
        source = bank / "masonry.json"
        src = read("weave")
        src["namespace"] = "demo"
        src["version"] = "2"
        source.write_text(json.dumps(src))
        found = json.loads(run("list", "pair", cwd=cwd))
        recipe = json.loads(run("show", found["id"], cwd=cwd))["example"]
        recipe["scene"].append({"id": "second", "asset": "unit", "position": [1, 0, 0]})
        live = cwd / "live.json"
        live.write_text(json.dumps(recipe))
        frozen = cwd / "snapshot.json"
        frozen.write_text(run("freeze", live, cwd=cwd))
        assert '"ref"' not in frozen.read_text()

        def build(file):
            run("build", file, "out", cwd=cwd)
            return tuple((cwd / "out" / name).read_bytes() for name in ("layout.json", "scene.obj"))

        original = build(live)
        assert original == build(frozen)
        src["assets"][0]["params"]["color"] = [250, 100, 50]
        source.write_text(json.dumps(src))
        changed = build(live)
        assert original[1] != changed[1]
        assert [i["params"]["color"] for i in json.loads(changed[0])["instances"] if i["parent"]] == [[250, 100, 50]]*4
        duplicate = bank / "dupe.json"
        duplicate.write_bytes(source.read_bytes())
        run("list", error="duplicate", cwd=cwd)
        duplicate.unlink()
        source.unlink()
        run("layout", live, error="missing exact project reference", cwd=cwd)
        assert original == build(frozen)
    print("OK  search, show, import, shared changes, conflicts and standalone freeze")


def nested_layout():
    data = read("promenade")
    after = nodes(data)
    assert len(after) == 114
    plain = deepcopy(data)
    del plain["edits"]
    before = nodes(plain)
    changed = {key for key in after if before[key] != after[key]}
    assert len(changed) == 19 and all(key.startswith("walk/r0c1") for key in changed)
    key = "walk/r0c1/floor/r0c1"
    assert after[key]["rotation"] != before[key]["rotation"]
    assert after[key+"/a"]["parent"] == key
    assert after[key+"/a"]["params"]["color"] == [195, 104, 55]
    plain["assets"][0]["params"]["rules"] = {"floor": {"alternate": False}}
    assert all(n["rotation"] == [0,0,0,1] for n in nodes(plain).values())
    plain["assets"][0]["params"]["rules"] = {"other": {}}
    export(plain, error="rules.other")
    huge = read("promenade")
    huge["scene"][0].update(width=36, depth=12)
    export(huge, error="budget")
    frozen = json.loads(run("freeze", ROOT / "examples/promenade.json"))
    assert nodes(frozen) == after
    panel = frozen["assets"][0]
    panel["children"][0]["asset"] = panel["id"]
    export(frozen, error="cycle")
    panel["children"][0]["asset"] = "paths:pair@1"
    panel["children"][0]["position"] = [0.05,0,0]
    export(frozen, error="exceeds group size")
    # Known world point with an offset group anchor, a layout and a nested pair.
    panel["children"][0]["position"] = [0,0,0]
    frozen["scene"][0].update(position=[1,2,3], yaw=90, scale=2)
    placed = nodes(frozen)
    current = placed["walk/r0c0/floor/r0c0/a"]
    world = [0,0,0]
    while current:
        world = transform(current, world)
        current = placed.get(current["parent"])
    assert all(math.isclose(a,b) for a,b in zip(world, [1.12,2,2.76]))
    print("OK  nested layout transforms, shared and one-panel tuning, cycle, extent and budget")


def refinement():
    trees = read("vegetation")
    original = nodes(trees)
    target = next(k for k in original if k.startswith("grove/"))
    trees["edits"] = [{"id":target, "asset":"pine", "params":{"height":3.1,"taper":0.1}}]
    modified = nodes(trees)
    compare(original,modified)
    assert [k for k in original if original[k] != modified[k]] == [target]
    assert export(trees, "build")[2] != export(read("vegetation"), "build")[2]
    trees["edits"][0]["params"] = {"radius":0.97}
    export(trees, error="edits[0].params.radius")
    path = ROOT / "examples/orrery.json"
    candidates = [json.loads(s) for s in run("find",path,"/planet").splitlines()]
    assert len(candidates) == 6
    edit = candidates[0]["edit"]
    edited = read("orrery-edited")
    assert edit["id"] == edited["edits"][0]["id"] and edit["asset"] == edited["edits"][0]["asset"]
    a = nodes(read("orrery"))
    b = nodes(edited)
    compare(a,b)
    assert len(a) == 204 and [k for k in a if a[k] != b[k]] == [edit["id"]]
    geometry(export(read("orrery"),"build")[2],15380,30048,[8,3.915,8])
    geometry(export(edited,"build")[2],15224,29736,[8,3.915,8])
    geometry(export(read("lamps"),"build")[2],4562,9080,[4.42,2.45,1.42])
    frozen = json.loads(run("freeze",path))
    plate = next(item for item in frozen["assets"] if item["id"] == "atlas:plate@1")
    plate["spaces"][0]["position"][1] += 0.03
    raised = nodes(frozen)
    changed = {k for k in a if a[k] != raised[k]}
    assert len(changed) == 60 and all(k.split("/")[2] in ("hours","ticks") for k in changed)
    plate["spaces"][0]["id"] = "gone"
    export(frozen,error=".space: missing chapter")
    print("OK  single-tree and single-planet edits, shared space, independent mesh checks")


def vertices(obj):
    return [tuple(map(float, line.split()[1:])) for line in obj.splitlines() if line.startswith(b"v ")]


def lamp_row():
    data = read("lamp-row")
    plain = deepcopy(data)
    del plain["edits"]
    a, b = nodes(plain), nodes(data)
    assert len(a) == len(b) == 15
    for k in a:
        if not k.startswith("row/r0c1"):
            assert a[k] == b[k]
    for name, y in [("shaft",.14),("socket",.42),("glass",.48)]:
        assert math.isclose(b["row/r0c1/"+name]["position"][1], y)
    va, vb = [vertices(export(d,"build")[2]) for d in (plain,data)]
    assert [v for v in va if abs(v[0]-2) > .6] == [v for v in vb if abs(v[0]-2) > .6]
    assert math.isclose(max(v[1] for v in vb if abs(v[0]-2) < .6),1.43)
    data["assets"][0]["params"] = {"stemHeight":.52}
    c = nodes(data)
    assert [c[f"row/r0c{i}/shaft"]["params"]["height"] for i in range(3)] == [.52,.32,.52]
    assert all(c[k]["params"] == b[k]["params"] for k in c if k.endswith(("/socket","/glass","/base")))
    data["edits"][0]["asset"] = "post"
    export(data,error="target changed")
    data["edits"][0]["id"] = "row/missing"
    export(data,error="stale target")
    print("OK  edited child drives sockets and OBJ, unrelated lamps unchanged")


def housing():
    # These samples have only eight-vertex brick leaves. Read each actual
    # OBJ box in traversal order and check its bottom and top independently.
    for height, gap, limit, expected in [
        (.06,0,False,[.60,.72,.60]), (.08,0,False,[.80,.96,.80]),
        (.08,0,True,[.56]*3), (.06,.01,False,[.69,.83,.69]),
    ]:
        data = read("houses")
        data["assets"][0]["params"].update(brickHeight=height,gap=gap,useLimit=limit)
        _, raw, obj = export(data,"build")
        verts = vertices(obj)
        index = 0
        supports = {}
        for item in json.loads(raw)["instances"]:
            key = item["id"]
            if item["asset"] != "forge/brick@1.0.0":
                continue
            ys = [v[1] for v in verts[index:index+8]]
            index += 8
            _, house, side, *rest = key.split("/")
            if side == "roof":
                y = expected[int(house[-1])]
                assert math.isclose(y,min(ys)) and math.isclose(y,item["position"][1])
                for name in ("front","back"):
                    assert math.isclose(supports[house,name],min(ys))
            else:
                row = int(rest[-1][1:].split("c")[0])
                bottom = row * (height + gap)
                assert math.isclose(min(ys),bottom,abs_tol=1e-9)
                assert math.isclose(max(ys),bottom+height)
                supports[house,side] = max(supports.get((house,side),0),max(ys))
        assert index == len(verts) and len(supports) == 6
    data = read("houses")
    edit = data["edits"][0]
    edit["params"] = {"rows":0}
    export(data,error="no supporting bricks")
    edit.update(id="street/r0c1/front",asset="studio/wall@1",params={"rows":11})
    export(data,error="non-coplanar")
    edit.update(id="street/r0c1/front/bricks/r0c0",asset="forge/brick@1.0.0",params={"height":.09})
    export(data,error="strict slot")
    data = read("houses")
    before = nodes(data)
    data["edits"][0]["params"] = {"width":4}
    after = nodes(data)
    assert after["street/r0c1"]["size"][0] == 4
    assert before["street/r0c1"]["position"] == after["street/r0c1"]["position"]
    assert all(after[k] == v for k,v in before.items() if not k.startswith("street/r0c1"))
    data["edits"][0]["params"] = {"width":6}
    export(data,error="exceeds reservation")
    del data["scene"][0]["reserve"]
    export(data,error="strict slot")
    print("OK  actual brick boxes, support planes, roof, gaps, limit and reservation")


def legacy_reservation():
    data = {"format":1,"seed":12,"assets":[{"id":"s","source":"forge/brick@1.0.0",
            "params":{"width":3,"height":0.2,"depth":1}}],
            "scene":[{"id":"bay","rule":"forge/pave@1.0.0","asset":"s","reserve":[5,1,1],"width":15,"depth":1}],
            "edits":[{"id":"bay/r0c1","asset":"s","params":{"width":4}}]}
    _,layout,obj = export(data,"build")
    rows = json.loads(layout)["instances"]
    assert [n["size"][0] for n in rows] == [3,4,3]
    assert [n["position"][0] for n in rows] == [2.5,7.5,12.5]
    xs = [v[0] for v in vertices(obj)[8:16]]
    assert (min(xs),max(xs)) == (5.5,9.5)
    data["edits"][0]["params"]["width"] = 6
    export(data,error="exceeds reservation")
    del data["scene"][0]["reserve"]
    for width in (4,6):
        data["edits"][0]["params"]["width"] = width
        export(data,error="changes footprint")
    print("OK  explicit reservation for legacy leaf, strict fallback")


def trail():
    candidates = [json.loads(line) for line in run("list","航标").splitlines()]
    beacon = next(item for item in candidates if item["purpose"] == "码头蓝色航标")
    detail = json.loads(run("show",beacon["id"]))
    assert detail["generator"]["implementation"].startswith("project/trail.mbt")
    assert len(nodes(detail["example"])) == 1
    rule = json.loads(run("show","studio/along@1"))
    sample = rule["example"]
    assert len(nodes(sample)) == 3
    sample["scene"][0]["params"] = {"includeEnd":False}
    assert len(nodes(sample)) == 2
    sample["scene"][0]["params"]["spacing"] = .1
    export(sample,error="spacing below")
    guide = nodes(json.loads(run("show","studio/guide@1"))["example"])
    assert guide["sample"]["sockets"]["last"]["position"] == [0,0,-3]
    data = read("quay")
    hit = json.loads(run("find",ROOT/"examples/quay.json","posts/mark1"))["edit"]
    assert data["edits"][0] == dict(hit,params={"color":[212,73,46],"height":.68})
    a = nodes(data)
    assert a[hit["id"]]["sockets"]["tip"]["position"] == [0,.68,0]
    data["assets"][0]["params"] = {"color":[130,80,20],"height":.36}
    b = nodes(data)
    assert all(a[k] == b[k] for k in a if k.startswith("trees/") or k == hit["id"])
    for point in data["spaces"][0]["points"]:
        point[0] += 1
    c = nodes(data)
    assert len(c) == 10 and all(math.isclose(v["position"][0]+1,c[k]["position"][0]) for k,v in b.items())
    sample = json.loads(run("show","studio/marker@1"))["example"]
    sample["assets"][0]["params"] = {"color":[50,40,32],"height":.1,"radius":.025}
    sample["scene"][0].update(rule="forge/scatter@1.0.0",width=1,depth=1)
    assert len(nodes(sample)) == 8
    frozen = run("freeze",ROOT/"examples/quay.json")
    assert '"ref"' not in frozen
    for op in ("layout","build"):
        _,layout,obj = export(read("quay"),op)
        with tempfile.TemporaryDirectory() as temp:
            f = Path(temp)/"snapshot.json"
            f.write_text(frozen)
            run(op,f,temp,cwd=temp)
            assert layout == f.with_name("layout.json").read_bytes()
            if obj:
                assert obj == f.with_name("scene.obj").read_bytes()
    print("OK  project component and path rule, shared path, last slot and offline freeze")


def world():
    source = ROOT/"worlds/avenue.json"
    with tempfile.TemporaryDirectory() as temp:
        base = Path(temp)
        manifest = base/"world.json"
        spec = json.loads(source.read_text())
        for name in ("park.json","block.json"):
            (base/name).write_bytes((source.parent/name).read_bytes())
        out = base/"map"

        def generate(op="world", key=None, error=None):
            manifest.write_text(json.dumps(spec))
            run(op,manifest,out,*([key] if key else []),error=error)

        generate()
        index = json.loads((out/"index.json").read_bytes())
        first = {z["id"]:(out/z["layout"]).read_bytes() for z in index["zones"]}
        assert len(first) == 16 and index["instances"] == sum(z["instances"] for z in index["zones"]) > 20000
        roads, totals = [], {}
        for z in index["zones"]:
            layout = json.loads(first[z["id"]])
            entries = layout["instances"]
            assert len({n["id"] for n in entries}) == len(entries) == z["instances"] <= 20000
            for n in entries:
                if n["parent"] is not None:
                    continue
                totals[n["asset"]] = totals.get(n["asset"],0)+1
                if n["asset"] == "road":
                    ends = [transform(z,transform(n,[0,0,d])) for d in (-.5,.5)]
                    assert all(math.isclose(pt[2],7) for pt in ends)
                    roads.append(tuple(sorted(round(pt[0],8) for pt in ends)))
            trees = [n for n in entries if n["id"].startswith("grove/")]
            for i,t in enumerate(trees):
                assert all(math.dist(t["position"],p["position"]) >= 1.2-1e-8 for p in trees[:i])
        assert sorted(roads) == [(i,i+1) for i in range(512)]
        assert all(totals[k] for k in ("brick","slate","oak","maple","pine"))
        hit = json.loads(run("world-find",manifest,"b02","lights/mark1/shaft"))
        assert hit["instance"]["worldPosition"] == [90,.14,9.2]
        spec["zones"].reverse()
        generate()
        assert all((out/k/"layout.json").read_bytes() == v for k,v in first.items())
        spec["zones"].reverse()
        generate("world-build","b00")
        assert (out/"b00/layout.json").read_bytes() == first["b00"]
        vs = vertices((out/"b00/scene.obj").read_bytes())
        assert vs and all(-1e-8 <= x <= 32+1e-8 and -1e-8 <= z <= 14+1e-8 for x,y,z,*_ in vs)
        generate("world-build","b03",error="missing mesh")
        spec["zones"][0]["edits"][0]["params"]["height"] = .55
        generate()
        assert [k for k,v in first.items() if (out/k/"layout.json").read_bytes()!=v] == ["b00"]
        def items(raw):
            return {n["id"]:n for n in json.loads(raw)["instances"]}
        before, after = items(first["b00"]),items((out/"b00/layout.json").read_bytes())
        assert before.keys()==after.keys() and all(before[k]==after[k] for k in before if not k.startswith("lights/mark1"))
        spec["zones"][1]["recipe"] = "not-loaded.json"
        generate(key="b02")
        assert (out/"b02/layout.json").read_bytes()==first["b02"]
        generate(key="absent",error="unknown zone")
        spec["zones"][1]["position"][0] -= 1
        generate(error="zone overlap")
        spec["zones"][1]["id"] = "b00"
        generate(error="duplicate zone")
        mix = json.loads((base/"block.json").read_text())
        mix["scene"][2]["reserve"][0] = 2.9
        export(mix,error="exceeds reservation")
        mix["scene"][2]["mix"][0]["weight"] = 0
        export(mix,error="weight")
    print("OK  world",index["instances"],"nodes, root counts",totals)


def embedded_yards():
    data = read("courts")
    assert "studio/yard@1" in run("list","小院")
    a = nodes(data)
    assert [a[f"lane/r0c{i}/base"]["params"]["width"] for i in range(2)] == [5.76,7.2]
    data["edits"][0]["params"]["width"] = 6.24
    b = nodes(data)
    assert all(b[k] == v for k,v in a.items() if k.startswith("lane/r0c1"))
    data["edits"][0]["params"]["width"] = 9
    export(data,error="exceeds reservation")
    print("OK  independent widths of two embedded legacy yards")


def packs():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        def package(file,*style):
            run("pack",ROOT/"examples"/file,root,*style)
            return json.loads((root/"pack.json").read_text())
        doc = package("lamp-row.json")
        assert len(doc["meshes"]) == 5 and doc["zone"] is None
        # Reconstruct all triangle corners, including nested transforms and colours.
        obj = export(read("lamp-row"),"build")[2]
        points = vertices(obj)
        expected = [points[int(i)-1] for line in obj.splitlines() if line.startswith(b"f ") for i in line.split()[1:]]
        actual = []
        parts = {n["id"]:n for n in doc["instances"]}
        for item in parts.values():
            if "mesh" not in item:
                continue
            mesh = json.loads((root/doc["meshes"][item["mesh"]]).read_text())
            for i in mesh["indices"]:
                k = slice(i*3,i*3+3)
                pos = mesh["positions"][k]
                assert math.isclose(math.hypot(*mesh["normals"][k]),1)
                node = item
                while node:
                    pos = transform(node,pos)
                    node = parts.get(node["parent"])
                actual.append(pos+mesh["colors"][k])
        assert len(expected) == len(actual)
        assert max(math.dist(a,b) for a,b in zip(actual,expected)) < 1e-8
        # Identical seed-independent geometry aliases. Random grass must not.
        doc = package("vegetation.json")
        assert len({n["mesh"] for n in doc["instances"] if n["asset"]=="pine"}) == 1
        assert len({n["mesh"] for n in doc["instances"] if n["asset"]=="grass"}) > 100
        world = ROOT/"worlds/avenue.json"
        style = ROOT/"worlds/style.json"
        for key in ("b00","b01","b03"):
            run("world-pack",world,root,key,style)
        b = json.loads((root/"pack-b00.json").read_text())
        assert b["zone"]["id"] == "b00"
        items = {n["id"]:n for n in b["instances"]}
        assert items["lights/mark1/glass"]["material"] == "porcelain"
        assert items["lights/mark2/glass"]["material"] == "brass"
        assert any(n.get("external")=="forest/pine" for n in items.values())
        assert any(n.get("external")=="parks/oak" for n in json.loads((root/"pack-b03.json").read_text())["instances"])
        assert set(b["meshes"]) & set(json.loads((root/"pack-b01.json").read_text())["meshes"])
        assert json.loads(run("world-pack",world,root,"b00",style))["created"] == 0
        custom = root/"style.json"
        custom.write_text(json.dumps({"paths":{"row/r0c0":{"external":"kit/light","version":"1","anchor":[0,1,0]}}}))
        themed = package("lamp-row.json",custom)
        assert themed["instances"][0]["resourceAnchor"] == [0,1,0]
        assert all("mesh" not in n for n in themed["instances"][:5])
        custom.write_text('{"materials":{"x":{"roughness":1.1}}}')
        run("pack",ROOT/"examples/paving.json",root,custom,error="roughness")
        custom.write_text('{"paths":{"sample":{"material":"missing"}}}')
        run("pack",ROOT/"examples/paving.json",root,custom,error="unknown material")
        (root/next(iter(b["meshes"].values()))).write_text("corrupted")
        run("world-pack",world,root,"b00",style,error="prototype content mismatch")
    print("OK  pack mesh sharing, normals, OBJ reconstruction, replacements and prototype integrity")


def style_family():
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        family = read("luggage")
        style = ROOT/"worlds/lacquer.json"
        assert "atelier:trunk@1" in run("list","旅行箱")
        assert "forge/rounded-box@1" in run("list","倒角")
        src = root/"project"
        src.mkdir()
        definition = json.loads((ROOT/"project/atelier.json").read_text())
        def make():
            (src/"atelier.json").write_text(json.dumps(definition))
            (root/"scene.json").write_text(json.dumps(family))
            run("pack","scene.json",".",style,cwd=root)
            data = json.loads((root/"pack.json").read_text())
            return {n["id"]:n for n in data["instances"]}, data
        a, doc = make()
        assert len(a) == 66 and len(doc["meshes"]) == 17
        assert a["pair/r0c0/boss"]["material"] == "gold"
        assert a["pair/r0c1/boss"]["material"] == "jade"
        assert a["pair/r0c1/body"]["material"] == "paint"
        body = json.loads((root/doc["meshes"][a["pair/r0c0/body"]["mesh"]]).read_bytes())
        for i in range(0,len(body["indices"]),3):
            tri = body["indices"][i:i+3]
            p,q,r = [body["positions"][j*3:j*3+3] for j in tri]
            u = [x-y for x,y in zip(q,p)]
            v = [x-y for x,y in zip(r,p)]
            n = [u[k-2]*v[k-1]-u[k-1]*v[k-2] for k in range(3)]
            for j in tri:
                normal = body["normals"][j*3:j*3+3]
                assert math.isclose(math.hypot(*normal),1) and sum(x*y for x,y in zip(n,normal))>0
        definition["assets"][0]["params"].update(bevel=.018,segments=1,smooth=False,color=[100,45,133])
        b,_ = make()
        compare(a,b)
        for i in range(2):
            key = f"pair/r0c{i}/body"
            assert a[key]["mesh"] != b[key]["mesh"]
        assert b["pair/r0c1/body"]["params"]["color"] == [171,57,40]
        assert b["pair/r0c0/body"]["params"]["color"] == [100,45,133]
        assert b["pair/r0c1/boss"] == a["pair/r0c1/boss"]
    print("OK  shared style upgrade, outward curved normals, retained local shape and material choices")


def tilted_cargo():
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        manifest = root / "map.json"
        manifest.write_text(json.dumps({"format": 1, "seed": 42, "zones": [
            {"id": "wharf", "recipe": "goods.json", "width": 16, "depth": 16}
        ]}))
        (root / "goods.json").write_text(json.dumps({
            "format": 1, "seed": 8,
            "assets": [{"id": "trunk", "ref": "atelier:trunk@1"}],
            "scene": [{"id": "cargo", "asset": "trunk", "position": [6.86, 0.073, 13.62],
                       "scale": 0.57, "yaw": 15}]
        }))
        run("world", manifest, root)
        layout = json.loads((root / "wharf/layout.json").read_bytes())
        run("world-pack", manifest, root, "wharf", ROOT / "worlds/lacquer.json")
        pack = json.loads((root / "pack-wharf.json").read_bytes())
        parts = {n["id"]: n for n in pack["instances"]}
        compare({n["id"]: n for n in layout["instances"]}, parts)
        assert pack["zone"]["id"] == "wharf"
        stud = parts["cargo/leftBuckle0Stud"]
        assert stud["material"] == "gold" and stud["parent"] == "cargo"
        mesh = json.loads((root / pack["meshes"][stud["mesh"]]).read_bytes())
        run("world-build", manifest, root, "wharf")
        points = vertices((root / "wharf/scene.obj").read_bytes())
        assert points and all(0 <= x <= 16 and 0 <= z <= 16 for x, _, z, *_ in points)
        xyz = {tuple(round(v, 8) for v in p[:3]) for p in points}
        assert mesh["positions"]
        for i in range(0, len(mesh["positions"]), 3):
            p = transform(parts["cargo"], transform(stud, mesh["positions"][i:i+3]))
            assert tuple(round(v, 8) for v in p) in xyz
    print("OK  rotated and scaled cargo with tilted studs in world layout, pack and OBJ")


if __name__ == "__main__":
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    assert "forge/pave" in run("list", "编织")
    assert json.loads(run("show", "forge/brick@1.0.0"))["params"]["width"]["default"] == 0.24
    exchange()
    courtyard()
    errors()

    project_flow()
    nested_layout()
    refinement()
    lamp_row()
    housing()
    legacy_reservation()
    trail()
    world()
    embedded_yards()
    packs()
    style_family()
    tilted_cargo()
