"""Check seeded generator geometry and both sides of an exact tree upgrade."""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, obj, read, rows, run, save, unchanged

EXAMPLES = ROOT / "examples/versions"


def build(d, name, data):
    source = d / (name + ".json")
    save(source, data)
    result = json.loads(run("build", source, d / name, cwd=d))
    assert not result["warnings"] and result["triangles"] > 0
    return d / name


def pack(d, name, *style):
    dest = d / name
    report = json.loads(run("pack", d / (name + ".json"), dest, *style, cwd=d))
    assert not report["warnings"]
    doc = read(dest / "pack.json")
    nodes = rows(doc)
    meshes = {k: read(dest / doc["meshes"][n["mesh"]]) for k, n in nodes.items()}
    return nodes, meshes


def seeds(d):
    for name, version in [("brick", "1.2.0"), ("tile", "1.1.0"), ("grass", "1.0.0"), ("tree", "1.1.0")]:
        source = "forge/" + name + "@" + version
        data = json.loads(run("show", source, "--example", cwd=d))
        hashes = []
        for seed in [42, 43, 9999, 20261227]:
            data["seed"] = seed
            path = build(d, name + str(seed), data)
            vertices = obj(path)[0]
            # Positions only. A layout seed, material or brightness change cannot pass.
            xyz = [v[:3] for v in vertices]
            hashes.append(sha256(json.dumps(xyz).encode()).hexdigest()[:12])
            if seed == 42:
                repeated = build(d, name + "-repeat", data)
                for file in ("layout.json", "scene.obj"):
                    assert (repeated / file).read_bytes() == (path / file).read_bytes()
                reference = rows(read(path / "layout.json"))["sample"]
            else:
                sample = rows(read(path / "layout.json"))["sample"]
                assert sample["seed"] != reference["seed"]
                assert dict(sample, seed=reference["seed"]) == reference
        assert len(set(hashes)) == 4, (source, hashes)
        print("OK ", source, "local XYZ", *hashes)

    brick = read(d / "brick42.json")
    brick["assets"][0]["params"] = {"chipProbability": 0}
    intact = build(d, "intact", brick)
    assert [len(obj(path)[1]) for path in (intact, d / "brick42")] == [12, 16]
    tile = read(d / "tile42.json")
    tile["assets"][0]["params"] = {"curve": .065, "archVariation": 1}
    for seed in (0, 1):
        build(d, "arch" + str(seed), dict(tile, seed=seed))


def rules(d):
    data = read(EXAMPLES / "seeded.json")
    build(d, "mixed", data)
    before, meshes = pack(d, "mixed")
    assert Counter(k.split("/")[0] for k in before) == dict(wall=11, path=12, roof=10, trees=3, lawn=8)
    assert before["wall/r1c0"]["position"] == [.24, .06, 0]
    assert before["roof/r1c0"]["position"][1] < before["roof/r0c0"]["position"][1]
    assert Counter(len(m["indices"]) // 3 for k, m in meshes.items() if k.startswith("wall/")) == {16: 7, 12: 4}
    assert len({v["mesh"] for v in before.values() if v["asset"] == "blue"}) == 1
    assert len({v["mesh"] for v in before.values() if v["asset"] == "pine"}) == 3
    edits = {"wall/r0c0": "chipProbability", "roof/r0c0": "archVariation", "trees/p0": "crownJitter"}
    data["edits"] = [dict(id=k, asset=before[k]["asset"], params={field: 0}) for k, field in edits.items()]
    build(d, "edited", data)
    after, changed = pack(d, "edited")
    unchanged(before, after, set(edits))
    assert {k for k in meshes if changed[k] != meshes[k]} == set(edits)
    assert all(changed[k]["positions"] != meshes[k]["positions"] for k in edits)
    assert len(changed["wall/r0c0"]["indices"]) == 36
    assert all(before[k]["material"] == after[k]["material"] for k in before)
    print("OK  four rules, 7/11 chipped wall bricks, 3 edits, 41 unaffected")


def upgrade(d):
    expected = read(EXAMPLES / "trees.json")
    assert [a["source"] for a in expected["assets"]] == ["forge/tree@1.0.0"] * 2
    expected["assets"][0]["source"] = "forge/tree@1.1.0"
    assert read(EXAMPLES / "trees-upgraded.json") == expected
    style = d / "style.json"
    save(style, dict(materials={"leaf": {"roughness": .6}}, assets={"shared": {"material": "leaf"}}))
    states = []
    for name in ["trees", "trees-upgraded"]:
        src = EXAMPLES / (name + ".json")
        path = build(d, name, read(src))
        frozen = json.loads(run("freeze", src))
        replay = build(d, name + "-replay", frozen)
        for file in ("layout.json", "scene.obj"):
            assert (path / file).read_bytes() == (replay / file).read_bytes()
        states.append(pack(d, name, style))
        assert states[-1] == pack(d, name + "-replay", style)
    (old, a), (new, b) = states
    unchanged(old, new, {"west", "east"})
    assert a["control"] == b["control"]
    for key in ("west", "east"):
        assert a[key]["positions"] != b[key]["positions"]
        assert a[key]["colors"] == b[key]["colors"]
        assert new[key]["material"] == old[key]["material"] == "leaf"
    assert new["east"]["params"]["crownColor"] == [202, 102, 38]
    bad = read(d / "trees-upgraded.json")
    bad["assets"][0]["source"] = "forge/tree@latest"
    save(d / "bad.json", bad)
    run("check", "bad.json", cwd=d, error="assets[0].source: missing exact version forge/tree@latest")
    print("OK  tree 1.0.0 to 1.1.0, shared pair, pinned control, retained edit, material and replay")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    with TemporaryDirectory() as tmp:
        dest = args.keep.resolve() if args.keep else Path(tmp)
        if args.keep:
            dest.mkdir()
        seeds(dest)
        rules(dest)
        upgrade(dest)
