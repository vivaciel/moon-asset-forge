"""Exercise sparse edit reuse with mixed targets and a driven SDK assembly."""
import argparse
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save, unchanged
from scope_test import reject, snapshot


def pick(file, key, path):
    result = json.loads(run("locate", file, "--id", key, "--save", path))
    assert result["status"] == "unique" and result["hits"][0]["id"] == key
    return path


def check_pack(directory):
    # Rebuild from the editable copy, independently of the transfer report.
    rebuilt = directory.parent / (directory.name + "-rebuilt")
    run("pack", directory / "result.json", rebuilt)
    manifest = read(directory / "pack.json")
    assert manifest == read(rebuilt / "pack.json")
    for mesh in manifest["meshes"].values():
        assert (directory / mesh).read_bytes() == (rebuilt / mesh).read_bytes()
    return rows(manifest)


def counts(report, *expected):
    assert tuple(report[k] for k in ("applied", "same", "conflicts", "unchecked")) == expected, report


def cafe(d):
    doc = read(ROOT / "examples/cafe.json")
    source, template, output = d / "cafe.json", d / "blue.json", d / "chairs"
    origin = "tables/r0c0/left"
    targets = ["tables/r0c0/right", "tables/r1c1/right", "tables/r0c1/left", "tables/r1c0/left"]
    color = {"color": [24, 105, 166]}
    for chair, patch in [(origin, color), (targets[2], color), (targets[0], {"segments": 3})]:
        doc["edits"].append({"id": chair + "/seat", "asset": "cafe:cushion@1", "params": patch})
    save(source, doc)
    old = source.read_bytes()
    run("pack", source, d / "original")
    before = rows(read(d / "original/pack.json"))
    selected = pick(source, origin, d / "source.json")
    save(source, dict(doc, seed=42))
    reject("take", selected, template)
    assert not template.exists()
    source.write_bytes(old)
    summary = json.loads(run("take", selected, template))
    assert not summary["rootEdited"] and summary["descendantEdits"] == 1
    assert summary["mode"] == "overrides" and summary["edit"] == {"seat": color}
    intent = template.read_bytes()
    report = json.loads(run("reuse", template, output, "--ids", *targets))
    counts(report, 2, 1, 1, 0)
    after = check_pack(output)
    unchanged(before, after, {target + "/seat" for target in targets[:2]})
    for target in targets[:2]:
        key = target + "/seat"
        assert after[key]["params"] == {**before[key]["params"], **color}
    assert after[targets[3] + "/seat"]["params"]["color"] == [254, 177, 49]
    assert source.read_bytes() == old and template.read_bytes() == intent
    saved = snapshot(output)
    reject("reuse", template, output, "--ids", *targets)
    repeat = d / "repeat"
    report = json.loads(run("reuse", template, repeat, "--file", output / "result.json", "--ids", *targets))
    counts(report, 0, 3, 1, 0)
    assert not (repeat / "result.json").exists() and snapshot(output) == saved
    # Never widen the saved intent or apply duplicate/overlapping selections.
    edited = read(template)
    edited["edit"]["seat"]["color"] = [0, 256, 50]
    invalid = d / "invalid.json"
    save(invalid, edited)
    reject("reuse", invalid, d / "invalid", "--ids", targets[0])
    counts(json.loads(run("reuse", template, d / "mismatch", "--ids", "rear")), 0, 0, 1, 0)
    assert not (d / "mismatch/result.json").exists()
    assert not (d / "invalid/result.json").exists()
    edited = read(template)
    edited["edit"]["pad"] = color
    save(invalid, edited)
    reject("reuse", invalid, d / "outside", "--ids", targets[0])
    for key in ["tables/r4c0", origin, targets[0], targets[0] + "/seat"]:
        reject("reuse", template, d / "bad", "--ids", targets[0], key)
    assert not (d / "bad/result.json").exists()
    print("OK  cafe: two applied, one same, one protected; repeat no-op, rotated targets and other fields intact")


