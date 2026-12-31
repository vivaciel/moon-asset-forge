"""Replay style cards from ordinary sources. Inspect the real OBJ, mesh and pack files."""
import argparse
import json
from copy import deepcopy
from math import dist
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, obj, read, rows, run, save


def call(*args, cwd=ROOT):
    return json.loads(run(*args, cwd=cwd))


def card(*layers, materials=None):
    return {"format": "forge-style@1", "id": "copper@1", "purpose": "窗框与铜漆",
            "materials": materials or {}, "layers": list(layers)}


def example(d):
    assert "order" in call("style", "--help")
    example = call("style", "--example")
    save(d / "glaze.json", example)
    trial = call("style", example["example"], d / "glaze.json", d / "trial")
    assert call(*[d / "sealed" if a == "NEW" else a for a in trial["next"]])["prototypes"] > 0
    cards = call("style", "--list")["cards"]
    assert "soft-edge@1" in {m["id"] for m in cards}
    info = call("style", "soft-edge@1")
    desc = info["requires"]["rules"]["studio/edge-scale@1"]
    assert desc["defaults"]["factor"] == .5 and "project/style.mbt" in desc["implementation"]
    assert call("style", "--example", "soft-edge@1") == info["card"]
    source = ROOT / "examples/luggage.json"
    base = ROOT / "worlds/lacquer.json"
    call("style", source, "soft-edge@1", d / "effects", "--base", base)
    result = d / "effects/result.json"
    original = call("pack", source, d / "cases-original", base)
    # Frozen output has no ambient project dependency.
    updated = call("pack", result, d / "cases-after", d / "effects/style.json", cwd=d)
    old, new = [rows(read(Path(p["pack"]))) for p in (original, updated)]
    assert new["pair/r0c1/boss"] == old["pair/r0c1/boss"]
    assert new["pair/r0c1/body"]["material"] == "enamel"
    assert new["pair/r0c1/body"]["params"]["color"] == [171, 57, 40]
    assert new["pair/r0c1/body"]["params"]["bevel"] == .01575
    assert new["pair/r0c1/body"]["mesh"] != old["pair/r0c1/body"]["mesh"]
    assert read(result)["assets"][0]["source"] == "studio/case@1"
    # Existing edits and exact pack paths stay authoritative, even when
    # a layer asks to replace the same field. Protect inherited material too.
    local = card({"id": "pair/r0c0", "material": "paint"},
                 {"id": "pair/r0c0/boss", "keep": True},
                 {"id": "pair/r0c1/boss", "params": {"color": [1, 2, 3]}, "material": "paint"})
    save(d / "local.json", local)
    call("style", source, d / "local.json", d / "local", "--base", base)
    note = call("style", "--explain", d / "local/report.json", "pair/r0c1/boss")["instance"]
    assert note["material"] == "jade" and note["materialFrom"] == "base.paths.pair/r0c1/boss"
    assert note["paramsFrom"]["color"] == "edits"
    print("OK  reusable rule, actual luggage 45 → 15.75 mm bevel, enamel, red paint and jade pin")


def fixture(d):
    # The same two cafe windows in both zones. Keep the second one's seven
    # blue verticals as a unit. A separate sparse zone edit marks a red tree.
    blue = "windows/r0c1"
    jamb = "cafe:jamb@1"
    data = {
        "format": 1, "seed": 132,
        "assets": [{"id": "bay", "ref": "cafe:bay@1"},
                   {"id": "pine", "ref": "vegetation:pine@1"},
                   {"id": "lot", "source": "forge/block@1", "params": {"size": [1.2, 1.5, .6]}},
                   {"id": "sign", "source": "forge/rounded-box@1",
                    "params": {"width": .8, "height": 1, "depth": .5, "bevel": .035}}],
        "scene": [{"id": "windows", "asset": "bay", "rule": "forge/pave@1.0.0",
                   "width": 14, "depth": 1.6, "reserve": [7, 4, 1.6], "position": [0, 0, .8]},
                  {"id": "oak", "asset": "pine", "position": [2, 0, 3], "yaw": 14, "scale": .9},
                  {"id": "red", "asset": "pine", "position": [6, 0, 3]},
                  {"id": "shop", "asset": "lot", "position": [10, 0, 3]}],
        "edits": [{"id": f"{blue}/upright{i}", "asset": jamb,
                   "params": {"color": [23, 54, 171]}} for i in range(-3, 4)],
    }
    zone = {"recipe": "template.json", "width": 14, "depth": 5,
            "edits": [{"id": "red", "asset": "pine", "params": {"crownColor": [187, 35, 55]}}],
            "refine": [{"asset": "lot", "use": "sign"}]}
    world = {"format": 1, "seed": 230,
             "zones": [dict(zone, id="west", seed=77), dict(zone, id="east", position=[14, 0, 0])]}
    base = {"materials": {"wood": {"roughness": .85}}, "assets": {jamb: {"material": "wood"}}}
    copper = card({"zone": "west", "asset": jamb, "params": {"bevel": .037},
                   "material": "copper"}, {"zone": "west", "id": blue, "keep": True},
                  materials={"copper": {"baseColor": [1, .68, .37], "roughness": .31, "metallic": .74}})
    for name, doc in [("world", world), ("template", data), ("base", base), ("copper", copper)]:
        save(d / f"{name}.json", doc)
    return d / "world.json", d / "base.json"


