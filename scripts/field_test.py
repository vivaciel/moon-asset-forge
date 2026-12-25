"""Use the public CLI to choose, tune or replace a single placement rule."""
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import math
import random
import subprocess

from focus import ROOT, obj, read, rows, run, save


def get(*args):
    return json.loads(run(*args))


def render(d, data, name):
    source = d / (name + ".json")
    save(source, data)
    get("build", source, d / name)
    return rows(read(d / name / "layout.json"))


def check_defaults(d, data):
    simple = deepcopy(data)
    for layer in simple["scene"][:2]:
        layer.pop("params")
        layer.pop("override")
    table = render(d, simple, "defaults")
    assert table == render(d, simple, "repeat")
    assert len(table) > 3
    wild = [v for k, v in table.items() if k.startswith("highland/")]
    assert len({v["scale"][0] for v in wild}) > 1
    assert all(.85 <= v["scale"][0] <= 1.15 for v in wild)
    assert len({v["position"][0] for v in wild}) == len(wild)
    regular = deepcopy(simple)
    regular["scene"] = [dict(id="plots", asset="pine", rule="forge/mask@1", width=12, depth=4,
                             params={"grid": [[255, 0, 255]]})]
    fixed = render(d, regular, "regular")
    assert [v["position"] for v in fixed.values()] == [[2, 0, 2], [10, 0, 2]]
    print("OK  defaults only,", len(table) - 3, "wild trees, regular mask leaves middle empty")


def check_regions(d, data):
    original = render(d, data, "base")
    assert len(original) == 39 and {n["asset"] for n in original.values()} == {"pine"}
    assert {k: n["position"] for k, n in original.items() if k.startswith("avenue/")} == {
        "avenue/gate": [6, 0, 28], "avenue/library": [12, 0, 28], "avenue/square": [24, 0, 28]}
    vertices, _ = obj(d / "base")
    assert all(v[2] >= 24 or v[0] <= 8 or v[0] >= 16 for v in vertices)
    colours = {tuple(round(x * 255) for x in v[3:]) for v in vertices}
    for layer in data["scene"]:
        assert tuple(layer["override"]["crownColor"]) in colours
        group = [n for k, n in original.items() if k.startswith(layer["id"] + "/")]
        for n in group:
            assert all(n["params"][k] == v for k, v in layer["override"].items())
            if "rule" in layer:
                p = layer["params"]
                assert p["minScale"] <= n["scale"][0] <= p["maxScale"]
        if "rule" in layer:
            assert len({n["scale"][0] for n in group}) == len(group)
    changed = deepcopy(data)
    high = changed["scene"][0]
    high["override"]["crownColor"] = [211, 33, 44]
    high["params"]["minScale"] = 1.1
    new = render(d, changed, "tuned")
    assert original.keys() == new.keys()
    assert sum(n == new[k] for k, n in original.items()) == 20
    for k, n in original.items():
        if k.startswith("highland/"):
            assert all(new[k][f] == n[f] for f in ("id", "asset", "position", "rotation", "seed"))
            assert new[k]["params"]["crownColor"] == [211, 33, 44] and new[k]["scale"][0] >= 1.1
        else:
            assert n == new[k]
    sparse = deepcopy(changed)
    sparse["scene"][0]["params"]["density"] = .36
    subset = render(d, sparse, "sparse")
    assert 20 < len(subset) < len(new) and all(new[k] == n for k, n in subset.items())
    print("OK  OBJ colours and 8 m clearance, 19 retuned, 20 unchanged, thinning preserves survivors")
    return original, changed


def handoff(d, data, original):
    owned = get("slots", d / "base.json", "riverside")
    a, b, c = owned["scene"]
    assert [a, c] == data["scene"][::2] and "rule" not in b and "space" not in b
    assert len(b["slots"]) == 17 and render(d, owned, "owned") == original
    assert (d / "owned/scene.obj").read_bytes() == (d / "base/scene.obj").read_bytes()
    # External logic can operate on just one key, keeping every other branch intact.
    slot = b["slots"][0]
    slot["position"][1] = .45
    moved = render(d, owned, "one")
    assert {k for k in moved if moved[k] != original[k]} == {"riverside/" + slot["key"]}
    # Replace one rule entirely with a seeded, non-rectangular trail from a host script.
    b["slots"] = [
        dict(key=f"bend{i}", position=[26 + 2*i, .2*i, 10 + 3*math.sin(i)],
             yaw=random.Random(f"pine/{i}").uniform(-60, 60), scale=.8 + i/50)
        for i in range(10)]
    custom = render(d, owned, "curve")
    assert len(custom) == 32
    assert all(custom[k] == n for k, n in original.items() if not k.startswith("riverside/"))
    owned["zones"] = dict(width=48, depth=32, rows=2, columns=4)
    save(d / "curve-plan.json", owned)
    get("world-plan", d / "curve-plan.json", d / "custom")
    hit = get("locate", d / "custom/world.json", "--near", "32", str(10+3*math.sin(3)), "0.1")
    assert hit["total"] == 1 and hit["hits"][0]["id"] == "riverside/bend3"
    item = hit["hits"][0]
    assert item["scale"] == custom[item["id"]]["scale"][0]
    assert item["rotation"] == custom[item["id"]]["rotation"]
    assert read(d / "base.json") == data
    # Custom scripts cannot bypass the reservation at a world edge.
    b["slots"][0]["position"][0] = .01
    save(d / "edge-plan.json", owned)
    run("world-plan", d / "edge-plan.json", d / "edge", error="outside zone")
    assert not (d / "edge").exists()
    print("OK  identical OBJ after handoff, one move, 10 scripted placements, 22 untouched")


