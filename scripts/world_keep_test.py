"""World selections stay scoped. A kept version needs no old project or world."""
import argparse
import json
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory

from focus import ROOT, RED, read, rows, run, save, unchanged
from handoff_test import compare, contents, reject, SOURCE


def command(folder, *args):
    return json.loads(run(*args, cwd=folder))


def check_batch(folder, result, before, changed, style):
    # Read the editable world and independently compare real exported mesh files.
    rebuilt = folder / ("check-" + result["zone"] + "-" + Path(result["copy"]).stem)
    command(folder, "world-pack", result["copy"], rebuilt, result["zone"], style)
    actual = folder / result["pack"]
    assert read(actual) == read(rebuilt / actual.name)
    for name in read(actual)["meshes"].values():
        assert (actual.parent / name).read_bytes() == (rebuilt / name).read_bytes()
    after = rows(read(actual))
    unchanged(before, after, changed)
    return after


def author(d):
    a = d / "author"
    for file in ["forge.index.json", "worlds/harbor/shore.json", "project/atelier.json"]:
        (a / file).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / file, a / file)
    # The luggage parent carries a template edit, its clasp a zone edit.
    base = read(ROOT / "examples/luggage.json")
    clasp = base["edits"].pop()
    base["assets"].append(dict(id="sign", ref="harbor:shopSign@1"))
    slots = [dict(key=key, position=[1 + i * 2, .1, 2]) for i, key in enumerate("abcd")]
    base["scene"].append(dict(id="signs", asset="sign", slots=slots))
    base["edits"].append(dict(id="signs/b", asset="sign", params=dict(segments=2)))
    protected = dict(id="signs/d", asset="sign", params=dict(color=[1, 77, 88]))
    zone = dict(id="east", recipe="base.json", width=8, depth=4, edits=[clasp, protected])
    other = dict(zone, id="west", edits=[], position=[16, 0, 4], yaw=180)
    save(a / "world.json", dict(format=1, seed=81, zones=[zone, other]))
    save(a / "base.json", base)
    style = read(ROOT / "worlds/lacquer.json")
    style["paths"]["signs/a"] = dict(material="gold")
    save(a / "style.json", style)
    inputs = contents(a)
    call = lambda *args: command(a, *args)
    initial = call("locate", "base.json", "--id", "signs/a")["hits"][0]["params"]
    assert initial["color"] == [255, 227, 170]
    origin = "world.json"
    for name, patch in [("blue", dict(color=[15, 77, 149], bevel=.05, segments=3)),
                        ("red", dict(color=RED))]:
        call("locate", origin, "--zone", "east", "--id", "signs/a", "--save", name + ".pick")
        call("try-edit", name + ".pick", json.dumps(patch), name)
        origin = name + ".json"
        result = call("focus-apply", name, origin)
        assert result["edits"][0]["params"] == patch
    call("world-pack", origin, "original", "east", "style.json")
    original = read(a / "original/pack-east.json")
    before = rows(original)
    desired = dict(initial, color=RED, bevel=.05, segments=3)
    assert before["signs/a"]["params"] == desired
    assert before["signs/a"]["material"] == "gold"
    east = ["--zone", "east"]
    call("locate", origin, *east, "--id", "signs/a", "--material", "gold",
         "--style", "style.json", "--save", "now.pick")
    delta = call("take", "now.pick", "round.json", "--work", "red")
    assert delta["edit"] == {".": {"color": RED}} and delta["zone"] == "east"
    all_edits = call("take", "now.pick", "all.json")
    assert all_edits["edit"] == {".": dict(color=RED, bevel=.05, segments=3)}
    reject(a, "take", "now.pick", "bad.json", "--work", "blue")
    # Same paths in the same zone cannot disguise a changed selected invocation.
    stale = read(a / origin)
    stale["zones"][0]["edits"][-1]["params"]["segments"] = 2
    prior = (a / origin).read_bytes()
    save(a / origin, stale)
    reject(a, "keep", "now.pick", "blocked@1")
    (a / origin).write_bytes(prior)
    reject(a, "keep", "now.pick", "blocked@1", "--style", ROOT / "worlds/lacquer.json")
    call("keep", "now.pick", "sign@1", "--about", '{"purpose":"东侧红招牌"}')
    call("keep", "round.json", "sign@2")
    reject(a, "keep", "now.pick", "sign@1")
    assert read(a / "shelf/sign@1.json")["edit"] == all_edits["edit"]
    assert read(a / "shelf/sign@2.json")["edit"] == delta["edit"]
    call("locate", origin, *east, "--id", SOURCE, "--save", "case.pick")
    call("keep", "case.pick", "case@1", "--style", "style.json")
    call("locate", origin, *east, "--id", SOURCE + "/boss", "--save", "internal.pick")
    loose = call("keep", "internal.pick", "clasp@1", "--style", "style.json")
    assert loose["zone"] == "east" and loose["nodes"] == 1 and loose["materials"] == ["jade"]
    assert loose["mount"]["parent"] == SOURCE
    save(a / "host.json", {"paths": {SOURCE: {"external": "host/case", "version": "1"}}})
    reject(a, "keep", "case.pick", "blocked@1", "--style", "host.json")
    reject(a, "keep", "internal.pick", "blocked@1", "--style", "host.json")
    assert not (a / "shelf/blocked@1.json").exists()
    print("OK  world pick: red, bevel .05, segments 3; adopted round: only red; style pinned")

    batch = call("locate", origin, "招牌", *east, "--limit", "1", "--save-set", "set.json")
    assert batch["total"] == 4 and batch["remaining"] == 3
    assert call("locate", origin, "--check-set", "set.json")["total"] == 4
    # A hidden member in the shared template and another zone's same IDs must not sneak in.
    base["edits"][-1]["params"]["segments"] = 3
    save(a / "base.json", base)
    reject(a, "locate", origin, "--check-set", "set.json")
    reject(a, "reuse", "round.json", "bad", "--set", "set.json")
    (a / "base.json").write_bytes(inputs[Path("base.json")])
    call("locate", origin, "--zone", "west", "--id", "signs/c", "--save", "west.pick")
    reject(a, "reuse", "round.json", "bad", "--to", "west.pick")
    reject(a, "borrow", "sign@1", origin, "bad", "--zone", "west", "--set", "set.json")
    reject(a, "reuse", "round.json", "bad", "--copy", "original/copy.json", "--set", "set.json")
    reject(a, "reuse", "round.json", "bad", "--copy", "base.json", "--set", "set.json")
    assert not (a / "bad").exists()
    report = call("reuse", "round.json", "changed", "--set", "set.json")
    assert report["sourceSkipped"] and report["requested"] == 3 and report["applied"] == 2
    assert report["conflicts"] == 1 and report["templateCopy"]
    after = check_batch(a, report, before, {"signs/b", "signs/c"}, "style.json")
    assert after["signs/b"]["params"] == dict(initial, color=RED, segments=2)
    assert after["signs/c"]["params"] == dict(initial, color=RED)
    assert read(a / report["copy"])["zones"][1] == other
    for file, target in [(origin, "old"), (report["copy"], "new")]:
        call("world-pack", file, target, "west", "style.json")
    assert contents(a / "old") == contents(a / "new")
    call("take", "now.pick", "look.json", "--look")
    call("locate", origin, *east, "--id", "signs/c", "--save", "third.pick")
    look = call("reuse", "look.json", "look", "--copy", "appearance.json", "--to", "third.pick")
    borrowed = call("borrow", "sign@1", origin, "borrow", *east, "--style", "style.json",
                    "--copy", "borrow.json", "--set", "set.json")
    assert borrowed["applied"] == 1 and borrowed["same"] == 1 and borrowed["conflicts"] == 2
    for result in [look, borrowed]:
        got = check_batch(a, result, before, {"signs/c"}, result["style"])
        assert got["signs/c"]["params"] == desired and got["signs/c"]["material"] == "gold"
    # Collisions with a template edit fork a template. Replaying only the
    # world manifest would accept a changed fork when the intended field is unchanged.
    call("locate", origin, *east, "--id", "signs/b", "--save", "inherited.pick")
    call("try-edit", "inherited.pick", '{"segments":3}', "inherited")
    fork = call("focus-apply", "inherited", "fork.json")["templateCopy"]
    call("locate", "fork.json", *east, "--id", "signs/b", "--save", "fork.pick")
    call("take", "fork.pick", "inherited.json", "--work", "inherited")
    save(a / fork, dict(read(a / fork), about={"sign": {"purpose": "变更"}}))
    reject(a, "take", "fork.pick", "bad.json", "--work", "inherited")
    assert all((a / k).read_bytes() == data for k, data in inputs.items())
    print("OK  full set: two safe, one protected, source skipped; template fork; rotated neighbour byte-identical")
    # No old path is live in the reader project.
    shutil.copytree(a / "shelf", d / "reader/shelf")
    a.rename(d / "offline")
    return slots


