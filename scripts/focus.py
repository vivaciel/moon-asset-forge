"""Exercise isolated editing through the native CLI, including actual exported geometry."""
import json
import math
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/native/debug/build/cmd/forge/forge.exe"
RED = [217, 13, 61]


def run(*args, cwd=ROOT, error=None):
    p = subprocess.run([CLI, *args], cwd=cwd, capture_output=True, text=True, timeout=30)
    if error:
        assert p.returncode == 1 and error in p.stdout, (args, error, p)
    else:
        assert p.returncode == 0, (args, p.stdout, p.stderr)
    return p.stdout


def read(path):
    return json.loads(path.read_bytes())


def save(path, data):
    path.write_text(json.dumps(data), encoding="utf-8")


def rows(doc):
    table = {r["id"]: r for r in doc["instances"]}
    assert len(table) == len(doc["instances"])
    return table


def isolated(folder, full_pack, target):
    # Compare actual prototype files and all local poses, including seeds and sockets.
    pack = read(folder / "pack.json")
    layout = rows(read(folder / "layout.json"))
    expected = {k: v for k, v in rows(read(full_pack)).items() if k == target or k.startswith(target + "/")}
    expected[target].update(parent=None, position=[0, 0, 0], rotation=[0, 0, 0, 1], scale=[1, 1, 1])
    assert rows(pack) == expected and layout.keys() == expected.keys()
    assert set(pack["meshes"]) == {r["mesh"] for r in expected.values() if "mesh" in r}
    for path in pack["meshes"].values():
        assert (folder / path).read_bytes() == (full_pack.parent / path).read_bytes()
    for key, node in layout.items():
        assert node["params"] == expected[key]["params"] and node["edit"]["id"] == key
        assert node["key"] == (key[len(target) + 1:] or ".")
        assert node["source"] and "anchor" in node["footprint"]
    return layout


def obj(folder):
    lines = (folder / "scene.obj").read_bytes().splitlines()
    return ([list(map(float, s.split()[1:])) for s in lines if s.startswith(b"v ")],
            [list(map(int, s.split()[1:])) for s in lines if s.startswith(b"f ")])


def case_geometry(folder, scene, key):
    # The selected case is the last placement. Undo translation and OBJ index offset.
    verts, faces = obj(folder)
    all_v, all_f = obj(scene)
    offset = len(all_v) - len(verts)
    move = rows(read(scene / "layout.json"))[key]["position"]
    assert verts and faces and offset > 0
    assert [[i - offset for i in f] for f in all_f[-len(faces):]] == faces
    for v, world in zip(verts, all_v[offset:]):
        assert math.dist([a + b for a, b in zip(v, move)], world[:3]) < 1e-9 and v[3:] == world[3:]
    return all_v[:offset], all_f[:-len(faces)]


def unchanged(before, after, changed):
    assert before.keys() == after.keys()
    assert {k for k in before if before[k] != after[k]} == changed
    for k in changed:
        for field in ("parent", "asset", "position", "rotation", "scale", "seed"):
            assert before[k][field] == after[k][field], (k, field)


