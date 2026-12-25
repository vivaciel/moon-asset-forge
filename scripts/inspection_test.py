"""Real packs, transformed assembly gaps, fixed cameras and material-only revisions."""
import argparse
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image

from assembly import assembly
from focus import ROOT, read, rows, run, save, unchanged
from observation_test import cli

SOCKET = "row/r0c1/socket"
GLASS = "row/r0c1/glass"
BOSS = "pair/r0c1/boss"


def joints(d):
    source = ROOT / "examples/lamp-row.json"
    original = source.read_bytes()
    rule = dict(base=SOCKET, part=GLASS, minGap=-.015, maxGap=0)
    checks = d/"checks.json"
    save(checks, dict(checks=[rule]))
    cases = [("base", .075, -.015, True), ("gap", .04, .02, False), ("touch", .06, 0, True)]
    for name, height, gap, ok in cases:
        item = read(source)
        if name != "base":
            item["edits"].append(dict(id=SOCKET, asset="forge/lathe@1.0.0", params=dict(height=height)))
        src = d/(name+".json")
        save(src, item)
        run("pack", src, d/name)
        pack = d/name/"pack.json"
        if name == "base":
            base = rows(read(pack))
        else:
            unchanged(base, rows(read(pack)), {SOCKET})
        result = cli(pack, "--checks", checks, script="assembly.py")
        save(d/(name+"-report.json"), result)
        report, = result["checks"]
        assert result["ok"] == ok and result["complete"] and report["gap"] == gap
        assert bool(report["contactFaces"]) == ok
        witness = report["witness"]
        delta = np.subtract(witness["partPoint"], witness["basePoint"])
        assert np.allclose(delta, np.array(report["axisWorld"])*gap)
        if gap > 0:
            assert report["reason"] == "tooFar"
            assert assembly([pack], {"checks": [dict(rule, minGap=.018, maxGap=.022)]})["ok"]
            tilted = item
    assert source.read_bytes() == original
    # Pitch the row, turn and scale its zone. The local +Y axis must follow both.
    tilted["scene"][0].update(position=[1, 2, 2], pitch=30, scale=.8)
    save(d/"tilt.json", tilted)
    zone = dict(id="z", width=8, depth=8, yaw=90, scale=2, position=[5, 0, 5], recipe="tilt.json")
    save(d/"world.json", dict(format=1, seed=1, zones=[zone]))
    run("world-pack", d/"world.json", d/"zone", "z")
    pair = dict(base="z/"+SOCKET, part="z/"+GLASS)
    result = assembly([d/"zone/pack-z.json"], dict(checks=[pair]))
    save(d/"zone-report.json", result)
    test = result["checks"][0]
    assert test["gap"] == .032 and np.allclose(test["axisWorld"], [.5, 3**.5/2, 0])
    # Overlapping bounds but the probe fits through the socket bore.
    holder = base[SOCKET]
    h = holder["params"]["height"]
    hole = dict(format=1, seed=2,
                assets=[dict(id="socket", source=holder["asset"], params=holder["params"]),
                        dict(id="probe", source="forge/block@1", params=dict(size=[.01, h, .01]))],
                scene=[dict(id=x, asset=x) for x in ("socket", "probe")])
    save(d/"hole.json", hole)
    run("pack", d/"hole.json", d/"hole")
    result = assembly([d/"hole/pack.json"], dict(checks=[dict(base="socket", part="probe")]))
    assert not result["ok"] and not result["complete"] and result["checks"][0]["reason"] == "noSharedProjection"
    assert not assembly([d/"base/pack.json"], dict(checks=[dict(rule, minGap=0)]))["ok"]
    save(d/"missing.json", {"paths": {SOCKET: dict(external="host/socket", version="1")}})
    run("pack", source, d/"external", d/"missing.json")
    result = assembly([d/"external/pack.json"], dict(checks=[
        rule, dict(rule, base="absent"), dict(rule, base="row/r0c1")]))
    assert not result["complete"] and [c["reason"] for c in result["checks"]] == [
        "missingResource", "missingInstance", "selectMeshChild"]
    for bad in (dict(axis=[0, 0, 0]), dict(minGap=.1), dict(gap=4), dict(axis=[True, 0, 0])):
        save(d/"invalid.json", dict(checks=[dict(rule, **bad)]))
        cli(pack, "--checks", d/"invalid.json", script="assembly.py", error="error:")
    print("OK  measured socket -15, +20, 0 mm, 14 unchanged. Rotated zone 32 mm, empty bore, missing models")