def reader(d, slots):
    new = d / "reader"
    assert list(new.iterdir()) == [new / "shelf"]
    call = lambda *args: command(new, *args)
    assert call("search", "东侧红招牌")["hits"][0]["id"] == "sign@1"
    old = d / "offline/original"
    manifest = read(old / "pack-east.json")
    sign = rows(manifest)["signs/a"]
    expected = (old / manifest["meshes"][sign["mesh"]]).read_bytes()
    for version in ["sign@1", "sign@2"]:
        call("place", version, "-", version)
        current = read(new / version / "pack.json")
        item = rows(current)["item"]
        assert item["params"] == sign["params"] and item["material"] == "gold"
        assert current["materials"]["gold"] == manifest["materials"]["gold"]
        assert (new / version / current["meshes"][item["mesh"]]).read_bytes() == expected
    call("place", "case@1", "-", "case", '{"id":"newCase"}')
    # Reuse the standalone test's full subtree and mesh comparator.
    save(old / "pack.json", manifest)
    compare(old, new / "case", "newCase")

    call("place", "clasp@1", "-", "clasp")
    clasp = read(new / "clasp/pack.json")
    item, = clasp["instances"]
    original = rows(manifest)[SOURCE + "/boss"]
    assert item["params"] == original["params"] and item["material"] == "jade"
    assert (new / "clasp" / clasp["meshes"][item["mesh"]]).read_bytes() == (
        old / manifest["meshes"][original["mesh"]]).read_bytes()

    # Give the new author's own slots the frozen asset, then edit just one.
    doc = read(new / "sign@1/result.json")
    doc["scene"] = [dict(id="line", asset=doc["scene"][0]["asset"], slots=slots)]
    doc["edits"] = []
    save(new / "line.json", doc)
    call("locate", "line.json", "--batch", "line", "--save-set", "set.json")
    for version, extra, name in [("sign@1", [], "full"), ("sign@2", ["--edit"], "round")]:
        report = call("borrow", version, "line.json", name, *extra, "--set", "set.json")
        assert report["applied"] == 4 and not report["conflicts"]
        pack = read(new / name / "pack.json")
        before = rows(pack)
        assert all(item["params"]["color"] == RED for item in before.values())
        if name == "full":
            for item in before.values():
                assert item["material"] == "gold" and item["params"] == sign["params"]
                assert (new / name / pack["meshes"][item["mesh"]]).read_bytes() == expected
        else:
            assert all(item["params"]["segments"] == 1 for item in before.values())
    call("locate", "full/result.json", "--id", "line/b", "--save", "pick.json")
    call("try-edit", "pick.json", '{"segments":4}', "work")
    call("focus-apply", "work")
    call("check-edit", "work", "full/pack.json", "full/style.json")
    before = rows(read(new / "full/pack.json"))
    after = rows(read(new / "work/verified/pack.json"))
    unchanged(before, after, {"line/b"})
    assert after["line/b"]["material"] == "gold" and after["line/b"]["mesh"] != before["line/b"]["mesh"]
    print("OK  shelf-only reader: two modes, styled sign, 32 luggage meshes; four slots and one further local edit")


def verify(d):
    reader(d, author(d))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    if args.keep:
        args.keep.mkdir()
        verify(args.keep.resolve())
    else:
        with TemporaryDirectory() as tmp:
            verify(Path(tmp))