def get_zone(d, name, world, zone, style):
    path = d / name
    call("world-build", world, path, zone)
    meta = call("world-pack", world, path, zone, style)
    return read(Path(meta["pack"])), obj(path / zone)


def materialized(d, name, zone, manifest):
    folder = d / name / zone
    recipe = folder / "result.json"
    standalone = d / f"standalone-{name}-{zone}"
    call("pack", recipe, standalone, folder / "style.json", cwd=d)
    assert read(standalone / "pack.json") == dict(manifest, zone=None)
    assert read(recipe)["seedScope"] == "shared"
    assert rows(manifest)["shop"]["draftAsset"] == "lot"


def world_checks(d, world, base):
    original = {p: p.read_bytes() for p in (world, base, d / "template.json", d / "copper.json")}
    new = call("style", world, d / "copper.json", d / "summer", "--base", base)
    autumn = call("style", world, "autumn@1", d / "fall", "--base", base)
    target = {f"windows/r0c0/upright{i}" for i in range(-3, 4)}
    for zone in ("west", "east"):
        source, (a, faces) = get_zone(d, "original", world, zone, base)
        copy, (b, changed_faces) = get_zone(d, "updated", new["world"], zone, d / "summer" / zone / "style.json")
        old, after = rows(source), rows(copy)
        assert old.keys() == after.keys()
        assert faces == changed_faces and len(a) == len(b)
        materialized(d, "summer", zone, copy)
        if zone == "east":
            assert copy == dict(source, zone=dict(source["zone"], recipe=f"{zone}/result.json"))
            assert a == b and (d / "original/east/scene.obj").read_bytes() == (d / "updated/east/scene.obj").read_bytes()
        else:
            assert {key for key in old if old[key] != after[key]} == target
            for key in sorted(target):
                x, y = old[key], after[key]
                assert x["material"] == "wood" and y["material"] == "copper"
                assert x["mesh"] != y["mesh"] and x["params"]["bevel"] == .009
                assert y["params"]["bevel"] == .037
                for field in ("id", "position", "rotation", "scale", "seed", "parent", "asset", "size", "anchor", "sockets"):
                    assert x[field] == y[field]
            assert copy["materials"]["copper"]["metallic"] == .74
            assert after["windows/r0c1/upright0"]["params"]["color"] == [23, 54, 171]
            # Same topology. The second window starts beyond x=7 metres.
            distances = [dist(x[:3], y[:3]) for x, y in zip(a, b) if x != y]
            assert distances and max(distances) > .02
            assert all(x == y for x, y in zip(a, b) if x[0] >= 7)
            print(f"OK  west {len(target)} jambs, copper, {len(distances)} OBJ vertices changed, max {max(distances):.8f} m; blue window and east fixed")
        autumn_pack, (c, autumn_faces) = get_zone(d, "autumn", autumn["world"], zone, d / "fall" / zone / "style.json")
        fall = rows(autumn_pack)
        assert set(fall) == set(old) and {key for key in old if old[key] != fall[key]} == {"oak"}
        assert fall["red"]["params"]["crownColor"] == [187, 35, 55]
        assert fall["oak"]["params"]["crownColor"] == [217, 141, 49]
        assert dict(fall["oak"], mesh=old["oak"]["mesh"], params=old["oak"]["params"]) == old["oak"]
        assert dict(fall["oak"]["params"], crownColor=old["oak"]["params"]["crownColor"]) == old["oak"]["params"]
        assert autumn_faces == faces and len(a) == len(c)
        assert all(x[:3] == y[:3] for x, y in zip(a, c))
        assert sum(x != y for x, y in zip(a, c)) == 18
        assert all(x == y for x, y in zip(a, c) if x[1] <= 0.5)
        materialized(d, "fall", zone, autumn_pack)
    assert all(p.read_bytes() == data for p, data in original.items())
    print("OK  both zones, 18 crown colors each, red tree and buildings fixed, standalone equals zone pack")


