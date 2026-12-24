"""Native CLI regression for a mixed row of display stands, no engine required."""
import json
import math
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/native/debug/build/cmd/forge/forge.exe"
RED = [227, 19, 40]


def run(root, *args, error=None, many=False):
    p = subprocess.run([CLI, *args], cwd=root, capture_output=True, text=True, timeout=20)
    if error:
        assert p.returncode == 1 and error in p.stdout, (args, error, p)
        return
    assert p.returncode == 0, (args, p.stdout, p.stderr)
    return [json.loads(s) for s in p.stdout.splitlines()] if many else json.loads(p.stdout)


def save(path, doc):
    path.write_text(json.dumps(doc), encoding="utf-8")


def nodes(path):
    rows = json.loads(path.read_bytes())["instances"]
    table = {r["id"]: r for r in rows}
    assert len(table) == len(rows)
    return table


def outputs(folder):
    return (folder / "layout.json").read_bytes(), (folder / "scene.obj").read_bytes()


def fixture(root):
    (root / "project").mkdir()
    save(root / "project/stands.json", {"assets": [
        dict(id="base", source="forge/brick@1.0.0", params=dict(width=.6, height=.75, depth=.6)),
        dict(id="lid", source="forge/brick@1.0.0", params=dict(width=.8, height=.1, depth=.8)),
        dict(id="case", size=[.8, .85, .8], children=[
            dict(id="body", asset="base"), dict(id="cap", asset="lid", position=[0, .75, 0])])]})
    brief = run(root, "show", "stands:case@1", "--brief")
    assert brief["footprint"]["size"] == [.8, .85, .8]
    assert not {"assets", "definition", "generator", "rules"}.intersection(brief)
    source = next(r["id"] for r in run(root, "list", "白盒", many=True) if r["id"] == "forge/block@1")
    return dict(format=1, seed=17, assets=[
        dict(id="bay", source=source, params={"size": [1, 1, 1]}),
        dict(id="low", source=source, params={"size": [.5, .25, .5]}),
        dict(id="stand", ref="stands:base@1"), dict(id="display", ref=brief["id"])],
        scene=[dict(id="aisle", rule="forge/pave@1.0.0", width=12, depth=1, reserve=[1, 1, 1],
                    mix=[dict(asset="bay"), dict(asset="low")], params=dict(alternate=True)),
               dict(id="end", asset="bay", position=[13, 0, .5], yaw=14, scale=.7),
               dict(id="endcap", asset="low", position=[13, 0, 1.5])],
        edits=[dict(id="endcap", asset="low", params=dict(color=[19, 180, 130]))])


def scene(root, base):
    save(root / "row.json", base)
    run(root, "build", "row.json", "before")
    before = nodes(root / "before/layout.json")
    assert len(run(root, "find", "row.json", "end", many=True)) == 2
    one = run(root, "find", "row.json", "--id", "end")["refine"]
    assert one["asset"] == "bay" and one["at"] == [13, 0, .5]
    changes = [dict(asset="bay", use="stand"), dict(one, use="display")]
    live = dict(base, refine=changes)
    save(root / "live.json", live)
    child = run(root, "find", "live.json", "--id", "end/cap")
    assert "refine" not in child and child["edit"]["params"] == {} and child["params"]["height"] == .1
    paint = dict(child["edit"], params=dict(color=RED))
    live["edits"] = base["edits"] + [paint]
    save(root / "live.json", live)
    run(root, "build", "live.json", "after")
    after = nodes(root / "after/layout.json")
    hit = run(root, "find", "live.json", "--id", "end/cap")
    assert hit["params"] == after["end/cap"]["params"] and hit["edit"] == paint
    fuzzy = run(root, "find", "live.json", "end/cap")
    assert "params" not in fuzzy and fuzzy["edit"]["params"] == {}
    assert set(after) == set(before) | {"end/body", "end/cap"}
    refined = {k for k, n in before.items() if n["asset"] == "bay"}
    assert 1 < len(refined) < len(before) - 1  # both candidates drawn
    for key, old in before.items():
        new = after[key]
        if key not in refined:
            assert old == new, key
            continue
        assert new["draftAsset"] == "bay" and new["asset"] == ("display" if key == "end" else "stand")
        for field in ("parent", "position", "rotation", "scale", "seed"):
            assert new[field] == old[field], (key, field)
    summary = run(root, "overview", "live.json")
    assert summary["refined"] == len(refined) and summary["placements"] == len(before)
    assert summary["nodes"] == len(after) and not summary["warningCount"]
    # Transformed red lid in the exported OBJ. Each stand is one box except the lidded case.
    lines = outputs(root / "after")[1].splitlines()
    verts = [list(map(float, s.split()[1:])) for s in lines if s.startswith(b"v ")]
    assert len(verts) == 8 * (len(before) + 1)
    assert sum(s.startswith(b"f ") for s in lines) == 12 * (len(before) + 1)
    red = [v for v in verts if [round(255 * c) for c in v[3:]] == RED]
    assert len(red) == 8 and all(abs(x - 13) < .4 and abs(z - .5) < .4 for x, y, z, *_ in red)
    assert sorted(round(v[1], 6) for v in red) == [.525] * 4 + [.595] * 4
    run(root, "build", "live.json", "draft", "--draft")
    assert outputs(root / "draft") == outputs(root / "before")
    run(root, "layout", "live.json", "plain", "--draft")
    assert before == nodes(root / "plain/layout.json")
    run(root, "pack", "live.json", "plain", "--draft")
    assert set(before) == set(nodes(root / "plain/pack.json"))
    frozen = run(root, "freeze", "live.json")
    assert frozen["refine"] == changes and all("ref" not in a for a in frozen["assets"])
    offline = root / "offline"
    offline.mkdir()
    save(offline / "locked.json", frozen)
    run(offline, "build", "locked.json", "replay")
    assert outputs(offline / "replay") == outputs(root / "after")
    print("OK  mixed row, exact selection, transformed OBJ lid, preserved draft edits, standalone replay")
    return changes, paint


