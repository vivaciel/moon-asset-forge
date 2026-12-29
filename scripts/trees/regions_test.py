"""Use real Forge world packs. Only the optional branch step needs Node and Three.js r188."""
import argparse
from copy import deepcopy
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from entry_test import call, first
from focus import ROOT, read, rows, save
from inspector.branches import apply_branches, branch_rows


def fixture(d):
    grove = call(*first('松树 林地'))
    grove["assets"][0]["params"] = {"radius":.84}
    grove["scene"][0].update(id="grove", width=8, depth=5,
                             params=dict(columns=3, rows=2, density=1, minScale=.86, maxScale=1.12))
    grove["assets"].append(dict(id="bank", source="forge/block@1",
                                params=dict(size=[8,.22,5], color=[199,175,155])))
    grove["scene"].append(dict(id="bank", asset="bank", position=[4,-.22,2.5]))
    save(d / "grove.json", grove)
    zone = dict(width=8, depth=5, recipe="grove.json")
    west = dict(zone, id="west", seed=45, edits=[{"id":"grove/r1c1","asset":"unit",
                                               "params":{"crownColor":[231,47,59]}}])
    east = dict(zone, id="east", seed=46, position=[8,0,0])
    world = dict(format=1, seed=717, zones=[west,east])
    save(d / "world.json", world)
    changed = deepcopy(world)
    changed["zones"][0]["seed"] += 3
    save(d / "other.json", changed)
    # Use the project's existing style logic, adding one zone selector.
    card = read(ROOT / "styles/autumn@1.json")
    card["layers"][0]["zone"] = "west"
    save(d / "west.json", card)
    info = call("style", d / "world.json", d / "west.json", d / "paint")
    return [(name, file) for name,file in (("summer",d/"world.json"),
            ("fall",Path(info["world"])), ("reseed",d/"other.json"))]


def load_zone(d, name, world, zone, card):
    root = d / name
    flags = [d / "paint" / zone / "style.json"] if name == "fall" else []
    result = call("world-pack", world, root, zone, *flags)
    assert not result["warnings"]
    path = Path(result["pack"])
    raw = path.read_bytes()
    pack = read(path)
    original = deepcopy(pack)
    targets = branch_rows(pack)
    assert len(targets) == 6
    prototypes = {}
    apply_branches(targets, prototypes, card)
    for old, new in zip(original["instances"], pack["instances"]):
        if old["id"] == "bank":
            assert old == new
        else:
            assert new["mesh"] in prototypes and old == dict(new,mesh=old["mesh"])
    assert path.read_bytes() == raw
    meshes = {r["id"]:prototypes[r["mesh"]] for r in targets}
    return rows(original), meshes


def verify(d):
    guide = call(*first("树枝规则"))
    assert guide["kind"] == "tool" and "--branches" in guide["viewer"]
    card = read(ROOT / guide["currentInput"])
    worlds = fixture(d)
    data = {(name,zone):load_zone(d,name,world,zone,card)
            for name,world in worlds for zone in ("west","east")}
    assert data["summer","east"] == data["fall","east"] == data["reseed","east"]
    before, a = data["summer","west"]
    after, b = data["fall","west"]
    seeded, c = data["reseed","west"]
    assert len({tuple(g["positions"]) for g in [*a.values(), *data["summer","east"][1].values()]}) == 12
    assert before["bank"] == after["bank"]
    split = "grove/r1c1"
    assert before[split] == after[split] and a[split] == b[split]
    assert before[split]["params"]["crownColor"] == seeded[split]["params"]["crownColor"] == [231,47,59]
    for key, mesh in a.items():
        assert before[key]["seed"] != seeded[key]["seed"] and mesh["positions"] != c[key]["positions"]
        if key == split:
            continue
        fields = deepcopy(before[key])
        fields["params"]["crownColor"] = [217,141,49]
        fields["mesh"] = after[key]["mesh"]
        assert fields == after[key]
        assert mesh == dict(b[key], colors=mesh["colors"]) and mesh["colors"] != b[key]["colors"]
        trunk = [v/255 for v in before[key]["params"]["trunkColor"]]
        for i in range(0,len(mesh["colors"]),3):
            if mesh["colors"][i:i+3] == trunk:
                assert b[key]["colors"][i:i+3] == trunk
    print("OK  12 unique tree shapes, 5 crowns recolored, red exception, all trunks and east unchanged")
    print("OK  west reseed changed all 6 shapes, original packs intact, exact east replay")
    for bad in ([], [{}]*65):
        try:
            apply_branches(bad, {}, card)
            raise AssertionError("invalid population")
        except ValueError as e:
            assert "64" in str(e) or "forge/tree" in str(e)
    broken = deepcopy(card)
    broken["settings"]["children"] = [8,8,8]
    targets = [deepcopy(before[split])]
    try:
        apply_branches(targets, {}, broken)
        raise AssertionError("budget")
    except ValueError as e:
        assert "预算" in str(e) and targets[0] == before[split]
    assert not branch_rows({"assets":[{"id":"unit","source":"forge/tree@1.1.0"}],
                            "instances":[before[split]]})
    print("OK  exact source version, preflight and per-tree budgets")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, help="keep all recipes and packs in a new directory")
    folder = parser.parse_args().out
    if folder:
        folder.mkdir(parents=True)
        verify(folder.resolve())
    else:
        with TemporaryDirectory() as tmp:
            verify(Path(tmp))
