"""Check actual ground triangles, cover, cross-zone clearance and script handoff."""
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import math
import subprocess

from focus import ROOT, obj, read, run, save
from field_test import large_source


def get(*args):
    return json.loads(run(*args))


def plan(d, name, data):
    src = d / (name + ".json")
    save(src, data)
    result = get("world-plan", src, d / name)
    assert read(d / name / "plan.json") == data
    return result


def live(d):
    return {s["id"]: s for s in read(d / "slots.json")["slots"] if s["batch"] != "terrain"}


def check_mesh(d, data):
    # Recover world-space triangles independently from each exported OBJ.
    source = d / "base.json"
    baseline = plan(d, "base", data)
    assert baseline["zones"] == 4 and baseline["skipped"] > 0
    w = d / "base/world.json"
    expanded = get("land", source, "--expand")
    xz = expanded["land"]["roads"][0]["points"]
    assert [15, 7] not in xz and [17, 7] not in xz and len(xz) > 16
    assert all(math.dist(a, b) == 2 for a, b in zip(xz, xz[1:]))
    road_cells = {(int(x/2), int(z/2)) for x, z in xz}
    heights = expanded["land"]["terrain"]

    def ground(x, z):
        u, v = x/2, z/2
        i, j = min(15, int(u)), min(7, int(v))
        a, b = u-i, v-j
        return ((1-max(a,b))*heights[j][i] + min(a,b)*heights[j+1][i+1]
                + max(a-b,0)*heights[j][i+1] + max(b-a,0)*heights[j+1][i])

    area = paved = 0
    manifest = read(w)
    assert any(zone["width"] != 16 for zone in manifest["zones"])
    for zone in manifest["zones"]:
        key = zone["id"]
        get("world-build", w, d / "mesh", key)
        get("world-pack", w, d / "pack", key)
        verts, faces = obj(d / "mesh" / key)
        x0, y0, z0 = zone["position"]
        for v in verts:
            v[0] += x0
            v[1] += y0
            v[2] += z0
        local = 0
        for face in faces:
            xyz = [verts[i-1] for i in face]
            rgb = tuple(round(c*255) for c in xyz[0][3:])
            if rgb not in [(93,140,81), (183,156,114)]:
                continue
            a, b, c = xyz
            footprint = ((b[2]-a[2])*(c[0]-a[0]) - (b[0]-a[0])*(c[2]-a[2]))/2
            assert footprint > 0
            local += footprint
            for x, y, z, *_ in xyz:
                assert abs(ground(x, z)-y) < 1e-7, (key, x, y, z, ground(x,z))
                assert x0-1e-8 <= x <= x0+zone["width"]+1e-8
                assert z0-1e-8 <= z <= z0+zone["depth"]+1e-8
            cell = (int(sum(p[0] for p in xyz)/6), int(sum(p[2] for p in xyz)/6))
            assert (cell in road_cells) == (rgb == (183,156,114))
            if cell in road_cells:
                paved += footprint
        assert math.isclose(local, zone["width"]*zone["depth"])
        area += local
    assert math.isclose(area, 32*16) and math.isclose(paved, len(road_cells)*4)
    for row in live(d / "base").values():
        x, y, z = row["world"]["position"]
        assert abs(ground(x,z)-y) < 1e-8
    plan(d, "explicit", expanded)
    for rel in ["land.json","world.json","slots.json"] + [z["recipe"] for z in manifest["zones"]]:
        assert read(d / "base" / rel) == read(d / "explicit" / rel)
    # An author can also take over a placement rule without doubling the terrain height.
    manual = get("slots", source, "west")
    plan(d, "slots", manual)
    assert {k:v["world"] for k,v in live(d / "base").items()} == {
        k:v["world"] for k,v in live(d / "slots").items()}
    print("OK  4 OBJ and packs, shifted seams, 512 m2, road", round(paved),
          "m2, all anchors on ground, expanded and scripted inputs replay")