def replay_and_failures(d, world, base):
    # The flattened, unchanged inputs must reproduce both zone seeds without
    # the project index or a second application of zone refinements.
    root = d / "summer"
    call("style", root / "input.json", root / "card.json", d / "replay", "--base",
         root / "base.json", cwd=d)
    for zone in ("west", "east"):
        for name in ("result", "style", "report"):
            path = Path(zone) / f"{name}.json"
            assert read(root / path) == read(d / "replay" / path)
    assert read(root / "world.json") == read(d / "replay/world.json")
    run("style", world, root / "card.json", root, error="already exists")
    old = {p: p.read_bytes() for p in (world, base, d / "template.json", root / "world.json")}

    def reject(source, spec, error):
        save(d / "bad-card.json", spec)
        run("style", source, d / "bad-card.json", d / "rejected", "--base", base, error=error)
        assert not (d / "rejected").exists()
        assert all(p.read_bytes() == data for p, data in old.items())

    def west(**settings):
        return card(dict(zone="west", **settings))

    reject(world, west(id="shop", params={"width": 1.3}), "west/shop: exceeds reservation")
    reject(world, west(id="windows/r0c0/upright0", params={"width": .3}), "strict slot")
    reject(world, west(id="oak", params={"unknown": 4}), "unknown field")
    reject(world, west(id="shop", rule="studio/missing@1"), "register in project/style.mbt")
    reject(world, west(id="shop", rule="studio/edge-scale@1", args={"gain": 5}), "unknown field")
    reject(world, west(id="shop", material="brass"), "missing material brass")
    reject(world, west(id="shop", source="forge/block@1", material="wood"), "Unapplied")
    reject(world, west(id="gone", keep=True), "Unapplied")
    reject(world, card({"id": "oak", "params": {"height": 2.6}}), "exact id must be unique")
    reject(world, card({"zone": "west", "id": "shop", "material": "wood"},
                       materials={"wood": {"roughness": .2}}), "conflicting base definition")
    reject(world, card({"id": "shop", "material": "new"},
                       materials={"new": {"roughness": 2}}), "materials.new.roughness")
    reject(world, card({"id": "shop", "keep": True, "material": "wood"}), "keep:true")
    # Keep the first zone valid and make the second spill beyond its border.
    raw = read(d / "template.json")
    raw["scene"].append({"id": "edge", "asset": "sign", "position": [13.5, 0, 3]})
    save(d / "bounded.json", raw)
    manifest = read(world)
    manifest["zones"][1]["recipe"] = "bounded.json"
    save(d / "bounded-world.json", manifest)
    reject(d / "bounded-world.json", card({"zone": "east", "id": "edge", "params": {"width": 1.4}}),
           "east/edge: outside zone")
    raw["edits"][0]["asset"] = "cafe:rail@1"
    save(d / "misbound.json", raw)
    reject(d / "misbound.json", card({"asset": "sign", "material": "wood"}), "target changed windows/r0c1/upright-3")

    source = read(ROOT / "examples/houses.json")
    last = "street/r0c2/back/bricks/r9c11"
    source["edits"].append({"id": last, "asset": "forge/brick@1.0.0", "params": {"color": [29, 67, 168]}})
    save(d / "saved-brick.json", source)
    reject(d / "saved-brick.json", card({"id": "street/r0c2", "params": {"rows": 8}}), "stale target " + last)
    print("OK  replay from isolated inputs, reservation, zone edge, absent code, stale edits and ambiguous IDs rejected")


def follow_mount(d):
    data = call("mount", "--example")
    data["edits"] = [{"id": "post", "asset": "tip", "params": {"color": [21, 56, 112]}}]
    save(d / "rig.json", data)
    spec = card({"id": "spine", "params": {"path": [[0, 0, 0], [0, .6, 1], [.5, .5, 2], [1, 1.2, 3]]},
                 "material": "glaze"}, materials={"glaze": {"roughness": .3}})
    save(d / "bend.json", spec)
    result = call("style", d / "rig.json", d / "bend.json", d / "rig")
    before = call("find", d / "rig.json", "--id", "post")
    after = call("find", result["copy"], "--id", "post")
    assert set(read(Path(result["report"]))["moved"]) == {"fin", "post"}
    assert before["mount"] == after["mount"] and before["worldPosition"] != after["worldPosition"]
    assert after["params"]["color"] == [21, 56, 112]
    call("build", result["copy"], d / "bent")
    points, _ = obj(d / "bent")
    anchor = [sum(points[i][axis] for i in range(-8, -4)) / 4 for axis in range(3)]
    assert dist(anchor, after["worldPosition"]) < 1e-8
    keep = deepcopy(spec)
    keep["layers"].append({"id": "post", "keep": True})
    save(d / "keep.json", keep)
    run("style", d / "rig.json", d / "keep.json", d / "moved", error="post: keep conflicts")
    assert not (d / "moved").exists()
    print("OK  mounted post moves with the sweep, keeps manual color, OBJ anchor within 1e-8 m")


