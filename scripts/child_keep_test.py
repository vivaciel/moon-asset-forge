"""Take just a verified SDK child to a blank project and a global plan."""
import argparse
import json
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save, unchanged
from handoff_test import contents, FILE, STYLE, SOURCE

CLASP = SOURCE + "/boss"
LATHE = "forge/lathe@1.0.0"
KEY = "ornament@1"


def mesh(pack, key):
    data = read(pack)
    return (pack.parent / data["meshes"][rows(data)[key]["mesh"]]).read_bytes()


def author(d):
    a = d / "author"
    for path in [FILE, STYLE, "project/atelier.json"]:
        (a / path).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / path, a / path)
    initial = contents(a)
    cmd = lambda *args: json.loads(run(*args, cwd=a))
    cmd("pack", FILE, "before", STYLE)
    cmd("locate", FILE, "--id", CLASP, "--save", "before.pick")
    cmd("try-edit", "before.pick", '{"sides":48}', "polish")
    cmd("focus-apply", "polish")
    verified = cmd("check-edit", "polish", "before/pack.json", STYLE)
    assert verified["changed"] == verified["meshChanges"] == 1 and verified["unchanged"] == 65
    current = a / verified["pack"]
    actual = rows(read(current))[CLASP]
    cmd("locate", "polish/result.json", "--id", CLASP, "--save", "pick")
    cmd("take", "pick", "intent", "--work", "polish")
    info = cmd("keep", "intent", KEY, "--style", STYLE, "--about", '{"purpose":"玉扣","tags":["扣面"]}')
    assert info["nodes"] == 1 and info["requires"] == [LATHE] and info["styleInput"] == "provided"
    assert info["source"] == LATHE and info["materials"] == ["jade"]
    mount = info["mount"]
    assert mount["parent"] == SOURCE and mount["slot"] == "trim"
    assert mount["originalSeed"] == actual["seed"] and mount["local"]["scale"] == 1
    assert all(mount["local"][k] == actual[k] for k in ("position", "rotation"))
    assert info["footprint"]["radius"] == actual["params"]["radius"]
    record = read(a / "shelf/ornament@1.json")
    definition, = record["recipe"]["assets"]
    assert definition["source"] == LATHE and definition["params"] == actual["params"]
    assert "studio/case" not in json.dumps(record)
    assert record["edit"] == {".": {"sides": 48}}
    cmd("keep", "pick", "full@1", "--style", STYLE)
    assert read(a / "shelf/full@1.json")["edit"] == {".": {"sides": 48, "color": [65, 224, 198]}}
    cmd("borrow", KEY, FILE, "borrow", "--style", STYLE, "--edit", "--ids", "pair/r0c0/boss")
    updated = rows(read(a / "borrow/pack.json"))
    prior = rows(read(a / "before/pack.json"))
    other = "pair/r0c0/boss"
    unchanged(prior, updated, {other})
    assert updated[other]["params"] == dict(prior[other]["params"], sides=48)
    assert updated[other]["material"] == prior[other]["material"] == "gold"
    assert all((a / f).read_bytes() == v for f, v in initial.items())
    reader = d / "reader"
    (reader / "shelf").mkdir(parents=True)
    shutil.copyfile(a / "shelf/ornament@1.json", reader / "shelf/ornament@1.json")
    a.rename(d / "offline")
    print("OK  isolated SDK child, original mount, full vs one-round edits and 65 unrelated rows")
    return d / "offline" / verified["pack"]