def luggage(tmp):
    source, copy, work = tmp / "luggage.json", tmp / "copy.json", tmp / "case"
    old, new = tmp / "old", tmp / "new"
    original = (ROOT / "examples/luggage.json").read_bytes()
    source.write_bytes(original)
    key = "pair/r0c1"
    run("build", source, old)
    run("pack", source, old)
    run("focus", source, key, work)
    before = isolated(work / "base", old / "pack.json", key)
    untouched = case_geometry(work / "base", old, key)
    for e in read(source)["edits"]:
        assert before[e["id"]]["edit"] == e
    patch = read(work / "edit.json")
    assert patch == {r["key"]: {} for r in before.values()}
    # No recipe or project library in this process's working directory.
    source.unlink()
    boss = json.loads(run("focus-preview", work, "boss", cwd=tmp))["instance"]
    assert boss["params"]["sides"] == 12 and boss["edit"] == before[key + "/boss"]["edit"]
    assert (work / "preview/scene.obj").read_bytes() == (work / "base/scene.obj").read_bytes()
    patch["boss"] = {"sides": 24}
    patch["body"] = {"color": RED, "segments": 3}
    save(work / "edit.json", patch)
    body = json.loads(run("focus-preview", work, "body", cwd=tmp))["instance"]
    assert body["key"] == "body" and body["params"]["color"] == RED
    assert body["source"] == "forge/rounded-box@1" and body["edit"]["params"] == patch["body"]
    run("focus-preview", work, "absent", cwd=tmp, error="unknown preview key")
    assert json.loads(run("focus-preview", work, "boss", cwd=tmp))["instance"]["params"]["sides"] == 24
    source.write_bytes(original)
    run("focus-apply", work, copy)
    run("build", copy, new)
    run("pack", copy, new)
    frozen = tmp / "frozen.json"
    frozen.write_text(run("freeze", copy), encoding="utf-8")
    run("build", frozen, tmp / "replay-case", cwd=tmp)
    assert (new / "scene.obj").read_bytes() == (tmp / "replay-case/scene.obj").read_bytes()
    after = isolated(work / "preview", new / "pack.json", key)
    assert case_geometry(work / "preview", new, key) == untouched
    vertices, _ = obj(work / "preview")
    assert len(vertices) > len(obj(work / "base")[0])
    assert any([round(255 * c) for c in v[3:]] == RED for v in vertices)
    unchanged(rows(read(old / "layout.json")), rows(read(new / "layout.json")), {key + "/boss", key + "/body"})
    expected = read(source)
    expected["edits"][1]["params"].update(patch["boss"])
    expected["edits"].append(dict(id=key + "/body", asset=after[key + "/body"]["asset"], params=patch["body"]))
    assert read(copy) == expected and source.read_bytes() == original
    print("OK  isolated case, offline replay, merged overrides, OBJ faces, colours and untouched neighbour")

    saved = copy.read_bytes()
    run("focus-apply", work, copy, error="exist")
    assert copy.read_bytes() == saved
    rejected = tmp / "rejected.json"
    for path, args, reason in [("../r0c0/body", {"color": RED}, "outside"), ("body", {"width": 1.8}, "slot")]:
        save(work / "edit.json", {path: args})
        run("focus-apply", work, rejected, error=reason)
        assert not rejected.exists() and source.read_bytes() == original
    save(work / "edit.json", patch)
    moved = read(source)
    moved["scene"][0]["position"] = [1, 0, 0]
    save(source, moved)
    run("focus-apply", work, rejected, error="stale")
    assert not rejected.exists() and read(source) == moved
    save(source, dict(json.loads(original), seed=12))
    stale = source.read_bytes()
    run("focus-apply", work, rejected, error="stale")
    assert not rejected.exists() and source.read_bytes() == stale
    print("OK  refused overwrite, out-of-scope, oversize and stale edits without writing")


def district(tmp):
    source, copy, work = tmp / "world.json", tmp / "updated.json", tmp / "latte"
    block = tmp / "block.json"
    for path in (source, block):
        path.write_bytes((ROOT / "worlds/district" / path.name).read_bytes())
    originals = source.read_bytes(), block.read_bytes()
    zone, key = "west0", "tables/r0c1/first"
    old, new = tmp / "district", tmp / "replay"
    run("world", source, old)
    run("world-pack", source, old, zone)
    run("world-focus", source, zone, key, work)
    selected = isolated(work / "base", old / "pack-west0.json", key)
    context = read(work / "context.json")["focus"]
    assert math.dist(context["world"]["position"], [10.248, .752, 18.133]) < 1e-9
    assert {a["id"] for a in context["assets"]} == {n["asset"] for n in selected.values()}
    patch = {"cup": {"color": RED, "sides": 32}}
    save(work / "edit.json", patch)
    run("focus-preview", work)
    run("focus-apply", work, work / "outside.json", error="beside original")
    assert not (work / "outside.json").exists()
    run("focus-apply", work, copy)
    assert (source.read_bytes(), block.read_bytes()) == originals
    expected = read(source)
    west = next(z for z in expected["zones"] if z["id"] == zone)
    assert west["yaw"] == 180
    west["edits"] = [dict(id=key + "/cup", asset="cafe:cup@1", params=patch["cup"])]
    assert read(copy) == expected
    run("world", copy, new)
    run("world-pack", copy, new, zone)
    isolated(work / "preview", new / "pack-west0.json", key)
    for z in expected["zones"]:
        path = Path(z["id"]) / "layout.json"
        if z["id"] == zone:
            unchanged(rows(read(old / path)), rows(read(new / path)), {key + "/cup"})
        else:
            assert (old / path).read_bytes() == (new / path).read_bytes(), path
    expected["zones"][0]["recipe"] = "absent.json"
    save(copy, expected)
    run("world-focus", copy, zone, key, tmp / "again")
    assert (tmp / "again/base/scene.obj").read_bytes() == (work / "preview/scene.obj").read_bytes()
    save(tmp / "again/edit.json", {"cup": {"sides": 24}})
    run("focus-apply", tmp / "again", tmp / "final.json")
    hit = json.loads(run("world-find", tmp / "final.json", zone, "--id", key + "/cup"))["instance"]
    assert hit["edit"]["params"] == {"sides": 24, "color": RED}
    print("OK  nested cup in rotated block, 23 other zones stable, re-extracted without neighbour")


