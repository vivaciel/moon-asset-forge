"""Native Forge -> player view -> find/focus -> trial copies -> same-camera recheck."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image

from focus import ROOT, obj, read, rows, run, save, unchanged
from observe import Scene, load, observe, linear
from perspective import Frame, unit
from sightline import compare


def cli(*args, error=None, script="observe.py"):
    proc = subprocess.run([sys.executable, "-W", "error", ROOT/"scripts"/script, *args],
                          cwd=ROOT, capture_output=True, text=True, timeout=60)
    if error:
        assert proc.returncode and error in proc.stderr and "Traceback" not in proc.stderr, proc
    else:
        assert not proc.returncode, proc.stderr
        return json.loads(proc.stdout)


def optical_bench(d):
    # Same colour on both screens. At 50px focal length each occupies exactly
    # 40 x 40 centres. A third screen behind the eye cannot block either one.
    source = d/"bench.json"
    scene = []
    assets = []

    def add(name, pos, size):
        assets.append(dict(id=name, source="forge/block@1", params=dict(size=size)))
        scene.append(dict(id=name, asset=name, position=pos))

    add("sensor", [0,-4,-10.5], [8,8,1])
    add("shutter", [0,-2,-5.5], [4,4,1])
    add("rear", [0,-1,3], [2,2,1])
    add("side", [20,-1,-4], [2,2,1])
    add("pin", [0,0,-4], [.01,.01,.01])
    add("beacon", [0,3,-5.5], [1,1,1])
    save(source, dict(format=1, seed=210, assets=assets, scene=scene))
    run("pack", source, d/"optics")
    pack = d/"optics/pack.json"
    cam = dict(eye=[0,0,0], target=[0,0,-1], width=120, height=100, fov=90)
    save(d/"optics.json", cam)
    keys = [s["id"] for s in scene]
    report, none = observe([pack], cam, keys, [(60,50),(60,15),(0,0)], [[40,30,40,40]], image=False)
    assert none is None
    save(d/"optics/report.json", report)
    sensor, shutter, rear, side, pin, beacon = report["targets"]
    assert sensor["projectedPixels"] == 1600 and sensor["visibleRatio"] == 0
    assert sensor["status"] == "occluded" and sensor["occluders"] == [
        dict(id="shutter", asset="shutter", zone=None, pixels=1600)]
    assert shutter["visiblePixels"] == 1600 and shutter["projectedBox"] == [40,30,40,40]
    assert report["regions"][0]["hits"] == sensor["occluders"]
    assert [r["status"] for r in [rear,side,pin,beacon]] == ["clipped","outside","unsampled","visible"]
    assert [p["hit"] and p["hit"]["id"] for p in report["picks"]] == ["shutter","beacon",None]
    assert all(t["visibleRatio"] is None for t in (rear, side, pin))

    # At z=5.5 the front face is gone. Four clipped sides still reach
    # +/- 2*50/5.5 px around centre. Simply dropping crossing faces gives 34.
    clipped, _ = observe([pack], dict(cam, near=5.5), ["shutter","sensor"])
    front, back = clipped["targets"]
    assert front["visiblePixels"] == 36**2 and back["visiblePixels"] == 40**2 - 36**2
    clear, _ = observe([pack], dict(cam, near=6.1), ["shutter","sensor"])
    assert clear["targets"][0]["status"] == "clipped" and clear["targets"][1]["visibleRatio"] == 1
    # Two overlapping triangles in camera space, one at depth 4, one slanted.
    frame = Frame(dict(cam, width=101, height=101), [], 2, False)
    frame.draw(np.array([[[-1,-1,2],[5,-5,10],[0,5,10]],
                         [[-2,-2,4],[2,-2,4],[0,2,4]]], float), np.array([0,1]))
    # At centre the slanted depth is 5. Near top left its reciprocal
    # exceeds .25 even though linear interpolation would still give z > 4.
    assert frame.owner.reshape(101,101)[50,50] == 1
    assert frame.owner.reshape(101,101)[38,44] == 0

    args = [pack, "--camera", d/"optics.json", "--no-image"]
    cli(*args, "--watch", "missing", error="unknown target")
    cli(*args, "--region", "0", "0", "121", "100", error="outside camera")
    cli(*args, "--pick", "120", "0", error="outside camera")
    cli(*args, "-o", d/"optics", error="exists")
    for patch in [dict(fov=180), dict(near=0), dict(width=-1), dict(target=[0,0,0]),
                  dict(target=[0,1,0]), dict(height=1000000), dict(far=20)]:
        try:
            observe([pack], dict(cam, **patch))
        except ValueError:
            continue
        raise AssertionError(patch)
    observe([pack], dict(cam, target=[0,-1,0], up=[0,0,-1]))
    print("OK  same-colour full occlusion, clipped sides, outside, subpixel, perspective depth, bad cameras")

    style = d/"style.json"
    save(style, {"paths":{"shutter":{"external":"optics/slide","version":"3"}}})
    run("pack", source, d/"bound", style)
    incomplete = cli(d/"bound/pack.json", "--camera", d/"optics.json", "--no-image",
                     "--watch", "shutter", "--watch", "sensor", "-o", d/"unknown")
    assert not incomplete["complete"] and incomplete["missingCount"] == 1
    assert incomplete["targets"][0]["status"] == "unknown" and incomplete["targets"][0]["visibleRatio"] is None
    assert incomplete["targets"][1]["visiblePixels"] == 1600
    assert not (d/"unknown/view.png").exists()
    bad = read(pack)
    bad["meshes"][rows(bad)["shutter"]["mesh"]] = "meshes/absent.json"
    save(d/"optics/missing.json", bad)
    missing, _ = observe([d/"optics/missing.json"], cam, ["shutter"])
    assert not missing["complete"] and missing["targets"][0]["status"] == "unknown"
    bad["instances"][0]["parent"] = "sensor"
    save(d/"optics/bad.json", bad)
    cli(d/"optics/bad.json", "--camera", d/"optics.json", "--no-image", error="cyclic")
    print("OK  unresolved external and missing mesh explicitly reported, cyclic graph rejected")


def parent_chain(d):
    source = d/"relay.json"
    glass = dict(id="part", source="forge/block@1", params=dict(size=[1,1,1]))
    housing = dict(id="unit", size=[4,2,2],
                   children=[dict(id="glass", asset="part", position=[1,0,0])])
    pose = dict(id="relay", asset="unit", position=[0,0,-2], scale=2, yaw=90)
    doc = dict(format=1, seed=3, assets=[glass,housing], scene=[pose])
    save(source, doc)
    run("pack", source, d/"relay")
    pack = d/"relay/pack.json"
    hit = json.loads(run("find", source, "--id", "relay/glass"))
    np.testing.assert_allclose(load([pack])["relay/glass"].pose[:3,3], hit["worldPosition"], atol=1e-12)
    cam = dict(eye=[0,1,2], target=[0,1,-4], width=100, height=100, fov=90)
    keys = ["relay","relay/glass"]
    view, _ = observe([pack], cam, keys, [(50,50)])
    assert view["picks"][0]["hit"]["id"] == "relay/glass"
    assert all(t["visiblePixels"] == 400 for t in view["targets"])
    save(d/"replace.json", {"paths":{"relay":{"external":"glass/relay","version":"1"}}})
    run("pack", source, d/"replace", d/"replace.json")
    hidden, _ = observe([d/"replace/pack.json"], cam, keys)
    assert all(t["status"] == "unknown" for t in hidden["targets"])
    doc["scene"].append(dict(pose, id="copy"))
    save(d/"tie.json", doc)
    run("pack", d/"tie.json", d/"tie")
    tie, _ = observe([d/"tie/pack.json"], cam, keys, [(50,50)])
    assert tie["picks"][0]["tied"] and tie["tiedPixels"] == 400
    print("OK  yaw, inherited scale, replacement of parent, ambiguous coplanar hits")


def zones(d):
    world = "worlds/avenue.json"
    files = [Path(json.loads(run("world-pack", world, d/"zones", zone))["pack"])
             for zone in ("b01", "b02")]
    camera = dict(eye=[90,.48,10.6], target=[90,.48,9.2], width=320, height=180, fov=52)
    save(d/"zone-camera.json", camera)
    args = ["--camera", d/"zone-camera.json", "--source", world, "--watch", "b02/lights/mark1",
            "--watch", "b02/lights/mark1/shaft", "--watch", "b01/lights/mark1",
            "--pick", "160", "90", "--region", "158", "88", "4", "4"]
    report = cli(*files, *args, "-o", d/"street")
    again = cli(*reversed(files), *args, "--no-image")
    assert report == dict(again, packs=report["packs"])
    group, shaft, other = report["targets"]
    assert group["visiblePixels"] > shaft["visiblePixels"] > 0 and other["status"] == "outside"
    assert group["visibleRatio"] == 1 and shaft["occluders"][0]["id"] == "lights/mark1/socket"
    picked = report["picks"][0]["hit"]
    assert picked["zone"] == "b02" and picked["id"] == "lights/mark1/shaft"
    assert report["regions"][0]["hits"] == [dict(picked, pixels=16)]
    hit = json.loads(run(*picked["find"]))["instance"]
    np.testing.assert_allclose(hit["worldPosition"], [90,.14,9.2])
    run(*picked["focus"], d/"lamp")
    assert read(d/"lamp/context.json")["focus"]["selected"]["id"] == picked["id"]
    cli(files[0], files[0], *args, "--no-image", error="distinct world zones")

    # A lamp across the zone boundary obscures a different lamp. Dropping
    # the foreground zone would give an overly optimistic answer.
    save(d/"across.json", dict(camera, eye=[58,1.25,4.17], fov=45))
    across = ["--camera", d/"across.json", "--watch", "b02/lights/mark1", "--source", world]
    blocked = cli(*files, *across, "-o", d/"across")["targets"][0]
    alone = cli(files[1], *across, "--no-image")["targets"][0]
    assert blocked["status"] == "occluded" and alone["visiblePixels"] > 0
    assert alone["projectedPixels"] == blocked["projectedPixels"]
    blocker = blocked["occluders"][0]
    assert blocker["zone"] == "b01" and blocker["id"] == "lights/mark7/glass"
    assert json.loads(run(*blocker["find"]))["zone"] == "b01"
    print("OK  rotated world, reversed packs, subtree, cross-zone occlusion, world-find and world-focus")


def obj_view(folder, camera, pack):
    """Rebuild the comparison from OBJ. Cross-check every face against the pack."""
    vertices, faces = obj(folder)
    triangles = np.asarray(vertices)[np.asarray(faces)-1]
    table = load([pack])
    cursor = 0
    for node in read(pack)["instances"]:
        item = table[node["id"]]
        if item.mesh is None:
            continue
        points, colors, _, indices = item.mesh
        world = np.einsum("ij,kj->ik", points, item.pose[:3,:3]) + item.pose[:3,3]
        part = triangles[cursor:cursor+len(indices)]
        np.testing.assert_allclose(world[indices], part[:,:,:3], atol=1e-10)
        np.testing.assert_allclose(colors[indices], linear(part[:,:,3:]), atol=1e-10)
        cursor += len(indices)
    assert cursor == len(faces)
    xyz = triangles[:,:,:3]
    normal = np.cross(xyz[:,1]-xyz[:,0], xyz[:,2]-xyz[:,0])
    normal /= np.linalg.norm(normal, axis=1)[:,None]
    sun = np.einsum("ij,j->i", normal, unit(np.array([-.45,.84,.32])))
    rgb = linear(triangles[:,:,3:]) * (.52+.63*np.maximum(sun,0))[:,None,None]
    frame = Frame(camera, [], 1, True)
    view = np.einsum("ijk,lk->ijl", xyz-frame.eye, frame.axes)
    frame.draw(np.concatenate([view,rgb], axis=2), np.zeros(cursor, int))
    return frame.rgb.reshape(frame.height, frame.width, 3)


def entrance(d):
    source = "examples/market.json"
    original = (ROOT/source).read_bytes()
    sign = "middle/front/shopSign"
    camera = dict(eye=[-4,1.6,5.8], target=[0,2.05,-1.4], fov=52, width=640, height=360, near=.05)
    save(d/"camera.json", camera)
    args = ["--camera", d/"camera.json", "--watch", sign, "--pick", "320", "180"]
    run("pack", source, d/"base")
    base = d/"base/pack.json"
    before = cli(base, *args, "--source", source, "-o", d/"before")
    assert before["complete"] and before == read(d/"before/report.json")
    args[1] = d/"before/camera.json"
    start = before["targets"][0]
    assert start["visibleRatio"] < .1
    blocker = start["occluders"][0]
    assert blocker["id"] == before["picks"][0]["hit"]["id"]
    hit = json.loads(run(*blocker["find"]))
    save(d/"find.json", hit)
    assert hit["source"] == "studio/stall@1"
    counter = hit["id"]+"/counter"
    assert hit["trace"]["overrideIds"] == [counter]
    assert rows(read(base))[counter]["params"]["color"] == [247,171,50]
    run(*blocker["focus"], d/"work")
    plan = [dict(id=name, edit={".":dict(clearance=value)})
            for name, value in [("mid",1.38),("high",1.64),("over",1.9)]]
    save(d/"plan.json", plan)
    save(d/"work/intent.json", dict(goal="从入口看见商铺招牌，保留黄柜台", camera=camera))
    batch = d/"batch"
    index = json.loads(run("focus-options", d/"work", d/"plan.json", batch))
    assert [bad["id"] for bad in index["rejected"]] == ["over"]
    trials = []
    for choice in index["candidates"]:
        assert choice["preserved"] == [counter] and not choice["movedEdits"]
        assert choice["outside"] == 399 and choice["changed"] == 1
        folder = d/choice["id"]
        folder.mkdir()
        recipe = folder/"trial.json"
        run("focus-apply", batch/choice["round"], recipe)
        run("pack", recipe, folder)
        pack = folder/"pack.json"
        unchanged(rows(read(base)), rows(read(pack)), {hit["id"]})
        report = cli(pack, *args, "--no-image", "-o", folder/"measure")
        target = report["targets"][0]
        assert report["complete"] and target["projectedPixels"] == start["projectedPixels"]
        trials.append(dict(id=choice["id"], pixels=target["visiblePixels"], ratio=target["visibleRatio"],
                           triangles=report["triangles"], clearance=rows(read(pack))[hit["id"]]["params"]["clearance"]))
    # Policy belongs to the caller. Maximise actual sign coverage, break ties by cost.
    chosen = max(trials, key=lambda row: (row["ratio"], -row["triangles"]))
    assert chosen["ratio"] > .7 and chosen["ratio"] > start["visibleRatio"]
    selected = batch/"rounds"/chosen["id"]
    run("focus-apply", selected, d/"selected.json")
    run("pack", d/"selected.json", d/"final")
    final = d/"final/pack.json"
    assert read(final) == read(d/chosen["id"]/"pack.json")
    after = cli(final, *args, "--source", d/"selected.json", "-o", d/"after")
    assert after["camera"] == before["camera"] and after["complete"]
    assert after["targets"][0]["visiblePixels"] == chosen["pixels"]
    assert after["picks"][0]["hit"]["id"] == sign
    again = cli(final, *args, "--source", d/"selected.json", "-o", d/"again")
    assert again == after and (d/"again/view.png").read_bytes() == (d/"after/view.png").read_bytes()
    assert (ROOT/source).read_bytes() == original
    left = obj_view(selected/"before", camera, base)
    right = obj_view(selected/"after", camera, final)
    Image.fromarray(np.concatenate([left,right], axis=1)).save(d/"compare.png")
    summary = dict(occluder=hit["id"], projected=start["projectedPixels"], before=start["visiblePixels"],
                   trials=trials, selected=chosen["id"], unchanged=after["instances"]-1, preserved=counter)
    save(d/"selection.json", summary)
    print("OK  entrance", json.dumps(summary))


def route(d):
    key = "middle/front/shopSign"
    common = dict(target=[0,2.05,-1.4], width=320, height=180, fov=52)
    views = [dict(common, name="入口", eye=[-4,1.6,5.8]),
             dict(common, name="台阶", eye=[-3.8,3,5.35]),
             dict(common, name="通道", eye=[0,1.6,4])]
    save(d/"views.json", dict(views=views))
    args = ["--before", d/"base/pack.json", "--after", d/"final/pack.json",
            "--watch", key, "--views", d/"views.json"]
    report = cli(*args, "-o", d/"route", script="sightline.py")
    assert report == read(d/"route/report.json")
    assert report["improved"] == ["入口"] and report["regressed"] == ["台阶"]
    assert report["unchanged"] == ["通道"] and not report["uncertain"]
    steps = report["views"][1]["after"]
    assert steps["visiblePixels"] == 0 and steps["occluders"][0]["id"] == "market/row/r0c1"
    for row in report["views"]:
        for side in ("before", "after"):
            with Image.open(d/"route"/row[side].pop("image")) as im:
                assert im.size == (320,180)
    assert cli(*args, script="sightline.py") == report
    save(d/"duplicates.json", dict(views=[views[0]]*2))
    cli(*args[:-1], d/"duplicates.json", script="sightline.py", error="unique")
    cli(*args, "-o", d/"route", script="sightline.py", error="exists")

    cam = dict(read(d/"optics.json"), name="bench")
    base = Scene([d/"optics/pack.json"])
    missing = Scene([d/"bound/pack.json"])
    failures = {}

    def check(first, second, target, reason, spec=cam):
        result = compare(first, second, target, [spec])
        assert result["uncertain"] == [spec["name"]], result
        row = result["views"][0]
        assert reason in row["reasons"], row
        failures[reason] = row
        return row

    # Hiding a missing foreground mesh must not look like a successful edit.
    row = check(base, missing, "sensor", "after:missingModels")
    assert row["after"]["visiblePixels"] > row["before"]["visiblePixels"]
    check(base, missing, "shutter", "after:unknown")
    check(base, base, "pin", "before:unsampled")
    check(base, base, "side", "before:outside")
    check(base, base, "rear", "before:clipped")
    check(base, base, "shutter", "before:nearClipped", dict(cam, near=5.5))
    check(base, base, "sensor", "before:screenClipped", dict(cam, width=30))
    check(base, [d/"relay/pack.json"], "sensor", "after:missingTarget")
    check([d/"relay/pack.json"], [d/"tie/pack.json"], "relay", "after:tiedPixels",
          dict(cam, eye=[0,1,2], target=[0,1,-4]))
    check([d/"zones/pack-b01.json", d/"zones/pack-b02.json"], [d/"zones/pack-b02.json"],
          "b02/lights/mark1", "zonesChanged", dict(read(d/"across.json"), name="across"))
    # Shift exactly one pixel at the front face. Equal counts are not equal masks.
    moved = read(d/"bench.json")
    moved["scene"][0]["position"][0] += .2
    save(d/"moved.json", moved)
    run("pack", d/"moved.json", d/"moved")
    row = check(base, [d/"moved/pack.json"], "sensor", "projectionChanged")
    assert row["before"]["projectedPixels"] == row["after"]["projectedPixels"] == 1600
    assert "targetGeometryChanged" in row["reasons"]
    save(d/"uncertain.json", failures)
    print("OK  route improves entrance, loses steps, preserves aisle, rejects misleading changes")


def verify(d):
    optical_bench(d)
    parent_chain(d)
    zones(d)
    entrance(d)
    route(d)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    subprocess.run(["moon","build","--target","native","--debug"], cwd=ROOT, check=True)
    if args.keep:
        args.keep.mkdir()
        verify(args.keep)
    else:
        with TemporaryDirectory() as temp:
            verify(Path(temp))
