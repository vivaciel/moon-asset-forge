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


def check_pack(directory, *style):
    # Rebuild from the editable copy, independently of the transfer report.
    rebuilt = directory.parent / (directory.name + "-rebuilt")
    run("pack", directory / "result.json", rebuilt, *style)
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


def appearance(d):
    file, style = ROOT / "examples/luggage.json", ROOT / "worlds/lacquer.json"
    old = file.read_bytes(), style.read_bytes()
    base, output, intent = d / "trunks", d / "boxes", d / "case.json"
    origin, target = "pair/r0c1", "pair/r0c0"
    run("pack", file, base, style)
    before = rows(read(base / "pack.json"))
    run("take", pick(file, origin, d / "trunk.json"), intent, "--look")

    def attempt(directory, bindings, *args):
        return json.loads(run("reuse", intent, directory, "--style", bindings, *args, "--ids", target))

    report = attempt(output, style)
    counts(report, 1, 0, 0, 0)
    row = report["targets"][0]
    assert row["exact"] and row["before"]["material"] == 1 and row["before"]["mesh"] == 3
    assert set(row["edit"]) == {".", "boss"}  # lid and body follow, not pinned
    new_style = output / "style.json"
    expected = read(style)
    expected["paths"][target + "/boss"] = {"material": "jade"}
    assert read(new_style) == expected
    after = check_pack(output, new_style)
    unchanged(before, after, {target + suffix for suffix in ("", "/boss", "/lid", "/body")})
    assert after[target + "/boss"]["material"] == "jade"
    for k, node in before.items():
        if k == origin or k.startswith(origin + "/"):
            other = after[target + k[len(origin):]]
            if k != origin:
                for field in ("position", "rotation", "scale", "material"):
                    assert node[field] == other[field]
                mesh = "meshes/" + node["mesh"] + ".json"
                assert (base / mesh).read_bytes() == (output / "meshes" / (other["mesh"] + ".json")).read_bytes()
    copy = output / "result.json"
    counts(attempt(d / "matched", new_style, "--file", copy), 0, 1, 0, 0)
    # Using the old style on the candidate leaves just one path difference.
    only = d / "only-style"
    counts(attempt(only, style, "--file", copy), 1, 0, 0, 0)
    assert read(only / "result.json") == read(copy) and read(only / "style.json") == expected
    alt = d / "bad-style.json"
    for name, binding, tally in [
        ("external", {"external": "case/model", "version": "1"}, (0, 0, 0, 1)),
        ("protect", {"material": "paint"}, (0, 0, 1, 0)),
    ]:
        data = read(style)
        data["paths"][target if name == "external" else target + "/boss"] = binding
        save(alt, data)
        failed = attempt(d / name, alt)
        counts(failed, *tally)
        assert "exact" not in failed["targets"][0] and not (d / name / "result.json").exists()
    data = read(style)
    del data["materials"]["jade"]
    save(alt, data)
    reject("reuse", intent, d / "missing", "--style", alt, "--ids", target)
    assert (file.read_bytes(), style.read_bytes()) == old
    print("OK  luggage: actual local meshes, poses, preserved placement, one jade path and no false external match")


def different_seed(d):
    file, template = ROOT / "examples/vegetation.json", d / "grass.json"
    run("take", pick(file, "lawn/p0", d / "tuft.json"), template, "--look")
    report = json.loads(run("reuse", template, d / "random", "--ids", "lawn/p1"))
    counts(report, 0, 0, 1, 0)
    row = report["targets"][0]
    assert row["before"]["params"] == 0 and row["before"]["mesh"] == 1 and "seed" in row["reason"]
    assert "exact" not in row
    print("OK  grass: same params, different seed and actual prototype; no claim of a match")


