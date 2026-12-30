"""Short author entry, original plan trace and paged cross-zone picks."""
import argparse
import json
from pathlib import Path
import subprocess
from shutil import copy2
from tempfile import TemporaryDirectory

from focus import CLI, ROOT, read, rows, run, save


def get(*args, **kwargs):
    return json.loads(run(*args, **kwargs))


def guide(d):
    here, empty = get("guide"), get("guide", cwd=d)
    assert Path(here["cwd"]).resolve() == ROOT.resolve()
    assert Path(empty["cwd"]).resolve() == d.resolve()
    assert here["kept"] and here["assets"] and here["compiled"] == empty["compiled"]
    assert not empty["sources"] and not empty["kept"] and not empty["assets"]
    assert "guide" in get("search", "海蓝坐垫", cwd=d)["hint"]
    assert get("guide", "examples/weave.json")["kind"] == "recipe"
    assert get("guide", "worlds/avenue.json")["kind"] == "world"
    data = get("world-plan", "--example")
    source = d / "plan.json"
    save(source, data)
    report = get("overview", source)
    assert get("check", source) == report
    assert report["kind"] == "plan" and not report["geometry"]
    assert report["next"] == get("guide", source)["next"]
    assert report["instances"] == 8
    run("locate", source, "post", error="world-plan")
    run("overview", source, "--draft", error="--draft")
    run("trace", source, "edges/mark2/not-there", error="error:")
    trace = get("trace", source, "edges/mark2")
    assert trace["leader"] == data["scene"][0] and trace["slot"]["zone"] == "east"
    assert trace["placement"]["follow"] == "lights" and not trace["geometry"]
    slots = get("slots", "--example")
    slots["zones"] = [dict(id="a", width=12, depth=10)]
    saves = d / "points.json"
    save(saves, slots)
    trace = get("trace", saves, "edge/b9")
    for key in ("leader", "placement"):
        step = trace[key]
        assert "slots" not in step and step["slotCount"] == 2
        assert step["slot"] == slots["scene"][0]["slots"][1]
    invalid = d / "invalid.json"
    save(invalid, dict(data, typo=True))
    for cmd in ("guide", "overview", "check"):
        run(cmd, invalid, error="typo")
    save(invalid, dict(data, zones=data["zones"][:1]))
    for cmd in ("guide", "overview", "check"):
        run(cmd, invalid, error="no zone")
    assert read(source) == data
    print("OK  project roots, plan vs world vs recipe, rule and slot provenance, rejected invalid plans")
    world = d / "planned"
    get(*report["next"][:2], world)
    return world / "world.json"


def pages(d):
    w, pick = "worlds/district/world.json", d / "ambiguous.json"
    query = ["locate", w, "招牌", "--limit", "3"]
    hits = []
    while True:
        result = get(*query, "--offset", str(len(hits)), "--save", pick)
        assert not result["geometry"] and result["matchedZones"] == 2
        assert len(result["hits"]) <= 3
        hits.extend((r["zone"], r["id"]) for r in result["hits"])
        assert len(hits) + result["remaining"] == result["total"]
        if not result["remaining"]:
            break
        assert result["nextOffset"] == len(hits)
    assert hits == [(z, row["id"]) for z in ("east0", "west0")
                    for row in get("locate", w, "招牌", "--zone", z)["hits"]]
    assert get(*query, "--offset", "20001")["status"] == "past-end"
    result = get("locate", w, "--id", hits[1][1], "--limit", "1", "--save", pick)
    assert result["status"] == "multiple" and result["total"] == 2 and not pick.exists()
    run(*query, "--offset", "-1", error="offset")
    run("locate", w, "--under", hits[1][1], error="--zone")
    labels = d / "labels.json"
    names = {"east0/" + hits[1][1]: "夜市入口"}
    for missing in ("east0/no-longer-here", "vanished-zone/sign"):
        save(labels, {"labels": dict(names, **{missing: "夜市入口"})})
        answer = get("locate", w, "夜市入口", "--labels", labels, "--save", pick)
        assert answer["staleCount"] == 1 and answer["status"] == "stale" and not pick.exists()
    save(labels, {"labels": names})
    assert get("locate", w, "夜市入口", "--labels", labels)["zone"] == "east0"
    print("OK  paged manifest order, same ID in two zones, stale names across zones, no accidental picks")