def clearance(d):
    # Opposite sides of the x=10 loading boundary. The two reserves fit
    # individually but together violate the one-metre user clearance.
    data = dict(format=1, seed=28, zones=dict(width=20, depth=10, rows=1, columns=2),
                land=dict(step=1, gap=1, protect=["east"]),
                assets=[dict(id="tree", source="forge/tree@1.0.0")],
                scene=[dict(id="west", asset="tree", reserve=.8, slots=[
                    dict(key="near",position=[9.1,0,5]), dict(key="far",position=[3,0,5])]),
                    dict(id="east", asset="tree", reserve=.8, slots=[
                        dict(key="gate", position=[10.9,0,5])])])
    plan(d, "pair", data)
    info = get("land", d / "pair.json", "--candidates")
    assert info["skipped"] == [{"id":"west/near","blockedBy":"east/gate"}]
    assert read(d / "pair/land.json")["skipped"] == info["skipped"]
    assert set(live(d / "pair")) == {"east/gate","west/far"}
    assert live(d / "pair")["east/gate"]["zone"] == "r0c1"
    # Host policy selects the opposite winner solely from public candidates.
    alt = deepcopy(data)
    alt["land"] = dict(avoid="off", omit=[r["id"] for r in info["candidates"]
                                         if r["bounds"][0] > 10])
    plan(d,"custom",alt)
    assert set(live(d / "custom")) == {"west/near","west/far"}
    assert live(d / "custom")["west/far"] == live(d / "pair")["west/far"]
    alt["land"]["omit"] = []
    plan(d,"all",alt)
    assert len(live(d / "all")) == 3
    for change, reason in [
        (dict(avoid="error"), "west/near conflicts with east/gate"),
        (dict(omit=["west/missing"]), "missing leader"),
        (dict(protect=["east","west"]), "conflicts with"),
        (dict(terrain=[[1,2],[3]],step=None), "ragged"),
        (dict(terrain="noise"), "land.terrain"), (dict(step=.01), "increase step"),
        (dict(avoid="maybe"), "land.avoid"),
        (dict(roads=[dict(id="path",points=[[1,5],[18,5]],mode="line")]), "blocked cell"),
        (dict(roads=[dict(id="path",points=[[1,5],[18,5]])],
              blocks=[[5,0,7,10]]), "no route"),
    ]:
        bad = deepcopy(data)
        bad["land"].update(change)
        if bad["land"]["step"] is None:
            del bad["land"]["step"]
        save(d / "fail.json", bad)
        run("world-plan", d / "fail.json", d / "refused", error=reason)
        assert not (d / "refused").exists()
    # The protected tree is a route obstacle, not a forbidden placement.
    routed = deepcopy(data)
    routed["land"]["roads"] = [dict(id="trail",points=[[1,5],[18,5]],width=2)]
    plan(d, "detour", routed)
    line = get("land", d / "detour.json", "--expand")["land"]["roads"][0]["points"]
    assert any(abs(z-5)>2 for _,z in line) and "east/gate" in live(d / "detour")
    print("OK  opposite zones, protected detour, custom winner, strict conflicts and bad inputs")


def refine(d, data):
    w, pick = d / "base/world.json", d / "pick"
    selected = get("locate", w, "--batch", "avenue", "--near", "16", "14", "0.1", "--save", pick)
    assert selected["total"] == 1
    pack = get("world-pack", w, d / "original", selected["zone"])
    get("try-edit", pick, '{"crownColor":[21,62,137]}', d / "trial")
    result = get("accept", d / "trial", pack["pack"], d / "kept")
    assert result["ok"] and result["complete"]
    revised = deepcopy(data)
    revised["zones"]["columns"] = 1
    save(d / "revised.json", revised)
    next_version = get("rebuild", result["record"], d / "revised.json", d / "reloaded")
    assert next_version["ok"] and next_version["complete"]
    item = get("locate", next_version["copy"], "--id", "avenue/gate")["hits"][0]
    assert item["params"]["crownColor"] == [21,62,137]
    assert read(d / "base/land.json") == read(d / "reloaded/land.json")
    old, new = live(d / "base"), live(d / "reloaded")
    assert old.keys() == new.keys()
    for k in old:
        assert {n:v for n,v in old[k].items() if n!="zone"} == {n:v for n,v in new[k].items() if n!="zone"}
    print("OK  accepted tree edit, terrain and all placement decisions stable after 4 -> 2 zones")



def land_place(d, sample):
    def cli(*args):
        return json.loads(run(*args, cwd=d))

    cli("keep", "kept/pick.json", "small@1")
    blank = dict(sample, land={}, assets=[], scene=[])
    save(d / "blank.json", blank)
    cli("world-plan", "blank.json", "blank")
    for name, source, old, absolute in [
        ("bare", "blank.json", "blank", False), ("hill", "base.json", "base", False),
        ("adopted", "kept/plan.json", "kept", False), ("air", "base.json", "base", True)
    ]:
        inp = (d/source).read_bytes()
        pose = dict(id="added", position=[2, 6 if absolute else 0, 13])
        if absolute:
            pose["absolute"] = True
        placed = cli("place", "small@1", source, name, json.dumps(pose))
        assert placed["id"] == "added/one" and placed["impact"]["changed"] == 1
        assert (d/source).read_bytes() == inp
        cli("world-plan", placed["copy"], name + "-plan")
        slots = live(d/(name+"-plan"))
        x,y,z = slots.pop("added/one")["world"]["position"]
        assert (x,z) == (2,13) and slots == live(d/old)
        assert y == (6 if absolute else cli("land",source,"--point","2","13")["height"])
        zone = placed["zone"]
        before = cli("world-pack", old+"/world.json", name+"-old", zone)["pack"]
        after = cli("world-pack", name+"-plan/world.json", name+"-new", zone)["pack"]
        assert read(d/after) == read(d/placed["pack"])
        a, b = read(d/before), read(d/after)
        assert [r for r in b["instances"] if r["id"]!="added/one"] == a["instances"]
        for mesh in a["meshes"].values():
            assert (d/before).parent.joinpath(mesh).read_bytes() == (d/after).parent.joinpath(mesh).read_bytes()
        assert next(r for r in b["instances"] if r["id"]=="added/one")["params"]["crownColor"] == [21,62,137]
        if name == "adopted":
            assert read(d/placed["copy"])["edits"][0] == read(d/source)["edits"][0]
    for src, point, reason in [("base.json",[1,0,7],"blocked by road/link"),
                               ("blank.json",[16,0,13],"automatic boundary")]:
        run("place","small@1",src,"failed",json.dumps(dict(id="added",position=point)),cwd=d,error=reason)
        assert not (d/"failed").exists()
    print("OK  shelf to flat and hills, adopted edits, absolute Y, old meshes, road and changing seam")