def grass_set(d):
    original = ROOT / "examples/vegetation.json"
    raw = original.read_bytes()
    work, intent, group = d / "leaf", d / "leaf.json", d / "set.json"
    source = "lawn/p0"
    color = [98, 151, 71]
    run("try-edit", pick(original, source, d / "first.json"), json.dumps({"color": color}), work)
    run("focus-apply", work)
    file = d / "meadow.json"
    file.write_bytes((work / "result.json").read_bytes())
    run("take", pick(file, source, d / "sample.json"), intent)
    pristine = snapshot(work)
    run("pack", file, d / "meadow")
    before = rows(read(d / "meadow/pack.json"))
    # Compare the two routes from the same adopted source and saved intent.
    pages = [run("locate", file, "草", "--limit", "100", "--offset", str(i)) for i in (0, 100)]
    ids = [r["id"] for page in pages for r in json.loads(page)["hits"]]
    assert len(ids) == 155 and len(set(ids)) == 155
    targets = [key for key in ids if key != source]
    wide = run("reuse", intent, d / "listed", "--ids", *targets)
    compact = run("locate", file, "草", "--limit", "2", "--save-set", group)
    hit = json.loads(compact)
    assert hit["total"] == 155 and hit["remaining"] == 153 and hit["editedNodes"] == 1
    assert hit["selectedNodes"] == 155 and hit["editExamples"] == [{"id": source, "fields": ["color"]}]
    record = read(group)
    assert record["ids"] == ids and "members" not in hit
    assert record["format"] == 2 and len(record["sha256"]) == 64 and "layout" not in record
    checked = json.loads(run("locate", file, "--check-set", group))
    assert checked["total"] == len(ids) and not checked["geometry"]
    output = d / "field"
    text = run("reuse", intent, output, "--set", group)
    result = json.loads(text)
    counts(result, 154, 0, 0, 0)
    assert result["sourceSkipped"] and result["requested"] == 154
    assert len(result["targets"]) + result["omitted"] == 154
    assert len(result["impact"]["changes"]) + result["impact"]["omitted"] == 154
    assert [r["id"] for r in read(output / "report.json")["targets"]] == targets
    after = check_pack(output)
    unchanged(before, after, set(targets))
    for k in targets:
        assert after[k]["params"] == {**before[k]["params"], "color": color}
    meshes = read(output / "pack.json")["meshes"]
    for path in ["result.json", "pack.json", *meshes.values()]:
        assert (output / path).read_bytes() == (d / "listed" / path).read_bytes()
    metrics = dict(pages=len("".join(pages).encode()), ids=len(" ".join(targets).encode()),
                   explicit=len(wide.encode()), locate=len(compact.encode()), reuse=len(text.encode()),
                   setBytes=group.stat().st_size, meshes=len(meshes))
    save(d / "grass-cost.json", dict(metrics=metrics, query=hit, result=result))
    print("OK  grass: 154 edits, source and 3 trees stable, byte-identical routes", metrics)
    blocked = d / "blocked"
    run("locate", file, "草", "--limit", "1", "--save", blocked)
    assert not blocked.exists()
    reject("locate", file, "草", "--offset", "1", "--save-set", blocked)
    reject("locate", file, "草", "--save", blocked, "--save-set", blocked)
    reject("locate", file, "--check-set", group, "--save-set", blocked)
    save(d / "bad-hash.json", dict(record, sha256="0" * 64))
    reject("reuse", intent, blocked, "--set", d / "bad-hash.json")
    tampered = read(group)
    tampered["ids"].pop()
    save(d / "partial.json", tampered)
    reject("reuse", intent, blocked, "--set", d / "partial.json")
    # An unrelated change does not invalidate the single source pick. It
    # must invalidate the set even when every member ID still exists.
    old = file.read_bytes()
    doc = read(file)
    doc["edits"].append({"id": targets[-1], "asset": "grass", "params": {"color": [1, 2, 3]}})
    save(file, doc)
    run("reuse", intent, blocked, "--set", group, error="stale")
    assert not blocked.exists()
    fresh = d / "fresh.json"
    run("locate", file, "草", "--limit", "1", "--save-set", fresh)
    mixed = json.loads(run("reuse", intent, d / "mixed", "--set", fresh))
    counts(mixed, 153, 0, 1, 0)
    assert mixed["targets"][0]["id"] == targets[-1]
    assert rows(read(d / "mixed/pack.json"))[targets[-1]]["params"]["color"] == [1, 2, 3]
    file.write_bytes(old)
    assert snapshot(work) == pristine and original.read_bytes() == raw


def verify(d):
    cafe(d)
    lamp(d)
    repeated(d)
    appearance(d)
    different_seed(d)
    grass_set(d)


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