def reader(d, original):
    path = d / "reader"
    assert list(contents(path)) == [Path("shelf/ornament@1.json")]
    cmd = lambda *args: json.loads(run(*args, cwd=path))
    assert cmd("search", "玉扣")["hits"][0]["id"] == KEY
    info = cmd("shelf", KEY)["hits"][0]
    assert info["mount"]["originalSeed"] != info["mount"]["replaySeed"]
    sign = rows(read(original))[CLASP]
    result = cmd("place", KEY, "-", "placed", '{"id":"pin","pitch":90,"position":[0,1,3]}')
    pack = path / result["pack"]
    item, = read(pack)["instances"]
    assert item["parent"] is None and item["position"] == [0, 1, 3]
    assert item["params"] == sign["params"] and item["rotation"] == sign["rotation"]
    assert item["material"] == "jade" and mesh(pack, "pin") == mesh(original, CLASP)
    assert read(pack)["materials"]["jade"] == read(original)["materials"]["jade"]
    cmd("locate", result["copy"], "--id", "pin", "--save", "pin.pick")
    cmd("try-edit", "pin.pick", '{"sides":20}', "low")
    cmd("focus-apply", "low")
    check = cmd("check-edit", "low", result["pack"], result["style"])
    assert check["meshChanges"] == 1
    revised, = read(path / check["pack"])["instances"]
    assert revised["params"] == dict(item["params"], sides=20) and revised["material"] == "jade"

    plan = cmd("world-plan", "--example")
    save(path / "base.json", plan)
    cmd("world-plan", "base.json", "base")
    for zone in ("west", "east"):
        cmd("world-pack", "base/world.json", "initial", zone)
    trial = cmd("place", KEY, "base.json", "global", '{"id":"pin","position":[2,0,1],"pitch":90}')
    assert trial["id"] == "pin/one" and trial["zone"] == "west" and trial["kind"] == "plan"
    assert trial["impact"]["unchanged"] == 4 and trial["impact"]["changed"] == 1
    assert read(path / "base.json") == plan
    cmd(*trial["next"][:2], "confirmed")
    cmd("world-pack", "confirmed/world.json", "checked", "west", trial["style"])
    cmd("world-pack", "confirmed/world.json", "checked", "east")
    validated = path / "checked/pack-west.json"
    assert (path / trial["pack"]).read_bytes() == validated.read_bytes()
    assert mesh(validated, "pin/one") == mesh(original, CLASP)
    assert rows(read(validated))["pin/one"]["material"] == "jade"
    assert rows(read(path / "checked/pack-east.json")) == rows(read(path / "initial/pack-east.json"))
    for data, pose, error in [
            ("base.json", '{"id":"test"}', "explicit world position"),
            ("base.json", '{"id":"lights","position":[2,0,1]}', "duplicate"),
            ("base.json", '{"id":"edge","position":[6,0,1]}', "ambiguous"),
            ("base.json", '{"id":"clipped","position":[5.99,0,1]}', "outside zone"),
            ("base/world.json", '{"id":"test"}', "world manifest")]:
        run("place", KEY, data, "invalid", pose, cwd=path, error=error)
    run("borrow", KEY, "base.json", "invalid", "--ids", "pin/one", cwd=path, error="world-plan")
    run("adopt", KEY, "base.json", "invalid", "--rule", "lights", cwd=path, error="ordinary recipe")
    assert not (path / "invalid").exists()
    print("OK  shelf-only project, edited standalone and verified added global slot, unchanged existing rows")


def boundary(d):
    cmd = lambda *args: json.loads(run(*args, cwd=d))
    # A generated component may have descendants, intrinsic sockets, pose and scale.
    survey = cmd("show", "studio/survey@1", "--example")
    root = "sample/field/p2"
    survey["assets"][0]["childDefaults"] = {
        "field/p2/boss": dict(asset=LATHE, params=dict(sides=16))}
    save(d / "survey.json", survey)
    cmd("locate", "survey.json", "--id", root, "--save", "crate.pick")
    info = cmd("keep", "crate.pick", "crate@1")
    assert info["nodes"] == 33 and "handle" in info["mount"]["sockets"]
    assert info["mount"]["local"]["scale"] != 1
    cmd("place", "crate@1", "-", "crate")
    result = rows(read(d / "crate/pack.json"))
    assert result["item"]["sockets"] == info["mount"]["sockets"]
    assert result["item"]["scale"] == [1, 1, 1]
    assert result["item/boss"]["params"]["sides"] == 16
    for file, target, error, owner in [
            ("lamp-row", "row/r0c1/shaft", "sockets", "row/r0c1"),
            ("houses", "street/r0c0/front", "mesh", "street/r0c0")]:
        cmd("locate", ROOT / "examples" / (file + ".json"), "--id", target, "--save", file + ".pick")
        text = run("keep", file + ".pick", "bad@1", cwd=d, error=error)
        assert "select recipe owner " + owner in text
        assert not (d / "shelf/bad@1.json").exists()
    print("OK  inherited defaults and 33-node SDK branch, parent-added socket and seed-dependent mesh refused")


def test(d):
    reader(d, author(d))
    boundary(d)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    if args.keep:
        args.keep.mkdir()
        test(args.keep.resolve())
    else:
        with TemporaryDirectory() as tmp:
            test(Path(tmp))