def lamp(d):
    doc = read(ROOT / "examples/lamp-row.json")
    doc["edits"][0]["params"]["color"] = [9, 83, 26]
    original, work = d / "lamps.json", d / "work"
    save(original, doc)
    origin, target = "row/r0c1", "row/r0c0"
    shaft = pick(original, origin + "/shaft", d / "shaft.json")
    patch = {"height": .49}
    run("try-edit", shaft, json.dumps(patch), work)
    run("focus-apply", work)
    run("pack", original, d / "lamps-before")
    run("check-edit", work, d / "lamps-before/pack.json")
    adopted = work / "result.json"
    source = pick(adopted, origin, d / "post.json")
    dest = pick(adopted, target, d / "other.json")
    template, output = d / "height.json", d / "applied"
    take = ["take", source, template, "--work", work]
    # A work folder can be edited again after check-edit.
    edit = work / "edit.json"
    raw = edit.read_bytes()
    for value in (-1, .47):
        save(edit, {"shaft": {"height": value}})
        reject(*take)
        assert not template.exists()
    edit.write_bytes(raw)
    pristine = snapshot(work)
    summary = json.loads(run(*take))
    assert summary["mode"] == "round" and summary["edit"] == {"shaft": patch}
    fake = read(dest)
    fake["hit"]["asset"] = "wrong"
    save(d / "wrong.json", fake)
    reject("reuse", template, output, "--to", d / "wrong.json")
    assert not (output / "result.json").exists()
    counts(json.loads(run("reuse", template, output, "--to", dest)), 1, 0, 0, 0)
    changes = read(output / "result.json")["edits"]
    assert changes == read(adopted)["edits"] + [
        {"id": target + "/shaft", "asset": "forge/lathe@1.0.0", "params": patch}]
    before = rows(read(work / "verified/pack.json"))
    after = check_pack(output)
    assert before.keys() == after.keys()
    assert {k for k in before if before[k] != after[k]} == {
        target + suffix for suffix in ("", "/shaft", "/glass", "/socket")}
    for k in before:
        assert before[k]["seed"] == after[k]["seed"]
    assert after[target + "/shaft"]["params"] == {**before[target + "/shaft"]["params"], **patch}
    assert pristine == snapshot(work) and read(original) == doc
    print("OK  lamp: one direct field, three followers; rejected invalid, stale and mismatched records")


def repeated(d):
    doc = read(ROOT / "examples/courtyard.json")
    source, intent, output = d / "yard.json", d / "brick.json", d / "batch"
    origin = "front/r0c0"
    doc["edits"].append({"id": origin + "/a", "asset": "blue", "params": {"color": [255, 90, 80]}})
    save(source, doc)
    run("pack", source, d / "yard")
    before = rows(read(d / "yard/pack.json"))
    targets = [k for k, r in before.items() if r["asset"] == "pair" and k != origin]
    assert len(targets) == 94
    run("take", pick(source, origin, d / "pair.json"), intent)
    # Adjust one saved field once for the whole batch, leaving all seeds intact.
    edit = read(intent)
    color = [66, 126, 189]
    edit["edit"]["a"]["color"] = color
    save(intent, edit)
    report = json.loads(run("reuse", intent, output, "--ids", *targets))
    counts(report, len(targets), 0, 0, 0)
    assert len(report["targets"]) + report["omitted"] == len(targets)
    assert {t["id"] for t in read(output / "report.json")["targets"]} == set(targets)
    after = check_pack(output)
    changed = {target + "/a" for target in targets}
    unchanged(before, after, changed)
    assert all(after[k]["params"] == {**before[k]["params"], "color": color} for k in changed)
    assert len({after[k]["mesh"] for k in changed}) > 1
    print("OK  courtyard: 94 rotated and seeded pairs, one field per target, distinct actual prototypes")


def verify(d):
    cafe(d)
    lamp(d)
    repeated(d)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    if args.keep:
        args.keep.mkdir()
        verify(args.keep)
    else:
        with TemporaryDirectory() as tmp:
            verify(Path(tmp))
