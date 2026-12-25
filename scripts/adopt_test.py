"""Compare one-off borrowing with a kept layout default and a single exception."""
import argparse
import json
import shutil
from collections import Counter
from pathlib import Path
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save, unchanged

KEY = "sea-seat@1"
RED, BLUE, YELLOW = (223, 74, 48), (24, 105, 166), (224, 173, 51)


def color(r):
    return tuple(r["params"]["color"])


def seats(table):
    return Counter(color(r) for k, r in table.items() if k.startswith("chairs/") and k.endswith("/seat"))


def exercise(d):
    def call(*args, **kwargs):
        return run(*args, cwd=d, **kwargs)

    def trial(name, data, length):
        path = d / (name + ".json")
        data = dict(data, spaces=[dict(id="bank", points=[[0, 0, 0], [length, 0, 0]])])
        save(path, data)
        call("pack", path, name)
        call("build", path, name + "-obj")
        result = rows(read(d / name / "pack.json"))
        assert all(color(v) == RED for k, v in result.items() if k.endswith("/pad"))
        assert color(result["stay/seat"]) == RED
        return result

    def refused(name, source, error, key=KEY, rule="chairs", flags=()):
        msg = call("adopt", key, source, name, "--rule", rule, *flags, error=error)
        assert not (d / name).exists()
        (d / (name + ".log")).write_text(msg)

    for item in ("shelf/sea-seat@1.json", "project/cafe.json", "project/atelier.json"):
        (d / item).parent.mkdir(exist_ok=True)
        shutil.copyfile(ROOT / item, d / item)
    source = d / "shelf/sea-seat@1.json"
    original = source.read_bytes()
    doc = dict(format=1, seed=42, assets=[dict(id="chair", ref="cafe:coralChair@1")],
               scene=[dict(id="chairs", asset="chair", space="bank", rule="studio/along@1",
                           params=dict(start=.5, spacing=1)),
                      dict(id="stay", asset="chair", position=[1, 0, 2])])
    before = trial("base", doc, 12)
    assert seats(before) == {RED: 12}
    initial = read(d / "base.json")
    call("locate", "base.json", "--batch", "chairs", "--limit", "1", "--save-set", "all.json")
    call("borrow", KEY, "base.json", "once", "--set", "all.json")
    once = read(d / "once/result.json")
    assert len(once["edits"]) == 12
    call("build", "once/result.json", "once-obj")
    grown_once = trial("once16", once, 16)
    assert seats(grown_once) == {BLUE: 12, RED: 4}
    cmd = ["adopt", KEY, "base.json", "adopt", "--rule", "chairs"]
    report = json.loads(call(*cmd))
    assert report["placements"] == 12 and report["instanceEdits"] == 0
    assert report["impact"]["meshChanges"] == 12
    assert read(d / "base.json") == initial and source.read_bytes() == original
    adopted = read(d / "adopt/result.json")
    assert not adopted.get("edits") and adopted["scene"][1] == doc["scene"][1]
    call("build", "adopt/result.json", "adopt-obj")
    assert (d / "once-obj/scene.obj").read_bytes() == (d / "adopt-obj/scene.obj").read_bytes()
    blue = rows(read(d / "adopt/pack.json"))
    assert seats(blue) == {BLUE: 12}
    for k, v in rows(read(d / "once/pack.json")).items():
        if k.startswith("chairs/") and v["parent"] is None:
            v["asset"] = report["asset"]
        assert v == blue[k]
    target = "chairs/mark2/seat"
    found = json.loads(call("locate", "adopt/result.json", "--id", target, "--save", "seat.json"))["hits"][0]
    assert not found["edited"] and tuple(found["childDefaults"][0]["params"]["color"]) == BLUE
    call("try-edit", "seat.json", json.dumps({"color": YELLOW}), "yellow")
    call("focus-apply", "yellow")
    checked = json.loads(call("check-edit", "yellow", "adopt/pack.json"))
    assert checked["changed"] == 1 and checked["unchanged"] == 155
    short = rows(read(d / "yellow/verified/pack.json"))
    unchanged(blue, short, {target})
    yellow = read(d / "yellow/result.json")
    assert len(yellow["edits"]) == 1
    # A recipe child must remain independently capturable, even with an
    # ancestor default. Compare each standalone result with its exact mesh.
    for key, path, table, expected in [
        ("plain", "chairs/mark3/seat", before, RED),
        ("blue", "chairs/mark3/seat", short, BLUE),
        ("yellow", target, short, YELLOW),
        ("pad", "chairs/mark3/pad", short, RED),
    ]:
        pick = key + "-pick.json"
        file = "base.json" if key == "plain" else "yellow/result.json"
        call("locate", file, "--id", path, "--save", pick)
        call("keep", pick, key + "@1")
        call("place", key + "@1", "-", key + "-item")
        item = rows(read(d / (key + "-item/pack.json")))
        assert len(item) == 1 and color(item["item"]) == expected
        assert item["item"]["mesh"] == table[path]["mesh"]
    print("OK  standalone capture of original, inherited, exception and unaffected sibling")
    long = trial("extended", yellow, 16)
    assert all(long[k] == v for k, v in short.items()) and seats(long) == {BLUE: 15, YELLOW: 1}
    assert all(len(read(d / "extended" / file)["indices"]) for file in read(d / "extended/pack.json")["meshes"].values())
    # The exception can also precede adoption. Only this rule changes.
    save(d / "prior.json", dict(initial, edits=yellow["edits"]))
    call("adopt", KEY, "prior.json", "prior", "--rule", "chairs")
    assert rows(read(d / "prior/pack.json")) == short
    save(d / "short.json", dict(yellow, spaces=[dict(id="bank", points=[[0, 0, 0], [2, 0, 0]])]))
    call("check", "short.json", error="stale target")
    refused("no-version", "base.json", "missing kept version", key="sea-seat@99")
    refused("not-rule", "base.json", "top-level rule", rule="stay")
    save(d / "small.json", dict(initial, spaces=[dict(id="bank", points=[[0, 0, 0], [.1, 0, 0]])]))
    refused("empty", "small.json", "no units fit")
    wrong = read(d / "adopt/result.json")
    root = next(a for a in wrong["assets"] if a["id"] == report["asset"])
    root["childDefaults"]["seat"]["params"]["color"] = RED
    save(d / "collision.json", wrong)
    refused("collision", "collision.json", "different local definition")
    root["childDefaults"]["ghost"] = root["childDefaults"].pop("seat")
    save(d / "stale.json", wrong)
    call("check", "stale.json", error="stale child default")
    damaged = read(source)
    damaged["recipe"]["edits"][0]["params"]["color"] = RED
    save(source, damaged)
    refused("invalid-proof", "base.json", "kept output changed")
    source.write_bytes(original)
    frozen = json.loads(call("freeze", "extended.json"))
    save(d / "frozen.json", frozen)
    with TemporaryDirectory() as clean:
        run("pack", d / "frozen.json", d / "reloaded", cwd=clean)
    assert read(d / "extended/pack.json") == read(d / "reloaded/pack.json")
    print("OK  12→16, once 12 blue + 4 red, adopted 15 blue + 1 yellow, 156 stable rows, identical 12-seat OBJ")
    print("OK  before/after exception, stale targets, empty rule, name conflict, proof and frozen replay")
    # SDK component with both a root and a child edit. Slot bindings can
    # repeat, an absolute style for a single child cannot.
    luggage = read(ROOT / "examples/luggage.json")
    save(d / "source.json", luggage)
    style = read(ROOT / "worlds/lacquer.json")
    save(d / "paths.json", style)
    style.pop("paths")
    save(d / "slots.json", style)
    call("locate", "source.json", "--id", "pair/r0c1", "--save", "case.json")
    call("keep", "case.json", "cargo@1", "--style", "paths.json")
    call("keep", "case.json", "cargo@2", "--style", "slots.json")
    luggage.pop("edits")
    save(d / "plain.json", luggage)
    refused("paths", "plain.json", "material", "cargo@1", "pair", ["--style", "paths.json"])
    refused("lost", "plain.json", "material", "cargo@2", "pair")
    # A conflicting root override would shadow the kept version on every new slot.
    save(d / "shadow.json", dict(luggage, scene=[dict(luggage["scene"][0], override={"color": RED})]))
    refused("shadow", "shadow.json", "conflicting placement override", "cargo@2", "pair", ["--style", "slots.json"])
    call("adopt", "cargo@2", "plain.json", "cargo", "--rule", "pair", "--style", "slots.json")
    call("pack", "source.json", "ref", "slots.json")
    ref = rows(read(d / "ref/pack.json"))
    cargo = read(d / "cargo/result.json")
    assert not cargo.get("edits") and read(d / "cargo/style.json") == style
    cargo["scene"][0]["width"] = 4
    save(d / "wider.json", cargo)
    call("pack", "wider.json", "wide", "cargo/style.json")
    wide = rows(read(d / "wide/pack.json"))
    call("locate", "wider.json", "--id", "pair/r0c2/boss", "--material", wide["pair/r0c2/boss"]["material"],
         "--style", "cargo/style.json", "--save", "boss.json")
    call("keep", "boss.json", "internal@1", "--style", "cargo/style.json")
    call("place", "internal@1", "-", "clasp")
    clasp, = read(d / "clasp/pack.json")["instances"]
    for field in ("params", "mesh", "material"):
        assert clasp[field] == wide["pair/r0c2/boss"][field]
    call("try-edit", "boss.json", '{"sides":16}', "brass")
    call("focus-apply", "brass")
    call("check-edit", "brass", "wide/pack.json", "cargo/style.json")
    assert len(wide) > len(ref)
    polished = rows(read(d / "brass/verified/pack.json"))
    unchanged(wide, polished, {"pair/r0c2/boss"})
    assert polished["pair/r0c2/boss"]["material"] == wide["pair/r0c2/boss"]["material"]
    for k, r in wide.items():
        other = ref["pair/r0c1" + k[len("pair/r0c0"):]]
        for field in ("params", "mesh", "material"):
            assert r.get(field) == other.get(field), (k, field)
    print("OK  SDK root + child edits and effective materials repeated over", len(wide) // 33, "cases, path-only style refused")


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
