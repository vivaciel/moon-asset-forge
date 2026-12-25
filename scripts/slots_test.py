"""External keyed placements, with real recipe and mesh round trips."""
import argparse
import json
import math
from pathlib import Path
from tempfile import TemporaryDirectory

from focus import read, rows, run, save, unchanged


def points(keys):
    # A script can skip candidates, revisit the same keys and sample height.
    return [dict(key=f"cell{k}", position=[k*2, round(math.sin(k)*.3, 3), k % 5],
                 yaw=(39*k) % 360, scale=1 + (k % 3)/8) for k in keys]


def pack(d, name, data):
    path = d / (name + ".json")
    save(path, data)
    run("pack", path, d / name)
    return rows(read(d / name / "pack.json"))


def outside(d):
    data = json.loads(run("slots", "--example"))
    path = d / "example.json"
    save(path, data)
    report = json.loads(run("build", path, d / "example"))
    assert report["instances"] == 4 and report["triangles"] > 0
    tree = data["scene"][0]
    keys = [k for k in range(40) if k % 5 not in (0, 4)]
    tree["slots"] = points(keys)
    data["edits"][0]["id"] = "ridge/cell7"
    data["assets"].append(dict(id="other", source="forge/tree@1.0.0", params=dict(taper=.82)))
    data["scene"].extend([
        dict(id="random", reserve=.8, slots=points(keys), position=[0, 0, 8],
             mix=[dict(asset="tree"), dict(asset="other")], seed=1),
        dict(id="keep", asset="other", position=[-2, 0, 0])])
    before = pack(d, "before", data)
    assert len(before) == 3*len(keys) + 1
    assert {r["asset"] for k, r in before.items() if k.startswith("random/")} == {"tree", "other"}
    assert len({r["mesh"] for k, r in before.items() if k.startswith("edge/")}) == len(keys)
    assert before["ridge/cell7"]["params"]["height"] == 1.9
    assert before["ridge/cell7"]["position"] == [14, .197, 2]
    for i in [0, 2]:
        data["scene"][i]["slots"].reverse()
    assert pack(d, "reverse", data) == before
    for i in [0, 2]:
        data["scene"][i]["slots"] = points([80] + [k for k in keys if k not in (2, 33)])
    after = pack(d, "after", data)
    common = before.keys() & after.keys()
    assert len(common) == len(before) - 6 and len(after) == len(common) + 3
    assert all(before[k] == after[k] for k in common)
    old, new = (read(d / key / "pack.json")["meshes"] for key in ("before", "after"))
    for key in {before[k]["mesh"] for k in common}:
        assert (d / "before" / old[key]).read_bytes() == (d / "after" / new[key]).read_bytes()
    path = d / "after.json"
    names = d / "names.json"
    save(names, dict(labels={"ridge": "坡顶"}))
    batch = json.loads(run("locate", path, "坡顶", "--labels", names,
                           "--limit", "1", "--save-set", d / "set.json"))
    assert batch["total"] == len(keys) - 1 and len(batch["hits"]) == 1
    run("locate", path, "--check-set", d / "set.json")
    for batch in ["ridge", "edge"]:
        trace = json.loads(run("find", path, "--id", batch + "/cell7"))["trace"]["placement"]
        assert trace["slotCount"] == len(keys)-1 and "slots" not in trace
        assert trace["slot"] == points([7])[0]
    pick, work = d / "pick.json", d / "trial"
    run("locate", path, "--id", "edge/cell7", "--save", pick)
    run("try-edit", pick, '{"color":[10,22,30]}', work)
    run("focus-apply", work)
    run("check-edit", work, d / "after/pack.json")
    trial = rows(read(work / "verified/pack.json"))
    unchanged(after, trial, {"edge/cell7"})
    assert trial["edge/cell7"]["params"]["color"] == [10, 22, 30]
    assert read(path) == data
    print("OK  24 scattered keys, stable reordered rows and retained meshes,", len(common),
          "unchanged after two removals and one addition, single edit verified")


