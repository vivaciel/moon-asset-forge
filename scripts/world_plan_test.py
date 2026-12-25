"""Global path and external slots through the real planning and world CLIs."""
import argparse
from copy import deepcopy
import json
import math
from pathlib import Path
from tempfile import TemporaryDirectory

from focus import read, rows, run, save

SHAFT = "lights/mark71/light/r0c0/shaft"
COLOR = [211, 26, 83]


def plan(d, name, data, error=None):
    source = d / (name + ".json")
    dest = d / name
    save(source, data)
    answer = run("world-plan", source, dest, error=error)
    assert read(source) == data
    if error:
        assert not dest.exists()
        (d / (name + ".log")).write_text(answer)
        return
    report = json.loads(answer)
    assert not report["geometry"] and read(dest / "plan.json") == data
    assert not list(dest.rglob("*.obj"))
    assert json.loads(run(*report["next"]))["instances"] == report["instances"]
    save(dest / "summary.json", report)
    return dest


def zones(lengths):
    return [dict(id="z%02d" % i, width=w, depth=10, position=[sum(lengths[:i]), 0, 0])
            for i, w in enumerate(lengths)]


def road():
    return dict(format=1, seed=43, zones=zones([37]*24),
                assets=[dict(id="unit", ref="harbor:boulevard@1"), dict(id="stone", ref="paths:pair@1")],
                spaces=[dict(id="way", points=[[0, 0, 5], [888, 0, 5]])],
                scene=[dict(id="lights", asset="unit", rule="studio/along@1", space="way",
                            reserve=[2.4, 3.2, 1], params=dict(start=2.5, spacing=6, includeEnd=False)),
                       dict(id="edges", asset="stone", follow="lights", position=[.85, 0, 0])],
                edits=[dict(id=SHAFT, asset="forge/lathe@1.0.0", params=dict(color=COLOR))])


def inspect_line(path):
    members = {}
    for zone in read(path / "world.json")["zones"]:
        table = rows(read(path / "layout" / zone["id"] / "layout.json"))
        assert not members.keys() & table.keys()
        for key, row in table.items():
            if row["parent"] is None:
                row["position"][0] += zone["position"][0]
        members.update(table)
    assert len(members) == 1332
    assert members[SHAFT]["params"]["color"] == COLOR
    for i in range(148):
        light, edge = members[f"lights/mark{i}"], members[f"edges/mark{i}"]
        assert light["position"] == [2.5+6*i, 0, 5]
        assert math.isclose(math.dist(light["position"], edge["position"]), .85)
    return members


def continuous(d):
    data = road()
    # The original local restart, including the 23 one-metre errors.
    template = deepcopy(data)
    del template["zones"], template["edits"]
    template["spaces"][0]["points"][1][0] = 37
    save(d / "restart.json", template)
    save(d / "old.json", dict(format=1, seed=43, zones=[dict(z, recipe="restart.json") for z in data["zones"]]))
    run("world", d / "old.json", d / "old")
    xs = sorted(z["position"][0] + v["position"][0] for z in data["zones"]
                for v in read(d / "old" / z["id"] / "layout.json")["instances"]
                if v["parent"] is None and v["asset"] == "unit")
    assert len(xs) == 144 and sum(b-a == 7 for a, b in zip(xs, xs[1:])) == 23
    base = plan(d, "continuous", data)
    records = inspect_line(base)
    assert read(base / "summary.json")["positions"] == 148
    slots = read(base / "slots.json")["slots"]
    assert len(slots) == 296 and slots[71]["zone"] == "z11"
    data["zones"].reverse()
    reverse = plan(d, "reverse", data)
    assert read(reverse / "slots.json")["slots"] == slots
    assert inspect_line(reverse) == records
    data["zones"] = zones([37]*10+[44,30]+[37]*12)
    cut = plan(d, "cut", data)
    assert inspect_line(cut) == records
    review = json.loads(run("world-audit", base / "world.json", cut / "world.json"))
    assert review["ok"] and review["complete"] and review["edits"] == 1
    assert review["affected"] == ["z10", "z11"]
    save(cut / "audit.json", review)
    for name in (base, cut):
        w = name / "world.json"
        hit = json.loads(run("world-find", w, "z11", "--id", SHAFT))["instance"]
        assert hit["worldPosition"][0] == 428.5 and hit["params"]["color"] == COLOR
        run("world-build", w, name / "single", "z11")
        assert (name / "single/z11/layout.json").read_bytes() == (name / "layout/z11/layout.json").read_bytes()
        assert (name / "single/z11/scene.obj").read_bytes().count(b"\nf ") > 1000
        run("world-pack", w, name / "pack", "z11")
    for i in set(range(24)) - {10, 11}:
        file = f"layout/z{i:02}/layout.json"
        assert (base / file).read_bytes() == (cut / file).read_bytes()
    run("world-plan", d / "continuous.json", base, error="already exists")
    print("OK  888m, local restart 144 with 23 gaps of 7m, global 148 with 147 gaps of 6m; 1332 stable rows after cut, red shaft x=428.5")