def replay(d, data, changed):
    src = d / "terrain.json"
    save(src, dict(data, zones=dict(width=48, depth=32, rows=2, columns=4)))
    get("world-plan", src, d / "terrain")
    w, pick = d / "terrain/world.json", d / "pick"
    hit = get("locate", w, "--batch", "avenue", "--near", "12", "28", "0.1", "--save", pick)
    assert hit["total"] == hit["scannedZones"] == 1 and hit["hits"][0]["id"] == "avenue/library"
    pack = get("world-pack", w, d / "model", hit["zone"])
    get("try-edit", pick, '{"crownColor":[236,80,64]}', d / "trial")
    accepted = get("accept", d / "trial", pack["pack"], d / "accepted")
    assert accepted["ok"] and accepted["changed"] == 1
    # Manualize one rule, tune another, halve the number of loading zones.
    modified = get("slots", src, "riverside")
    modified["zones"]["columns"] = 2
    modified["scene"][0] = changed["scene"][0]
    save(d / "next.json", modified)
    rebuilt = get("rebuild", accepted["record"], d / "next.json", d / "rebuilt")
    assert rebuilt["ok"] and rebuilt["complete"] and rebuilt["zone"] != hit["zone"]
    for key, expected in [("avenue/library", [236,80,64]), ("avenue/gate", [111,154,71]),
                          ("highland/r0c1", [211,33,44]), ("riverside/r0c1", [212,128,42])]:
        node = get("locate", rebuilt["copy"], "--id", key)["hits"][0]
        assert node["params"]["crownColor"] == expected
    print("OK  single city edit survived handoff, regional changes and 8 -> 4 zones")


def large_source():
    source = dict(format=1, seed=320, zones=dict(width=1024, depth=512, columns=16, rows=8),
                  assets=[dict(id="pine", source="forge/tree@1.0.0")], scene=[])
    for i in range(4):
        source["scene"].append(dict(
            id=f"test{i}", asset="pine", rule="forge/field@1", position=[256*i, 0, 0],
            width=256, depth=512, override=dict(height=2+i/2, crownColor=[45+i*40, 100, 45]),
            params=dict(rows=128, columns=64, density=.6+.1*i,
                        minScale=.7+i*.1, maxScale=1.2+i*.1, jitter=1.1)))
    return source


def large_field(d):
    # Exceed the single-scene limit, then load and draw one zone only.
    source = large_source()
    save(d / "large.json", source)
    plan = get("world-plan", d / "large.json", d / "large")
    assert plan["instances"] > 20000 and plan["zones"] == 128 and not plan["geometry"]
    slots = read(d / "large/slots.json")["slots"]
    target = slots[len(slots)//2]
    x, _, z = target["world"]["position"]
    w = d / "large/world.json"
    hit = get("locate", w, "--near", str(x), str(z), "0.1")
    assert hit["total"] == hit["scannedZones"] == 1 and hit["hits"][0]["id"] == target["id"]
    built = get("world-build", w, d / "one-zone", target["zone"])
    assert built["zones"] == 1 and built["instances"] == sum(s["zone"] == target["zone"] for s in slots)
    assert (d / "one-zone" / target["zone"] / "scene.obj").stat().st_size > 1000
    print("OK ", len(slots), "trees, 1/128 zones read,", built["instances"], "drawn")


def failures(d, data):
    for params, reason in [
        (dict(maxScale=.6), "at least"), (dict(jitter=3), "cell width"),
        (dict(columns=7), "multiples"), (dict(grid=[[255, 256]]), "integer"),
        (dict(rows=20000), "20000 cells"), (dict(jitter="random"), "jitter"),
    ]:
        bad = deepcopy(data)
        bad["scene"][0]["params"].update(params)
        save(d / "bad.json", bad)
        run("build", d / "bad.json", d / "rejected", error=reason)
        assert not (d / "rejected").exists()
    empty = deepcopy(data)
    empty["scene"][0]["params"]["density"] = 0
    save(d / "empty.json", empty)
    assert get("slots", d / "empty.json", "highland")["scene"][0]["slots"] == []
    for batch in ("missing", "avenue", "highland/r0c1"):
        run("slots", d / "base.json", batch, error="top-level rule")
    print("OK  bad masks, scale, spacing, budget and non-rule handoffs rejected")


if __name__ == "__main__":
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    with TemporaryDirectory() as directory:
        path = Path(directory)
        guide = get("guide")["placement"]
        assert guide["wild"].split() == get("search", "野外")["hits"][0]["next"]
        sample = get(*guide["wild"].split())
        check_defaults(path, sample)
        before, tuned = check_regions(path, sample)
        handoff(path, sample, before)
        replay(path, sample, tuned)
        failures(path, sample)
        large_field(path)
