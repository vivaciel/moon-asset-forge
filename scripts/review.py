"""Rehearse two rounds with a real CLI. No viewer, model service or network."""
import argparse
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, save, rows, run, obj

KEY = "knobs/r0c1"
DIAL = {"id": "newDial", "source": "studio/dial@1"}
SWAP = {"use": "newDial", "assets": [DIAL]}
INTENT = {
    "goal": "只改中间旋钮，增加握圈和读数线",
    "references": [{"source": "docs/focus-pair.png", "region": "左图锁扣外圈",
                    "borrow": "只借分面反光，不借颜色"}],
    "keep": ["旋钮中心", "面板刻度", "右侧红旋钮"],
    "assumptions": ["背面沿用旧轴心，尺寸按原槽，光照只用于检查"],
    "views": [{"scope": "selection", "eye": [0.65, 0.8, 1]},
              {"scope": "context", "eye": [0.22, 1.5, 1]},
              {"scope": "selection", "eye": [0, 1, 0]}],
}


def same_layout(a, b, key):
    def outside(directory):
        return {k: v for k, v in rows(read(directory / "layout.json")).items()
                if k != key and not k.startswith(key + "/")}
    assert outside(a) == outside(b)


def bench(d):
    original = (ROOT / "examples/console.json").read_bytes()
    source, work = d / "console.json", d / "work"
    source.write_bytes(original)
    hit = json.loads(run("find", source, "--id", KEY))
    assert hit["trace"]["swapLimit"]["size"] == [.12, .08, .12]
    assert hit["trace"]["placement"]["rule"] == "forge/pave@1.0.0"
    run("focus", source, KEY, work)
    save(work / "intent.json", INTENT)
    wide = dict(SWAP, assets=[dict(DIAL, params={"radius": .07})])
    save(work / "swap.json", wide)
    errors = []
    for cmd in ("focus-preview", "focus-apply", "focus-review"):
        args = [d / "rejected"] if cmd == "focus-review" else []
        msg = run(cmd, work, *args, error="exceeds reservation")
        assert KEY in msg and "0.14" in msg and "0.12" in msg
        errors.append(msg)
    assert not (work / "result.json").exists() and not (d / "rejected").exists()
    # Wider slot, explicit replan. Original remains untouched.
    larger = read(source)
    larger["scene"][1].update(reserve=[.14, .08, .14], width=.48, depth=.14,
                              position=[.05, .045, .055], params={"gap": .03})
    save(d / "larger.json", larger)
    run("focus", d / "larger.json", KEY, d / "large")
    save(d / "large/swap.json", wide)
    run("focus-review", d / "large", d / "wide")
    assert read(d / "wide/preview/layout.json")["instances"][0]["radius"] == .07
    print("OK  width .14 rejected in .12 slot, accepted after explicit replan")

    save(work / "swap.json", SWAP)
    first, second = d / "first", d / "second"
    run("focus-review", work, first)
    patch = {".": {"angle": -60}, "grip": {"sides": 108}}
    save(work / "edit.json", patch)
    assert json.loads(run("focus-preview", work, "grip"))["instance"]["params"]["sides"] == 108
    run("focus-review", work, second)
    run("focus-review", work, first, error="exist")
    assert read(first / "edit.json") == {".": {}}
    assert read(second / "intent.json") == INTENT
    assert not (work / "result.json").exists()
    for folder in (first, second):
        report = read(folder / "report.json")
        assert report["impact"]["outsideNodes"] == 6
        assert report["impact"]["changed"] == [KEY]
        assert set(report["impact"]["added"]) == {KEY + "/" + k for k in ("grip", "cap", "index")}
        same_layout(folder / "before", folder / "after", KEY)
        for path, group, stage in (("base", "selection", "before"), ("preview", "selection", "after"),
                                   ("before", "context", "before"), ("after", "context", "after")):
            vertices, faces = obj(folder / path)
            stats = report[group][stage]
            assert len(faces) == stats["triangles"] and len(vertices) == stats["vertices"]
            assert all(1 <= i <= len(vertices) for f in faces for i in f)
    assert len(obj(second / "preview")[1]) > len(obj(first / "preview")[1])
    save(work / "edit.json", {".": {"angle": 5}})
    run("focus-apply", second)
    result = second / "result.json"
    assert read(result)["edits"][0] == read(source)["edits"][0]
    assert read(result)["edits"][1]["params"]["angle"] == -60
    frozen = d / "locked.json"
    frozen.write_text(run("freeze", result), encoding="utf8")
    run("build", frozen.name, "built", cwd=d)
    for name in ("scene.obj", "layout.json"):
        path = second / "after" / name
        if name.endswith("json"):
            assert read(path) == read(d / "built" / name)
        else:
            assert path.read_bytes() == (d / "built" / name).read_bytes()
    run("focus", result, KEY + "/index", d / "index")
    save(d / "index/swap.json", {"use": "plain"})
    assert KEY in run("focus-review", d / "index", d / "bad", error="top-level")
    changed = read(source)
    changed["assets"][0]["params"]["color"] = [11, 22, 33]
    save(source, changed)
    errors.append(run("focus-apply", first, error="stale review"))
    assert not (first / "result.json").exists() and read(source) == changed
    source.write_bytes(original)
    (d / "failures.log").write_text("".join(errors), encoding="utf8")
    print("OK  two rounds, locked approval, actual OBJ costs, six untouched records and frozen replay")