def adoption(d):
    data = dict(format=1, seed=8, assets=[dict(id="chair", ref="cafe:coralChair@1")],
                scene=[dict(id="row", asset="chair", slots=[
                    dict(key="desk", position=[1, 0, 2], pitch=5, yaw=15),
                    dict(key="corner", position=[0, 1, 4], rotation=[0, 1, 0, 0])])])
    save(d / "chairs.json", data)
    run("adopt", "sea-seat@1", d / "chairs.json", d / "chairs", "--rule", "row")
    before = rows(read(d / "chairs/pack.json"))
    assert before["row/corner"]["rotation"] == [0, 1, 0, 0]
    updated = read(d / "chairs/result.json")
    updated["scene"][0]["slots"].append(dict(key="door", position=[4, 0, 2]))
    after = pack(d, "extended", updated)
    assert all(after[k] == v for k, v in before.items())
    assert after["row/door/seat"]["params"]["color"] == [24, 105, 166]
    assert not updated.get("edits")
    save(d / "frozen.json", json.loads(run("freeze", d / "extended.json")))
    run("build", d / "extended.json", d / "extended")
    with TemporaryDirectory() as clean:
        run("build", d / "frozen.json", d / "replay", cwd=clean)
    for file in ["layout.json", "scene.obj"]:
        assert (d / "extended" / file).read_bytes() == (d / "replay" / file).read_bytes()
    print("OK  adopted child defaults, mixed Euler and XYZW input, standalone frozen OBJ and layout")


def failures(d):
    path = d / "bad.json"
    data = json.loads(run("slots", "--example"))
    data["scene"][0]["slots"] = []
    save(path, data)
    run("layout", path, d / "no-output", error="stale target")
    assert not (d / "no-output").exists()
    data.pop("edits")
    save(path, data)
    report = json.loads(run("layout", path, d / "empty"))
    assert report["instances"] == 0 and len(report["warnings"]) == 2
    batch = data["scene"][0]
    point = dict(key="i", position=[0, 0, 0])
    for slots, why in [
        ("data.json", "expected array"), (None, "expected array"), ([point, point], "duplicate placement"),
        ([dict(key="missing")], "position"), ([dict(point, scale=0)], "scale"),
        ([dict(point, yaw=361)], "yaw"), ([dict(point, position=[1, 2])], "three numbers"),
        ([dict(point, rotation=[0, 1, 0])], "XYZW"), ([dict(point, rotation=[0, 0, 0, 0])], "unit quaternion"),
        ([dict(point, rotation=[0, 0, 0, 1], pitch=0)], "use rotation or yaw/pitch"),
        ([dict(point, asset="grass")], "unknown field"), ([dict(point, key="../bad")], "invalid placement key"),
        ([dict(point, key="..")], "reserved slot key"), ([point]*20001, "placement budget"),
        (points(range(10001)), "instance budget")]:
        batch["slots"] = slots
        save(path, data)
        run("layout", path, d / "no-output", error=why)
        assert not (d / "no-output").exists()
    batch["slots"] = [point]
    for field, value in [("rule", "forge/scatter@1.0.0"), ("space", "other"), ("params", {}), ("follow", "ridge")]:
        batch[field] = value
        save(path, data)
        run("layout", path, d / "no-output", error="error:")
        del batch[field]
    batch["reserve"] = .6
    save(path, data)
    run("layout", path, d / "no-output", error="exceeds shared reservation")
    print("OK  empty and stale inputs, conflicting sources, invalid keys and transforms, budgets and reservations")


def exercise(d):
    outside(d)
    adoption(d)
    failures(d)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    if args.keep:
        args.keep.mkdir()
        exercise(args.keep.resolve())
    else:
        with TemporaryDirectory() as folder:
            exercise(Path(folder))
