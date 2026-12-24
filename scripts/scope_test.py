"""Check CLI scope advice against independent layout, OBJ and saved recipe output."""
import argparse
import json
import math
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import CLI, ROOT, RED, obj, read, rows, run, save


def snapshot(folder):
    return {p: p.read_bytes() if p.is_file() else None for p in folder.rglob("*")}


def reject(*args):
    result = subprocess.run([CLI, *args], cwd=ROOT, capture_output=True, timeout=30)
    assert result.returncode == 1, (args, result)


def inspect(work, name, status, *flags):
    before = snapshot(work)
    output = run("focus-scope", work, *flags)
    assert snapshot(work) == before
    report = json.loads(output)
    assert report["status"] == status, report
    context = read(work / "context.json")
    assert report["zone"] == context["zone"] and report["target"] == context["focus"]["id"]
    if status in ("keep", "expand"):
        assert report["complete"] == report["geometry"] == ("--layout" not in flags)
        assert report["changed"] == len(report["changes"]) and report["omitted"] == 0
    else:
        assert report["scope"] is None and report["error"] and not report["complete"]
        destination = work.parent / "rejected"
        reject("focus-retry", work, destination)
        assert not destination.exists() and snapshot(work) == before
    (work.parent / (name + ".json")).write_text(output, encoding="utf8")
    return report


def trial_lamp(work, parent, name):
    patch = {"height": .49}
    save(work / "edit.json", {".": patch})
    report = inspect(work, name, "expand")
    assert report["scope"] == parent and report["edit"] == {"shaft": patch}
    assert report["levels"] == 2
    changes = {r["id"]: r for r in report["changes"]}
    assert set(changes) == {parent + k for k in ("", "/shaft", "/socket", "/glass")}
    assert {k for k, v in changes.items() if v["direct"]} == {parent + "/shaft"}
    assert all(r["fields"] for r in changes.values())
    new = work.parent / (name + "-retry")
    assert report["next"] == ["focus-retry", str(work), "NEW"]
    before = snapshot(work)
    reject("focus-retry", work, work / "preview" / "nested")
    output = run(*report["next"][:2], new)
    assert read(new / "edit.json") == report["edit"]
    assert read(new / "context.json")["focus"]["id"] == parent
    assert read(new / "context.json")["zone"] == report["zone"]
    assert obj(new / "base")[0] != obj(new / "preview")[0]
    saved = snapshot(new)
    reject("focus-retry", work, new)
    assert snapshot(work) == before and snapshot(new) == saved
    print(name, "scope + retry stdout bytes:", (work.parent / (name + ".json")).stat().st_size,
          "+", len(output.encode()), "local OBJ triangles:", len(obj(new / "base")[1]),
          "+", len(obj(new / "preview")[1]))
    return new, changes