def varied(d):
    data = json.loads(run("world-plan", "--example"))
    data["zones"] = [dict(id="turn", width=4, depth=3.5, scale=2, yaw=90, position=[0, 1, 8]),
                     dict(id="exit", width=8, depth=8, position=[7, 0, 0])]
    data["spaces"][0]["points"] = [[1, 0, 2], [10, 0, 2], [10, 0, 6]]
    data["scene"][0]["params"].update(start=1, spacing=2, includeEnd=True)
    a = plan(d, "corner", data)
    positions = [r["world"]["position"] for r in read(a / "slots.json")["slots"] if r["batch"] == "lights"]
    assert positions == [[2, 0, 2], [4, 0, 2], [6, 0, 2], [8, 0, 2], [10, 0, 2], [10, 0, 4], [10, 0, 6]]
    data["scene"][0]["params"]["includeEnd"] = False
    b = plan(d, "no-end", data)
    assert read(b / "summary.json")["positions"] == 6
    points = json.loads(run("slots", "--example"))
    points["zones"] = zones([5,5])
    first = plan(d, "points", points)
    points["zones"] = zones([8,2])
    other = plan(d, "moved", points)
    assert read(first / "world.json")["zones"][1]["edits"] == read(other / "world.json")["zones"][0]["edits"]
    assert [r["seed"] for r in read(first / "slots.json")["slots"]] == [r["seed"] for r in read(other / "slots.json")["slots"]]
    review = json.loads(run("world-audit", first / "world.json", other / "world.json", "--follow"))
    assert not review["ok"] and review["complete"]
    assert review["issues"][0]["atPreviousPosition"] == [dict(zone="z00", id="ridge/b9", edited=True)]
    save(other / "audit.json", review)
    print("OK  unequal zones, quarter-turn and scale, corner, endpoint, external slots migrate with their edit and seed")


def budget(d):
    doc = road()
    doc.pop("edits")
    doc["scene"] = [dict(id="line", asset="unit", space="way", rule="studio/along@1", params=dict(start=.5, spacing=1))]
    doc["spaces"][0]["points"] = [[0, 0, 3], [1800, 0, 3]]
    doc["assets"] = [dict(id="unit", ref="cafe:coralChair@1")]
    doc["zones"] = zones([450]*4)
    large = plan(d, "large", doc)
    assert [z["instances"] for z in read(large / "layout/index.json")["zones"]] == [5400]*4
    doc["zones"] = zones([1800])
    plan(d, "one-zone", doc, "20000 nodes per zone")
    doc["spaces"][0]["points"][1][0] = 20001
    plan(d, "too-long", doc, "20000 per rule")
    print("OK  21600 nodes across four zones, same nodes in a single zone and >20000 rule placements rejected")


def failures(d):
    data = json.loads(run("world-plan", "--example"))
    for name, width, message in [("gap", 4, "no zone"), ("straddle", 4.6, "outside zone"),
                                 ("boundary", 4.5, "ambiguous"), ("overlap", 7, "overlap")]:
        alt = deepcopy(data)
        alt["zones"][0]["width"] = width
        if name == "boundary":
            alt["zones"][1].update(position=[width, 0, 0], width=12-width)
        plan(d, name, alt, message)
    bad = deepcopy(data)
    bad["zones"][1]["yaw"] = 45
    plan(d, "turn45", bad, "quarter turns")
    bad = deepcopy(data)
    bad["edits"][0]["id"] += "/missing"
    plan(d, "stale", bad, "stale target")
    bad = json.loads(run("slots", "--example"))
    bad["zones"] = zones([10])
    bad["scene"][0]["slots"][0]["key"] = "b9"
    plan(d, "duplicate", bad, "duplicate placement")
    print("OK  holes, ambiguous edge, overflow, duplicate keys, invalid transform and stale child rejected before writing")


def exercise(d):
    continuous(d)
    varied(d)
    budget(d)
    failures(d)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    if args.keep:
        args.keep.mkdir()
        exercise(args.keep.resolve())
    else:
        with TemporaryDirectory() as tmp:
            exercise(Path(tmp))