def detail(d, three):
    source, style = ROOT/"examples/luggage.json", ROOT/"worlds/lacquer.json"
    doc = read(source)
    before = source.read_bytes(), style.read_bytes()
    patch = next(item["params"] for item in doc["edits"] if item["id"] == BOSS)
    patch["profile"] = [[0, 1, 0], [.12, 1, 1], [.2, .97, 1], [.32, .8, 0],
                        [.5, .76, 0], [.75, .6, 0], [1, .38, 0]]
    for n in (20, 48):
        patch["sides"] = n
        save(d/(str(n)+".json"), doc)
        run("pack", d/(str(n)+".json"), d/str(n), style)
    lite, dense = [d/str(n)/"pack.json" for n in (20, 48)]
    unchanged(rows(read(lite)), rows(read(dense)), {BOSS})
    cmd = ["--before", lite, "--after", dense, "--watch", BOSS]
    close = cli(*cmd, "--distance", "4", "-o", d/"cost", script="inspect_detail.py")
    assert close["whole"] == "pair/r0c1" and close["changed"] == 1 and not close["outsideWatch"]
    assert not close["materialChanges"] and close["complete"]
    assert close["triangles"]["detail"][1] > close["triangles"]["detail"][0]
    whole, near, far = close["views"]
    assert near["changedPixels10"] > far["changedPixels10"] and all(whole["visible"])
    views = d/"cost/views.json"
    play = read(views)["views"][-1]
    assert np.isclose(np.linalg.norm(np.subtract(play["eye"], play["target"])), 4)
    for opts, error in [(["--distance", "0"], "positive"), (["--distance", "4", "--whole", "pair/r0c0"], "under"),
                        (["--views", views, "--distance", "4"], "not allowed")]:
        cli(*cmd, *opts, "-o", d/"bad", script="inspect_detail.py", error=error)
    assert not (d/"bad").exists()
    cli(*cmd, "--views", views, "-o", d/"cost", script="inspect_detail.py", error="exists")
    fast = cli(*cmd, "--views", views, "--no-image", "-o", d/"fast", script="inspect_detail.py")
    assert close["views"] == fast["views"] and not list((d/"fast").glob("*.png"))
    matte = read(style)
    matte["materials"]["jade"] = dict(roughness=.76, metallic=.91)
    save(d/"finish.json", matte)
    run("pack", d/"20.json", d/"matte", d/"finish.json")
    material = d/"finish"
    extra = ["--three", three] if three else []
    info = cli("--before", lite, "--after", d/"matte/pack.json", "--watch", BOSS,
               "--views", views, *extra, "-o", material, script="inspect_detail.py")
    assert (material/"views.json").read_bytes() == views.read_bytes()
    assert info["materialChanges"] == info["changed"] == 1 and not info["appearanceVerified"]
    assert all(not v["changedPixels10"] for v in info["views"])
    row, = read(material/"report.json")["changes"]
    assert row["fields"] == ["finish"] and row["id"] == BOSS
    assert [s["definition"]["roughness"] for s in row["finish"]] == [.15, .76]
    assert source.read_bytes() == before[0] and style.read_bytes() == before[1]
    print("OK  65 unchanged. Detail / play changed pixels", near["changedPixels10"], far["changedPixels10"],
          "material change detected despite identical quick views")
    if three:
        subprocess.run(["node", ROOT/"scripts/inspector/detail_probe.cjs", material], check=True, timeout=80)
        result = read(material/"host.json")
        def rgb(path):
            with Image.open(material/path) as image:
                return np.asarray(image.convert("RGB"), dtype=np.int16)
        diffs = [int((abs(rgb(a["image"])-rgb(b["image"])).max(2) >= 10).sum())
                 for a, b in zip(result["before"], result["after"])]
        save(material/"host-diffs.json", diffs)
        assert diffs[1] > 0
        print("OK  WebGL at the same cameras, Chrome", result["browser"], "finish changes", diffs)


def verify(folder, three):
    joints(folder)
    detail(folder, three)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    parser.add_argument("--three", type=Path, help="optional local archive, Node Playwright and Chromium required")
    args = parser.parse_args()
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    if args.keep:
        args.keep.mkdir()
        verify(args.keep.resolve(), args.three.resolve() if args.three else None)
    else:
        with TemporaryDirectory() as tmp:
            verify(Path(tmp), args.three.resolve() if args.three else None)
