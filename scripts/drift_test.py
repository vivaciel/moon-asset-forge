"""Read-only world edit audit against independently rebuilt physical layouts."""
import argparse
import json
import math
from pathlib import Path
from tempfile import TemporaryDirectory

from focus import read, run, save

RED = [207, 44, 76]
SHAFT = "lights/mark3/shaft"
LATHE = "forge/lathe@1.0.0"


def note(key, asset=LATHE, **params):
    return dict(id=key, asset=asset, params=params or dict(color=RED))


def audit(before, after, *flags, ok=False):
    result = json.loads(run("world-audit", before, after, *flags))
    assert result["ok"] == ok and not result["geometry"], result
    assert result["ok"] == (result["complete"] and not result["conflicts"])
    return result


def route(folder, cut):
    """Legacy recipe. Restart local numbering, with phase manually preserved."""
    folder.mkdir()
    edges = [37 * i for i in range(25)]
    edges[11] = cut
    zones = []
    for i, (start, end) in enumerate(zip(edges, edges[1:])):
        width = end - start
        first = (2.5 - start) % 6
        template = f"slots-{width}-{first}.json"
        doc = dict(format=1, seed=7, assets=[dict(id="lamp", source="studio/lamp@1")],
                   spaces=[dict(id="road", points=[[0, 0, 3], [width, 0, 3]])],
                   scene=[dict(id="lights", asset="lamp", space="road", rule="studio/along@1",
                               params=dict(spacing=6, start=first, includeEnd=False))])
        save(folder / template, doc)
        zones.append(dict(id=f"z{i:02}", width=width, depth=6, position=[start, 0, 0], recipe=template))
    zones[11]["edits"] = [note(SHAFT)]
    file = folder / "world.json"
    save(file, dict(format=1, seed=97, zones=zones))
    return file


def rendered(file, output):
    run("world", file, output)
    anchors = []
    for zone in read(file)["zones"]:
        layout = read(output / zone["id"] / "layout.json")
        anchors.extend(zone["position"][0] + n["position"][0]
                       for n in layout["instances"] if n["parent"] is None)
    assert anchors == [2.5 + 6 * i for i in range(148)]
    run("world-build", file, output, "z11")
    obj = (output / "z11/scene.obj").read_text()
    red = [float(line.split()[1]) for line in obj.splitlines()
           if line.startswith("v ") and [round(float(c) * 255) for c in line.split()[4:]] == RED]
    return read(file)["zones"][11]["position"][0] + (min(red) + max(red)) / 2


def recut(d):
    a, b = route(d / "before", 407), route(d / "after", 414)
    sources = {p: p.read_bytes() for folder in (a.parent, b.parent) for p in folder.iterdir()}
    report = audit(a, b)
    save(d / "drift.json", report)
    assert report["affected"] == ["z10", "z11"] and report["complete"] and report["edits"] == 1
    hit, = report["issues"]
    assert hit["kind"] == "moved" and hit["distance"] == 6
    assert hit["before"]["id"] == hit["after"]["id"] == SHAFT
    assert hit["atPreviousPosition"] == [{"zone": "z11", "id": "lights/mark2/shaft", "edited": False}]
    moved = audit(a, b, "--follow", ok=True)
    assert moved["followed"] == 1 and moved["moves"][0]["distance"] == 6
    old, new = d / "old", d / "new"
    for file, target, row, x in ((a, old, "before", 428.5), (b, new, "after", 434.5)):
        assert hit[row]["worldPosition"][0] == x
        assert math.isclose(rendered(file, target), x, abs_tol=1e-7)
    for zone in read(a)["zones"]:
        name = zone["id"] + "/layout.json"
        assert ((old / name).read_bytes() == (new / name).read_bytes()) == (zone["id"] not in report["affected"])
    assert all(p.read_bytes() == v for p, v in sources.items())
    print("OK  148 anchors identical, 428.5 -> 434.5 in real OBJ, candidate mark2, 22 untouched zones")