def neighbors(d, world):
    # Two independent placements have no rule slot to constrain the width.
    # Their gap is 20 cm. A 2 m wide replacement introduces 30 cm overlap.
    source = {"format": 1, "seed": 3,
              "assets": [{"id": "one", "source": "forge/block@1", "params": {"size": [1, 1, 1]}}],
              "scene": [{"id": "a", "asset": "one", "position": [2, 0, 2]},
                        {"id": "b", "asset": "one", "position": [3.2, 0, 2]}]}
    spread = card({"id": "a", "params": {"size": [2, 1, 1]}})
    file, style = d / "neighbors.json", d / "spread.json"
    save(file, source)
    save(style, spread)
    msg = run("style", file, style, d / "collision", error="new XZ footprint overlap")
    assert "b and a" in msg and not (d / "collision").exists()
    save(style, dict(spread, allowOverlap=True))
    assert call("style", file, style, d / "intentional")["changed"] == 1
    save(style, dict(spread, allowOverlap=1))
    run("style", file, style, d / "collision", error="expected boolean")
    save(style, dict(card({"zone": "east", "id": "shop", "params": {"width": 1.3}}), allowOverlap=True))
    run("style", world, style, d / "collision", error="east/shop: exceeds reservation")
    save(style, dict(card({"zone": "east", "id": "edge", "params": {"width": 1.4}}), allowOverlap=True))
    run("style", d / "bounded-world.json", style, d / "collision", error="east/edge: outside zone")
    save(style, spread)
    source["scene"][1]["position"][0] = 2.8
    save(file, source)
    assert call("style", file, style, d / "existing")["changed"] == 1
    # The same world-space restriction along Z with a quarter turn.
    source["scene"][0]["yaw"] = 90
    source["scene"][1]["position"] = [2, 0, 3.2]
    save(file, source)
    run("style", file, style, d / "collision", error="new XZ footprint overlap")
    source["scene"][1]["position"] = [2, 0, 3.5]
    save(file, source)
    assert call("style", file, style, d / "touch")["changed"] == 1
    print("OK  new 0.30 m overlap blocked, existing and deliberate overlap, touching boundary, rotation")


def tree_versions(d):
    sources = ["forge/tree@1.0.0", "forge/tree@1.1.0", "forge/tree@1.2.0", "forge/tree@1.3.0", "forge/tree@1.4.0", "forge/tree@1.5.0"]
    assert set(call("style", "autumn@1")["requires"]["sources"]) == set(sources)
    draft = dict(format=1, seed=7,
                 assets=[dict(id=f"t{i}",source=k) for i,k in enumerate(sources + ["forge/rock@1"])],
                 scene=[dict(id=f"n{i}",asset=f"t{i}",position=[i*4,0,0]) for i in range(len(sources)+1)])
    src, selector = d/"mixed.json", d/"selector.json"
    save(src,draft)
    result = call("style",src,"autumn@1",d/"mixed")
    assert set(read(Path(result["report"]))["changed"]) == {f"n{i}" for i in range(len(sources))}
    save(selector, card(dict(source=sources[0],params=dict(crownColor=[81,55,44]))))
    exact = call("style",src,selector,d/"exact")
    assert read(Path(exact["report"]))["changed"] == ["n0"]
    for invalid in [[], [True], [sources[0], ""]]:
        save(selector, card(dict(source=invalid,params=dict(crownColor=[1,2,3]))))
        run("style",src,selector,d/"invalid-group",error="exact source IDs")
    print("OK  autumn changes six tree versions, single-version card stays exact, rock unchanged")


def run_checks(d):
    tree_versions(d)
    example(d)
    world, base = fixture(d)
    world_checks(d, world, base)
    replay_and_failures(d, world, base)
    follow_mount(d)
    neighbors(d, world)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    subprocess.run(["moon", "build", "--target", "native", "--debug"], check=True, cwd=ROOT)
    if args.keep:
        args.keep.mkdir()
        run_checks(args.keep.resolve())
    else:
        with TemporaryDirectory() as tmp:
            run_checks(Path(tmp))