def world(root, changes, paint):
    near = dict(id="near", recipe="row.json", width=14, depth=2, yaw=180, position=[28, 0, 2])
    far = dict(id="far", recipe="row.json", width=14, depth=2)
    doc = dict(format=1, seed=47, zones=[near, far])
    save(root / "map.json", doc)
    run(root, "world", "map.json", "old")
    hit = run(root, "world-find", "map.json", "near", "--id", "end")["instance"]
    assert math.dist(hit["worldPosition"], [15, 0, 1.5]) < 1e-8
    assert hit["refine"]["at"] == changes[1]["at"]
    near.update(refine=changes, edits=[paint])
    save(root / "map.json", doc)
    run(root, "world", "map.json", "new")
    assert (root / "old/far/layout.json").read_bytes() == (root / "new/far/layout.json").read_bytes()
    far["recipe"] = "missing.json"
    save(root / "map.json", doc)
    assert run(root, "overview", "map.json")["zonesWithOverrides"] == 1
    assert run(root, "overview", "map.json", "near")["refined"] > 1
    run(root, "world-build", "map.json", "solo", "near")
    refined = nodes(root / "solo/near/layout.json")
    assert refined == nodes(root / "new/near/layout.json") and refined["end/cap"]["params"]["color"] == RED
    run(root, "world", "map.json", "solo", "near", "--draft")
    assert nodes(root / "solo/near/layout.json") == nodes(root / "old/near/layout.json")
    run(root, "world-pack", "map.json", "solo", "near", "--draft")
    assert set(nodes(root / "solo/pack-near.json")) == set(nodes(root / "old/near/layout.json"))
    print("OK  rotated zone, local guard, unchanged far zone and selected rebuild with absent neighbor")


def failures(root, base, changes, paint):
    for patch, error in [({"asset": "low"}, "target changed"), ({"id": "lost"}, "stale placement"),
                         ({"at": [13.01, 0, .5]}, "placement moved"), ({"use": "absent"}, ".use")]:
        save(root / "bad.json", dict(base, refine=[dict(changes[1], **patch)]))
        run(root, "layout", "bad.json", "bad", error=error)
    for edit, error in [(dict(paint, id="end/removed"), "stale target"),
                        (dict(paint, id="end", asset="bay"), "target changed")]:
        save(root / "bad.json", dict(base, refine=changes, edits=[edit]))
        run(root, "build", "bad.json", "bad", "--draft", error=error)
    print("OK  stale, moved and changed targets rejected, including draft export")


if __name__ == "__main__":
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    with TemporaryDirectory() as tmp:
        root = Path(tmp)
        base = fixture(root)
        changes, paint = scene(root, base)
        world(root, changes, paint)
        failures(root, base, changes, paint)