def checks(d):
    zone = dict(id="a", recipe="items.json", width=8, depth=6)
    world = dict(format=1, seed=5, zones=[zone])
    source = dict(format=1, seed=1, assets=[dict(id="post", source="studio/marker@1")],
                  scene=[dict(id="one", asset="post", position=[2, 1, 2])],
                  edits=[note("one", "post")])
    a, b = d / "a.json", d / "b.json"
    save(a, world)
    save(d / "items.json", source)

    def check(doc, *flags, ok=False, **spec):
        save(d / "candidate.json", doc)
        save(b, dict(world, zones=[dict(zone, recipe="candidate.json", **spec)]))
        return audit(a, b, *flags, ok=ok)

    assert audit(a, a, ok=True)["affected"] == []
    blue = dict(source, edits=[note("one", "post", color=[8, 17, 252])])
    paint = check(blue, ok=True)
    assert paint["modified"] == 1 and paint["affected"] == ["a"]
    turn = dict(yaw=90, position=[3, 1, 10], scale=2)
    drift = check(blue, **turn)["issues"][0]
    assert drift["kind"] == "moved" and math.dist(drift["after"]["worldPosition"], [7, 3, 6]) < 1e-8
    assert check(blue, "--follow", ok=True, **turn)["followed"] == 1
    replacement = dict(source, assets=[dict(id="post", source="studio/lamp@1")])
    assert check(replacement, "--follow")["issues"][0]["kind"] == "identity"
    remodel = dict(source, assets=[dict(source["assets"][0], params=dict(height=1.1))])
    assert check(remodel, "--follow")["issues"][0]["kind"] == "identity"
    recolor = dict(source, assets=[dict(source["assets"][0], params=dict(band=[4, 5, 6]))])
    assert check(recolor, ok=True)["modified"] == 0
    assert check(dict(source, edits=[]))["issues"][0]["kind"] == "removed"
    assert check(dict(source, edits=[note("one", "post", band=RED)]))["issues"][0]["kind"] == "fieldsRemoved"
    lost = check(dict(source, scene=[]))
    assert not lost["complete"] and "stale target" in lost["issues"][0]["message"]
    assert lost["issues"][0]["beforeExamples"][0]["id"] == "one"
    absent = check(dict(source, scene=[], edits=[]))["issues"][0]
    assert absent["kind"] == "missing" and absent["candidateCount"] == 0
    another = dict(source["scene"][0], id="copy")
    ambiguous = check(dict(source, edits=[], scene=source["scene"] + [another]))["issues"][0]
    assert ambiguous["ambiguous"] and ambiguous["candidateCount"] == 2
    destination = dict(world, zones=[dict(zone, id="b")])
    save(b, destination)
    moved = audit(a, b, "--follow")
    assert moved["affected"] == ["a", "b"] and moved["added"] == 1
    assert moved["issues"][0]["atPreviousPosition"] == [dict(id="one", zone="b", edited=True)]
    save(d / "migration.json", moved)
    assert not check(source, edits=source["edits"])["complete"]
    save(b, dict(world, zones=[dict(zone, recipe="missing.json")]))
    assert not audit(a, b)["complete"]
    run("world-audit", a, b, "--follow", "--follow", error="world-audit")
    print("OK  template edits, active follow, turns and scale, same-name replacements, invalid and ambiguous, migration")


def paging(d):
    dozen = [dict(id=f"t{i}", recipe="items.json", width=8, depth=6, position=[i * 8, 0, 0]) for i in range(12)]
    a, b = d / "first.json", d / "reversed.json"
    save(a, dict(format=1, seed=10, zones=dozen))
    save(b, dict(format=1, seed=10, zones=dozen[::-1]))
    assert audit(a, b, ok=True)["affected"] == []
    for z in dozen:
        z["position"][1] += .25
    save(b, dict(format=1, seed=10, zones=dozen[::-1]))
    short, full = audit(a, b), audit(a, b, "--all")
    assert short["omitted"] == 6 and short["issues"] == full["issues"][:6]
    assert full["conflicts"] == len(full["issues"]) == 12
    print("OK  repeated template, stable under zone order and complete --all")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory() as tmp:
        folder = args.keep or Path(tmp)
        if args.keep:
            folder.mkdir()
        recut(folder)
        checks(folder)
        paging(folder)