def edit(d, w):
    target, pick = "lights/mark2", d / "picked.json"
    original = w.read_bytes()
    west = w.parent / "zones/west.json"
    old = west.read_bytes()
    selected = get("locate", w, "--id", target, "--save", pick)
    assert selected["total"] == 1 and selected["zone"] == "east" and pick.is_file()
    assert "edits" not in selected and "edits" not in get("locate", w, "--zone", "east", "--id", target)
    assert get("locate", w, "--batch", "lights")["total"] == 4
    trial = ["try-edit", pick, '{"color":[28,99,9]}', d / "work"]
    changed = read(west)
    changed["scene"][0]["slots"][0]["key"] = "mark2"
    save(west, changed)
    assert get("locate", w, "--id", target)["total"] == 2
    run(*trial, error="stale")
    west.unlink()
    run("locate", w, "--id", target, error="west.json")
    assert get("locate", w, "--id", target, "--zone", "east")["total"] == 1
    west.write_bytes(old)
    assert get(*trial)["changed"] == 1
    get("focus-apply", d / "work")
    get("world-pack", w, d / "pack", "east")
    pack = d / "pack/pack-east.json"
    result = get("check-edit", d / "work", pack)
    assert result["changed"] == result["meshChanges"] == 1
    before, after = rows(read(pack)), rows(read(Path(result["pack"])))
    assert after.pop(target)["params"]["color"] == [28, 99, 9]
    assert before.pop(target)["params"]["color"] == [218, 36, 73]
    assert before == after and w.read_bytes() == original and west.read_bytes() == old
    save(d / "verification.json", result)
    print("OK  cross-zone picks rechecked, missing template rejected, one mesh changed, all siblings stable")


def single_edit(d):
    path, pick = d / "case.json", d / "case-pick"
    doc = get("show", "atelier:trunk@1", "--draft")
    save(path, doc)
    assert "edits" not in get("locate", path, "锁扣", "--limit", "1")
    result = get("locate", path, "锁扣中心", "--save", pick)
    assert read(pick)["hit"] == result["hits"][0] and "edits" not in read(pick)
    assert "edits" not in get("locate", path, "锁扣中心", "--brief", d / "detail.json")
    edit, = result["edits"]
    assert edit == get("find", path, "--id", "p1/boss")["edit"] and not edit["params"]
    edit["params"]["color"] = [28, 99, 9]
    save(path, dict(doc, edits=[edit]))
    before = get("build", path, d / "before")
    again = get("locate", path, "锁扣中心")
    assert again["edits"] == [edit] and "edits" in again["editHint"]
    again["edits"][0]["params"]["sides"] = 20
    save(path, dict(doc, edits=again["edits"]))
    after = get("build", path, d / "after")
    assert after["triangles"] > before["triangles"]
    old, new = (rows(read(d / key / "layout.json")) for key in ("before", "after"))
    old["p1/boss"]["params"]["sides"] = 20
    assert old == new and new["p1/boss"]["params"]["color"] == [28, 99, 9]
    print("OK  one recipe edit retained its color, changed mesh detail and preserved every sibling")