def lamps(d):
    source, work = d / "lamp-row.json", d / "leaf"
    original = (ROOT / "examples/lamp-row.json").read_bytes()
    source.write_bytes(original)
    parent = "row/r0c1"
    key = parent + "/shaft"
    run("focus", source, key, work)
    save(work / "edit.json", {".": {"color": RED}})
    keep = inspect(work, "color", "keep")
    assert keep["scope"] == key and keep["edit"] == read(work / "edit.json")
    assert [r["id"] for r in keep["changes"]] == [key]
    run("focus-preview", work)
    run("focus-apply", work, d / "painted.json")
    painted = read(source)
    painted["edits"][0]["params"]["color"] = RED
    assert read(d / "painted.json") == painted
    run("layout", source, d / "original")
    run("layout", d / "painted.json", d / "painted")
    before, after = (rows(read(d / side / "layout.json")) for side in ("original", "painted"))
    before[key]["params"]["color"] = RED
    assert before == after
    previous = snapshot(work / "preview")

    for name, height in (("invalid", -1), ("reserve", 1.8)):
        save(work / "edit.json", {".": {"height": height}})
        failure = inspect(work, name, "invalid")
        if name == "reserve":
            assert all(s in failure["error"] for s in [parent, "2.91", "2.55"])
    save(work / "edit.json", {".": {"height": .49}})
    reject("focus-preview", work)
    assert snapshot(work / "preview") == previous
    assert source.read_bytes() == original
    source.unlink()
    missing = json.loads(run("focus-scope", work))
    assert missing["status"] == "unknown" and not missing["complete"] and missing["error"]
    reject("focus-retry", work, d / "missing")
    assert not source.exists() and not (d / "missing").exists()
    save(source, dict(json.loads(original), seed=123))
    stale = source.read_bytes()
    inspect(work, "stale", "stale")
    assert source.read_bytes() == stale
    source.write_bytes(original)
    layout = inspect(work, "layout", "expand", "--layout", "--all")
    assert layout["scope"] == parent
    save(work / "intent.json", {"goal": "只抬高灯柱"})
    new, changes = trial_lamp(work, parent, "raised")
    assert read(new / "intent.json") == read(work / "intent.json")

    review = d / "round"
    run("focus-review", new, review)
    run("focus-apply", review)
    result = review / "result.json"
    expected = read(source)
    expected["edits"][0]["params"]["height"] = .49
    assert read(result) == expected and source.read_bytes() == original
    run("build", result, d / "rebuilt")
    assert (review / "after/scene.obj").read_bytes() == (d / "rebuilt/scene.obj").read_bytes()
    assert read(review / "after/layout.json") == read(d / "rebuilt/layout.json")
    before, after = (rows(read(review / side / "layout.json")) for side in ("before", "after"))
    assert before.keys() == after.keys() and len(before) == 15
    assert {k for k in before if before[k] != after[k]} == set(changes)
    for suffix, field, ys in [("", "size", [1.43, 1.6]), ("/socket", "position", [.42, .59]),
                              ("/glass", "position", [.48, .65])]:
        path = parent + suffix
        values = [r[path][field] for r in (before, after)]
        assert changes[path]["values"][field] == values
        assert math.dist([v[1] for v in values], ys) < 1e-9
    assert snapshot(work / "preview") == previous
    print("OK  preserved height override, invalid and stale refused, four real changes, 11 identical records")


def avenue(d):
    # Keep park.json absent. Only the named zone and its recipe are needed.
    source, template, work = d / "avenue.json", d / "block.json", d / "zone"
    for path in (source, template):
        path.write_bytes((ROOT / "worlds" / path.name).read_bytes())
    old = source.read_bytes(), template.read_bytes()
    parent = "lights/mark1"
    key = parent + "/shaft"
    run("world-focus", source, "b02", key, work)
    new, changes = trial_lamp(work, parent, "rotated")
    review, result = d / "zone-review", d / "copy.json"
    run("focus-review", new, review, "--layout")
    run("focus-apply", review, result)
    expected = read(source)
    expected["zones"][2]["edits"] = [{"id": key, "asset": "forge/lathe@1.0.0", "params": {"height": .49}}]
    assert read(result) == expected and (source.read_bytes(), template.read_bytes()) == old
    before, after = (rows(read(review / side / "layout.json")) for side in ("before", "after"))
    assert before.keys() == after.keys() and {k for k in before if before[k] != after[k]} == set(changes)
    for zone, height in (("b00", .32), ("b02", .49)):
        row = json.loads(run("world-find", result, zone, "--id", key))["instance"]
        assert row["params"]["height"] == height
        if zone == "b02":
            assert math.dist(row["worldPosition"], [90, .14, 9.2]) < 1e-9
    print("OK  rotated zone, matching IDs in another zone and original template preserved")


def luggage(d):
    work = d / "case"
    run("focus", "examples/luggage.json", "pair/r0c1", work)
    save(work / "edit.json", {".": {"trim": [12, 32, 99]}})
    short = json.loads(run("focus-scope", work))
    full = inspect(work, "trim", "keep", "--all")
    assert short["changed"] == full["changed"] == 24
    assert short["omitted"] == 18 and len(short["changes"]) == 6
    review = json.loads(run("focus-review", work, d / "case-round", "--layout"))
    assert [c["id"] for c in full["changes"]] == review["impact"]["changed"]
    boss = next(e for e in review["impact"]["existingEdits"] if e["id"] == "pair/r0c1/boss")
    assert boss["before"] == boss["after"]
    print("OK  compact and detailed results agree with local review, retained buckle edit")


def run_all(folder):
    lamps(folder)
    avenue(folder)
    luggage(folder)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path, help="new directory for scope evidence")
    args = parser.parse_args()
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    if args.keep:
        args.keep.mkdir()
        run_all(args.keep)
    else:
        with TemporaryDirectory() as tmp:
            run_all(Path(tmp))