def stress(d):
    data = large_source()
    flat = plan(d, "flat", data)
    data["land"] = dict(terrain="hills", step=4, blocks=[[500,240,524,272]], gap=.4,
                        roads=[dict(id="westEast", points=[[6,258],[1018,258]], width=6)])
    start = plan(d, "large", data)
    assert start["zones"] == flat["zones"] == 128 and start["skipped"] > 0
    report = read(d / "large/land.json")
    omitted = {row["id"] for row in report["skipped"]}
    assert report["kept"] + len(omitted) == flat["positions"]
    assert any(row["blockedBy"] == "road/westEast" for row in report["skipped"])
    before, after = live(d / "flat"), live(d / "large")
    assert after.keys() == before.keys() - omitted
    for k, row in after.items():
        assert row["asset"] == before[k]["asset"] and row["seed"] == before[k]["seed"]
        a, b = before[k]["world"], row["world"]
        assert a["position"][::2] == b["position"][::2]
        assert a["scale"] == b["scale"] and a["rotation"] == b["rotation"]
    src = d / "large.json"
    key = "test2/r67c4"
    run("trace", src, key, error="land PLAN --id " + key)
    raw = run("land", src, "--candidates")
    single = run("land", src, "--id", key)
    assert len(single.encode()) < 1100 and len(raw.encode()) > 7000000
    row, = json.loads(single)["candidates"]
    full = json.loads(raw)["candidates"]
    expected = next(r for r in full if r["id"] == key)
    assert all(row[k] == v for k,v in expected.items()) and row["seed"] == before[key]["seed"]
    assert row["blockedBy"] == "road/westEast" and row["blockingBounds"] == [528,272,532,276]
    assert row["ground"]["obstacle"] is None and row["ground"]["height"] == row["world"]["position"][1]
    assert get("land", src, "--point", "530", "274")["obstacle"] == row["blockedBy"]
    assert get("land", src, "--point", "510", "250")["obstacle"] == "block/0"
    opts = ["--batch", "test2", "--near", "530", "270", "100", "--skipped", "--limit", "2"]
    scope = [r for r in full if r["id"].startswith("test2/") and r["blockedBy"]
             and math.dist(r["world"]["position"][::2], [530,270]) <= 100]
    assert len(scope) > 4
    for start in [0, 2, len(scope)]:
        page = get("land", src, *opts, "--offset", str(start))
        assert page["total"] == len(scope) and page["remaining"] == max(0, len(scope)-start-2)
        assert [r["id"] for r in page["candidates"]] == [r["id"] for r in scope[start:start+2]]
        if page["remaining"]:
            assert page["nextOffset"] == start + 2
    assert get("land", src, "--id", "test2/absent")["total"] == 0
    run("land", src, "--point", "-1", "0", error="outside terrain")
    run("land", src, "--id", "test2", error="BATCH/KEY")
    run("land", src, "--limit", "101", error="limit")
    run("land", src, "--skipped", "--skipped", error="duplicate")
    run("land", src, "--near", "0", "1", "-1", error="radius")
    print("OK  bounded candidate query", len(raw.encode()), "->", len(single.encode()), "bytes")
    w = d / "large/world.json"
    assert get("locate", w, "--near", "479", "238", "4")["scannedZones"] == 1
    assert get("world-build", w, d / "one", "r3c7")["zones"] == 1
    print("OK  128 zones,", len(before), "candidates,", len(omitted), "skipped,",
          len(after), "kept XZ, scale, rotation, asset and seed")


if __name__ == "__main__":
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    with TemporaryDirectory() as folder:
        dest = Path(folder)
        sample = get(*get("guide")["land"]["start"].split())
        check_mesh(dest, sample)
        clearance(dest)
        refine(dest, sample)
        land_place(dest, sample)
        stress(dest)