def shared_template(tmp):
    source, template, work = tmp / "map.json", tmp / "shared.json", tmp / "fork"
    copy, fork = tmp / "local.json", tmp / "local.zone.json"
    key = "pair/r0c1"
    template.write_bytes((ROOT / "examples/luggage.json").read_bytes())
    common = dict(recipe=template.name, width=3, depth=1)
    save(source, dict(format=1, seed=11, zones=[
        dict(common, id="a"), dict(common, id="b", position=[3, 0, 0])]))
    originals = source.read_bytes(), template.read_bytes()
    run("world", source, tmp / "shared-old")
    run("world-focus", source, "a", key, work)
    save(work / "edit.json", {"boss": {"sides": 24}, "body": {"color": RED}})
    save(fork, {"occupied": True})
    run("focus-apply", work, copy, error="exist")
    assert not copy.exists() and read(fork) == {"occupied": True}
    fork.unlink()
    run("focus-apply", work, copy)
    assert (source.read_bytes(), template.read_bytes()) == originals
    expected = read(template)
    expected["edits"][1]["params"]["sides"] = 24
    assert read(fork) == expected
    world = read(source)
    body = dict(id=key + "/body", asset="forge/rounded-box@1", params={"color": RED})
    world["zones"][0].update(recipe=fork.name, edits=[body])
    assert read(copy) == world
    run("world", copy, tmp / "shared-new")
    assert (tmp / "shared-old/b/layout.json").read_bytes() == (tmp / "shared-new/b/layout.json").read_bytes()
    broken = read(copy)
    broken["zones"][0]["edits"].append(expected["edits"][1])
    save(tmp / "duplicate.json", broken)
    run("world-focus", tmp / "duplicate.json", "a", key, tmp / "bad", error="duplicate")
    assert not (tmp / "bad").exists()
    print("OK  inherited edit forked for one zone, collision refused and shared source preserved")


def footprint_diagnostic(tmp):
    source, work, copy = tmp / "vase.json", tmp / "glaze", tmp / "glazed.json"
    old = {"color": [40, 160, 191], "twist": 21}
    save(source, dict(format=1, seed=73, assets=[
        dict(id="clay", source="forge/lathe@1.0.0", params=dict(radius=.29, height=.6)),
        dict(id="set", size=[1, 1, 1], children=[dict(id="vase", asset="clay")])],
        scene=[dict(id="shelf", asset="set")],
        edits=[dict(id="shelf/vase", asset="clay", params=old)]))
    original = source.read_bytes()
    run("focus", source, "shelf", work)
    for patch in ({"radius": .97}, {"sides": 18, "radius": .97}):
        save(work / "edit.json", {"vase": patch})
        for cmd in (("focus-preview", work), ("focus-apply", work, copy)):
            message = run(*cmd, error="radius 0.29 -> 0.97")
            assert "shelf/vase" in message and "twist" not in message and "sides" not in message, message
        assert not copy.exists() and source.read_bytes() == original
    save(work / "edit.json", {"vase": {"twist": 37}})
    preview = json.loads(run("focus-preview", work, "vase"))["instance"]
    assert preview["params"]["twist"] == 37 and preview["params"]["radius"] == .29
    run("focus-apply", work, copy)
    assert read(copy)["edits"][0]["params"] == dict(old, twist=37)
    assert source.read_bytes() == original
    print("OK  measured footprint diagnostic, retained colour after a legal twist edit")


if __name__ == "__main__":
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    with TemporaryDirectory() as folder:
        luggage(Path(folder))
        district(Path(folder))
        shared_template(Path(folder))
        footprint_diagnostic(Path(folder))