def short_entries(d):
    """Consume the returned argv directly in another project. Budget includes LF."""
    from field_test import large_source

    d.mkdir()
    lengths = {}

    def add_build_files(folder):
        for name in ("scene.obj", "layout.json"):
            (d / folder / name).touch()

    def short(kind, *path, cwd=d):
        raw = run("guide", "--short", *path, cwd=cwd)
        card = json.loads(raw)
        assert card["kind"] == kind and "currentInput" in card, card
        assert card["scope"] and card["unchecked"] and (ROOT / card["more"]).is_file()
        assert isinstance(card["next"], list) and all(isinstance(arg, str) for arg in card["next"])
        size = len(raw.encode("utf-8"))
        assert size <= 1024, (size, card)
        key = kind + "/" + card["status"]
        lengths[key] = max(lengths.get(key, 0), size)
        return card

    def follow(card, cwd=d, **inputs):
        assert set(card.get("provide", {})) == inputs.keys()
        args = [inputs.get(arg, arg) for arg in card["next"]]
        if args[0] == "python3":
            return json.loads(subprocess.check_output(args, cwd=cwd))
        return get(*args, cwd=cwd)

    start = short("project")
    assert not list(d.iterdir()) and start["currentInput"] is None
    assert follow(start, 关键词="挂接")["total"]
    assert "model" not in start and "plan" not in start
    save(d / "零件 a.json", get("mount", "--example", cwd=d))
    save(d / "land.json", get("land", "--example", cwd=d))
    assert follow(short("recipe", "零件 a.json"))["hits"]
    run("build", "零件 a.json", "模型 a", cwd=d)
    out = d / "模型 a"
    export = short("build", out.name)
    assert export["currentInput"] is None and "配方" in export["hint"]
    assert export["next"] == ["build", "模型 a/scene.obj", "NEW", "--preview"]
    assert list(export["provide"]) == ["NEW"]
    # A standalone install keeps the same actions and links to public docs.
    moved = d / "独立工具"
    moved.mkdir()
    exe = copy2(CLI, moved / "forge")
    (d / "NEW").mkdir()
    (d / "NEW/preview.png").touch()
    def exported():
        card = json.loads(subprocess.check_output([exe, "guide", "--short", out.name], cwd=d))
        assert card == dict(export, more="https://github.com/vivaciel/moon-asset-forge/blob/main/" + export["more"])
        result = subprocess.run([exe, *card["next"]], cwd=d, capture_output=True, text=True)
        assert result.returncode == 1
        return result.stdout
    assert "NEW/preview.png: already exists" in exported()
    def standalone(*args):
        return json.loads(subprocess.check_output([exe, *args], cwd=d))
    assert standalone("search", "--in", "画风")["total"] == 0
    lights = standalone("search", "--in", "渲染")
    assert lights == get("search", "--in", "渲染", cwd=ROOT)
    for light in lights["hits"]:
        card = standalone(*light["next"])
        assert card["effect"] == get(*light["next"], cwd=ROOT)["effect"]
    (d / "render").mkdir()
    assert not standalone("search", "--in", "渲染")["hits"]
    bad = subprocess.run([exe, "build", out.name, "blocked", "--render", "ink@1"], cwd=d, capture_output=True)
    assert bad.returncode and b"missing profile" in bad.stdout
    (d / "render").rmdir()
    copy2(ROOT / "moon.mod", moved)
    (moved / "scripts").mkdir()
    copy2(ROOT / "scripts/preview.py", moved / "scripts")
    assert "NEW/preview.png: already exists" in exported()
    # Recognition is metadata-only. Either missing half must fail.
    for name in ("scene.obj", "layout.json"):
        (out / name).unlink()
        run("guide", "--short", out, cwd=d, error="directory")
        (out / name).write_bytes(b"\xff")
    assert short("build", out.name) == export
    for name in ("input.json", "style.json", "result.json"):
        save(out / name, {})
    save(out / "report.json", {"info": {"kind": "style"}})
    short("styled-recipe", out.name)
    (out / "style.json").unlink()
    run("guide", "--short", out, cwd=d, error="incomplete style")
    # Oversized argv must stay usable, not be truncated to meet a fixture cap.
    long_name = "./" * 260 + "零件 a.json"
    long_card = get("guide", "--short", long_name, cwd=d)
    assert long_card["currentInput"] == long_name and long_card["unchecked"]
    assert long_name in long_card["next"] and follow(long_card)["hits"]
    assert follow(short("plan", "land.json"))["ok"]
    assert follow(short("recipe", "examples/weave.json", cwd=ROOT), cwd=ROOT)["total"] == 18
    world = short("world", "worlds/avenue.json", cwd=ROOT)
    assert follow(world, cwd=ROOT)["zone"] == "b00"

    # A valid plan and inputs deliberately impossible to lay out or discover.
    big = large_source()
    save(d / "large.json", big)
    assert short("plan", "large.json")["currentInput"] == "large.json"
    big["scene"][0]["rule"] = "missing/rule@1"
    save(d / "large.json", big)
    run("guide", "large.json", cwd=d, error="missing/rule")
    short("plan", "large.json")
    (d / "project").mkdir()
    broken = d / "project/broken.json"
    broken.write_text("{")
    run("guide", cwd=d, error="broken.json")
    short("project")
    short("recipe", "零件 a.json")
    short("plan", "large.json")
    broken.unlink()
    save(d / "large.json", large_source())
    save(d / "mixed.json", dict(big, zones=read(ROOT / "worlds/avenue.json")["zones"]))
    run("guide", "--short", "mixed.json", cwd=d, error="mixed")
    run("guide", "--short", "unknown", cwd=d, error="missing")
    run("guide", "--short", "project", cwd=d, error="directory")

    run("focus", "零件 a.json", "spine", "focus", cwd=d)
    assert follow(short("trial", "focus"))["pack"]
    run("pack", "零件 a.json", "pack", cwd=d)
    run("locate", "零件 a.json", "--id", "fin", "--save", "pick", cwd=d)
    run("try-edit", "pick", '{"color":[28,99,9]}', "work", cwd=d)
    add_build_files("work")
    trial = short("trial", "work")
    assert trial["currentInput"] == "零件 a.json"
    approved = follow(trial, ORIGINAL_PACK="pack/pack.json", NEW="adopted")
    assert approved["ok"] and approved["complete"] and approved["record"]
    add_build_files("adopted")
    card = short("record", "adopted")
    entries = ("adopted", approved["record"], approved["copy"])
    assert all(short("record", path) == card for path in entries)
    report = read(d / approved["report"])
    for key, value in [("ok", False), ("recordDigest", "bad"), ("copy", "unrelated.json"),
                       ("verification", {"ok": False}), ("complete", False)]:
        save(d / approved["report"], {**report, key: value})
        for path in entries:
            run("guide", "--short", path, cwd=d, error="inconsistent adoption report")
    save(d / approved["report"], report)
    assert card["currentInput"] == approved["copy"] != trial["currentInput"]
    assert follow(card, NEXT_INPUT="零件 a.json", NEW="replay")["complete"]
    record = read(d / approved["record"])
    save(d / "work/record.json", record)
    run("guide", "--short", "work", cwd=d, error="ambiguous")
    (d / "work/record.json").unlink()
    save(d / "bad.json", dict(record, rounds=[]))
    run("guide", "--short", "bad.json", cwd=d, error="incomplete")
    save(d / "bad.json", dict(record, currentInput="零件 a.json"))
    run("guide", "--short", "bad.json", cwd=d, error="damaged")
    clean = d / "elsewhere"
    clean.mkdir()
    save(clean / "record.json", record)
    elsewhere = short("record", "record.json", cwd=clean)
    assert elsewhere["currentInput"] is None
    assert follow(elsewhere, cwd=clean, NEXT_INPUT="../零件 a.json", NEW="restored")["complete"]
    # A matching relative name alone cannot certify a copy.
    (clean / "adopted").mkdir()
    save(clean / approved["copy"], {})
    assert "input contents" in short("record", "record.json", cwd=clean)["unchecked"]
    copy = d / approved["copy"]
    original_copy = copy.read_bytes()
    copy.unlink()
    portable = short("record", "adopted")
    assert portable["currentInput"] is None and portable["status"] == "record-only"
    (d / approved["record"]).unlink()
    run("guide", "--short", "adopted", cwd=d, error="directory")
    copy.write_bytes(original_copy)
    save(d / approved["record"], record)

    save(d / "plain.json", get("world-plan", "--example"))
    assert follow(short("plan", "plain.json"))["ok"]
    run("world-plan", "plain.json", "manual", cwd=d)
    (d / "manual/plan.json").unlink()
    run("locate", "manual/world.json", "--zone", "east", "--id", "lights/mark2",
        "--save", "manual-pick", cwd=d)
    run("try-edit", "manual-pick", '{"color":[28,99,9]}', "manual-work", cwd=d)
    hand = short("trial", "manual-work")
    assert hand["next"][0] == "focus-apply"
    assert follow(hand)["copy"] == "manual/world.focus.json"
    atlas = ["python3", ROOT / "scripts/atlas.py"]
    subprocess.check_output([*atlas, "index", "plain.json", "base"], cwd=d)
    add_build_files("base")
    index = short("atlas", "base")
    assert index["status"] == "index" and follow(index)["read"]["zonesRead"] == 0
    subprocess.check_output([*atlas, "edit", "base", "draft", "--id", "lights/mark2",
                             "--params", '{"color":[28,99,9]}'], cwd=d)
    draft = short("atlas", "draft")
    assert draft["status"] == "draft"
    assert short("atlas", "draft/world.json") == short("atlas", "draft/plan.json") == draft
    checked = follow(draft, NEW="verified")
    assert checked["complete"] and checked["ok"]
    journal = short("record", "verified")
    assert journal["currentInput"] == checked["plan"] != checked["copy"]
    for key in ("record", "plan", "copy"):
        assert short("record", checked[key]) == journal
    assert follow(journal, NEXT_INPUT="plain.json", NEW="replayed")["complete"]
    full_record = (d / checked["record"]).read_bytes()
    (d / checked["record"]).unlink()
    for key in ("plan", "copy"):
        run("guide", "--short", checked[key], cwd=d, error="missing record")
    (d / checked["record"]).write_bytes(full_record)
    draft_file = d / "draft/atlas/draft"
    saved_draft = draft_file.read_bytes()
    draft_file.unlink()
    run("guide", "--short", "draft", cwd=d, error="overview")
    draft_file.write_bytes(saved_draft)
    # A damaged shard is outside the overview's scope. Its covered metadata isn't.
    shard, summary = d / "base/atlas/zone-east", d / "base/atlas/overview"
    saved_shard, saved_summary = shard.read_bytes(), summary.read_bytes()
    shard.write_bytes(b"{")
    assert short("atlas", "base") == index
    summary.write_bytes(b"{}")
    run("guide", "--short", "base", cwd=d, error="overview")
    shard.write_bytes(saved_shard)
    summary.write_bytes(saved_summary)
    print("OK  short guide UTF-8 bytes, max per kind/status", lengths)


def verify(d):
    short_entries(d / "short")
    single_edit(d)
    w = guide(d)
    pages(d)
    edit(d, w)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    if args.keep:
        args.keep.mkdir()
        verify(args.keep.resolve())
    else:
        with TemporaryDirectory() as tmp:
            verify(Path(tmp))
