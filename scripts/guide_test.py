"""Short author entry, original plan trace and paged cross-zone picks."""
import argparse
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save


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


def verify(d):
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