def cafe(d):
    source = ROOT / "examples/cafe.json"
    work, key = d / "window", "tables/r1c0"
    run("focus", source, key, work)
    save(work / "swap.json", {"use": "plot"})
    assert key + "/left/seat" in run("focus-apply", work, error="stale target")
    save(work / "swap.json", {"use": "table"})
    pair = d / "cafe"
    run("focus-review", work, pair)
    report = read(pair / "report.json")
    assert report["impact"]["outsideNodes"] == 487
    seat, = report["impact"]["existingEdits"]
    assert seat["before"] == seat["after"] == {"color": [254, 177, 49]}
    same_layout(pair / "before", pair / "after", key)
    run("focus-apply", pair)
    assert read(pair / "result.json")["edits"] == read(source)["edits"]
    print("OK  matched seat override survives, incompatible substitution rejected, 487 neighbours stable")


def zone(d):
    world, work = d / "map.json", d / "local"
    # Two zones sharing a template. One already has a single exception.
    z = dict(width=.58, depth=.25, recipe="console.json")
    data = dict(format=1, seed=32, zones=[
        dict(z, id="a", position=[.58, 0, .25], yaw=180,
             refine=[dict(id=KEY, asset="socket", use="socket")]),
        dict(z, id="b", position=[1, 0, 0])])
    save(world, data)
    run("world", world, d / "old")
    run("world-focus", world, "a", KEY, work)
    save(work / "swap.json", SWAP)
    run("focus-review", work, d / "zone")
    copy = d / "altered.json"
    run("focus-apply", d / "zone", copy)
    run("world", copy, d / "new")
    assert read(world) == data and read(copy)["zones"][1] == data["zones"][1]
    assert (d / "old/b/layout.json").read_bytes() == (d / "new/b/layout.json").read_bytes()
    same_layout(d / "old/a", d / "new/a", KEY)
    assert read(d / "new/a/layout.json") == read(d / "zone/after/layout.json")
    print("OK  rotated zone reuses original path, shared template fork and other zone preserved")


def regenerated(d):
    old, fresh, copy = d / "console.json", d / "new.json", d / "retained.json"
    data = read(old)
    data.pop("edits")
    data["scene"].reverse()
    data["assets"][2]["params"]["color"] = [44, 55, 66]
    save(fresh, data)
    assert json.loads(run("reapply", old, fresh, copy))["reapplied"] == ["knobs/r0c2"]
    assert read(copy)["edits"] == read(old)["edits"] and read(fresh) == data
    run("reapply", old, fresh, copy, error="exists")
    fresh = d / "incompatible.json"
    rejected = d / "bad.json"
    save(fresh, dict(data, refine=[]))
    run("reapply", old, fresh, rejected, error="missing refine")
    for item, reason in ((dict(data, seed=90), "seed"), (dict(data, edits=[
            dict(id="knobs/r0c2", asset="plain", params=dict(color=[1,2,3]))]), "conflicting")):
        save(fresh, item)
        assert "knobs/r0c2" in run("reapply", old, fresh, rejected, error=reason)
    data["scene"][1]["position"][0] += .01
    save(fresh, data)
    run("reapply", old, fresh, rejected, error="placement")
    data["scene"][1]["width"] = .30
    save(fresh, data)
    run("reapply", old, fresh, rejected, error="stale target")
    assert not rejected.exists()
    print("OK  reapply after reorder, refuse moved, conflicting, reseeded and missing targets")


def external(d):
    # New subject composed at run time, with a host-owned neighbour.
    source = d / "observatory.json"
    save(source, dict(format=1, seed=110, assets=[
        dict(id="lens", source="forge/lathe@1.0.0", params=dict(radius=.7, height=.15)),
        dict(id="scope", external="observatory/tube", version="7", size=[3,2,1])],
        scene=[dict(id="optic", asset="lens"), dict(id="housing", asset="scope", position=[2.3,0,0])]))
    work, pair = d / "lens", d / "layout-only"
    run("focus", source, "optic", work)
    save(work / "edit.json", {".": {"sides": 64}})
    run("focus-review", work, pair, "--layout")
    assert read(pair / "report.json")["context"]["triangleDelta"] is None
    assert read(pair / "report.json")["selection"]["triangleDelta"] == 128
    assert not (pair / "after/scene.obj").exists()
    same_layout(pair / "before", pair / "after", "optic")
    run("focus-apply", pair)
    run("layout", pair / "result.json", d / "host")
    assert read(d / "host/layout.json") == read(pair / "after/layout.json")
    print("OK  external telescope housing, local lens OBJ and explicit unknown context cost")


def run_all(folder):
    bench(folder)
    cafe(folder)
    zone(folder)
    regenerated(folder)
    external(folder)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path, help="new directory for reproducible review evidence")
    args = parser.parse_args()
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    if args.keep:
        args.keep.mkdir()
        run_all(args.keep)
    else:
        with TemporaryDirectory() as tmp:
            run_all(Path(tmp))
