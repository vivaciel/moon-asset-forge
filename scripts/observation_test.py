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
from observe import Scene, brief_observation, load, observe, linear
from perspective import Frame, unit
from sightline import brief_sightline, compare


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
    assert brief_observation(clipped)["targets"][0]["nearClipped"]
    assert brief_observation(report)["picks"][-1]["hit"] is None
    assert brief_observation(report)["regions"][0]["hits"][0]["id"] == "shutter"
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
    short = brief_observation(incomplete)
    assert not short["complete"] and short["missing"] == incomplete["missing"]
    assert short["targets"][0]["status"] == "unknown" and short["targets"][0]["unresolved"]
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
    short = brief_observation(tie)
    assert short["picks"][0]["tied"] and short["targets"][0]["tiedPixels"] == short["tiedPixels"] == 400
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
    short = cli(*files, *args, "--brief")
    assert short["picks"][0]["hit"] == dict(zone="b02", id="lights/mark1/shaft")
    assert "find" not in json.dumps(short) and short["targets"][2]["status"] == "outside"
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
    part = cli(files[1], *across, "--no-image")
    alone = part["targets"][0]
    assert blocked["status"] == "occluded" and alone["visiblePixels"] > 0
    assert alone["projectedPixels"] == blocked["projectedPixels"]
    assert read(d/"across/report.json")["coverage"]["status"] == "covered"
    assert part["coverage"]["missingZones"] == ["b01"]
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
    short = cli(*args, "--brief", "--no-image", "-o", d/"summary", script="sightline.py")
    assert read(Path(short.pop("details"))) == report and not list((d/"summary").glob("*.png"))
    assert short == brief_sightline(report)
    assert short["improved"] == ["入口"] and short["regressed"] == ["台阶"] and short["unchanged"] == ["通道"]
    assert short["pixels"]["台阶"] == [271, 330, 0, 330]
    assert short["mainOccluder"]["台阶"] == steps["occluders"][0]
    save(d/"summary/brief.json", short)
    save(d/"duplicates.json", dict(views=[views[0]]*2))
    cli(*args[:-1], d/"duplicates.json", script="sightline.py", error="unique")
    cli(*args, "-o", d/"route", script="sightline.py", error="exists")

    cam = dict(read(d/"optics.json"), name="bench")
    base = Scene([d/"optics/pack.json"])
    missing = Scene([d/"bound/pack.json"])
    # A colour change can pass every visibility check. Keep the scope explicit.
    tint = dict(id="shutter", asset="shutter", params=dict(color=[207,44,90]))
    save(d/"tinted.json", dict(read(d/"bench.json"), edits=[tint]))
    run("pack", d/"tinted.json", d/"tinted")
    tinted = Scene([d/"tinted/pack.json"])
    assert not np.array_equal(observe(base, cam)[1], observe(tinted, cam)[1])
    walk = [dict(cam, name=f"walk{i}", eye=[i*.05,0,0]) for i in range(8)]
    counts = compare(base, tinted, "shutter", walk)
    compact = brief_sightline(counts)
    assert compact["scope"] == "visible pixel counts only"
    assert compact["unchanged"] == list(compact["pixels"]) == [spec["name"] for spec in walk]
    assert len(json.dumps(compact)) < len(json.dumps(counts)) / 5
    save(d/"summary/walk.json", compact)
    print("OK  brief and full reports agree on eight unchanged counts despite visible recolouring")

    failures = {}

    def check(first, second, target, reason, spec=cam):
        result = compare(first, second, target, [spec])
        assert result["uncertain"] == [spec["name"]], result
        row = result["views"][0]
        assert reason in row["reasons"], row
        short = brief_sightline(result)
        assert short["uncertain"] == [spec["name"]]
        issues = short["issues"][spec["name"]]
        assert issues["reasons"] == row["reasons"]
        if reason == "after:tiedPixels":
            assert issues["after"]["tiedPixels"] == row["after"]["tiedPixels"] > 0
        if reason == "after:missingModels":
            assert not short["complete"] and short["after"]["missing"] == result["after"]["missing"]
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



def zone_coverage(d):
    # Reproduce a misleading 5,886/5,886 reading from the far pack alone.
    home = d / "coverage"
    home.mkdir()
    world, camera, views = (home / f"{name}.json" for name in ("world", "camera", "views"))
    spec = dict(eye=[1, 1.6, 4], target=[15, 2, 4], fov=52, width=640, height=360, near=.05)
    save(camera, spec)
    save(views, dict(views=[dict(spec, name="gate"), dict(spec, name="past", near=12)]))
    entries = []

    def add_box(name, x, z, width, size, local, yaw=0, scale=1, depth=8):
        save(home / (name+".json"), dict(
            format=1, seed=44, assets=[dict(id="wall", source="forge/block@1", params=dict(size=size))],
            scene=[dict(id="item", asset="wall", position=local)]))
        entries.append(dict(id=name, width=width, depth=depth, recipe=name+".json",
                            position=[x, 0, z], yaw=yaw, scale=scale))

    add_box("near", 0, 0, 10, [1, 4, 4], [6, 0, 4])
    add_box("far", 10, 0, 10, [1, 4, 2], [5, 0, 4])
    save(world, dict(format=1, seed=2, zones=entries))
    far = Path(json.loads(run("world-pack", world, home/"rt", "far"))["pack"])
    args = ["--camera", camera, "--watch", "far/item"]
    local = cli(far, *args, "--no-image")
    assert local["coverage"] == {"status": "unknown", "reason": "worldNotProvided"}
    alone = cli(far, *args, "--source", world, "-o", home/"one")
    assert alone["targets"][0]["visiblePixels"] == alone["targets"][0]["projectedPixels"] == 5886
    assert alone["complete"] and alone["coverage"]["status"] == "missing"
    assert alone["coverage"]["missingZones"] == ["near"]
    assert alone == cli(far, *args, "--world", world, "--no-image")
    short = cli(far, *args, "--world", world, "--brief", "--no-image", "-o", home/"summary")
    assert short["complete"] and short["coverage"] == alone["coverage"]
    assert read(Path(short.pop("details"))) == alone and short == brief_observation(alone)
    cmd = [home/"rt" if a == "NEW" else a for a in alone["coverage"]["load"]]
    near = Path(json.loads(run(*cmd))["pack"])
    both = cli(far, near, *args, "--world", world, "-o", home/"two")
    assert both["complete"] and both["coverage"]["status"] == "covered"
    target = both["targets"][0]
    assert target["visiblePixels"] == 0 and target["projectedPixels"] == 5886
    hit = target["occluders"][0]
    assert (hit["zone"], hit["id"], hit["pixels"]) == ("near", "item", 5886)
    assert json.loads(run(*hit["find"]))["zone"] == "near"

    route_args = ["--before", far, "--after", far, "--watch", "far/item", "--views", views]
    report = cli(*route_args, "--world", world, script="sightline.py")
    save(home/"route.json", report)
    assert report["uncertain"] == ["gate"] and report["unchanged"] == ["past"]
    assert report["views"][0]["reasons"] == ["before:missingZones", "after:missingZones"]
    assert report["views"][1]["after"]["coverage"]["status"] == "covered"
    cli(*route_args, "--before-world", world, script="sightline.py", error="supply both")
    short = cli(*route_args, "--brief", "--world", world, script="sightline.py")
    assert short["coverageByView"]["gate"]["before"] == alone["coverage"]
    assert short["issues"]["gate"]["reasons"] == report["views"][0]["reasons"]
    assert short["coverageByView"]["past"]["after"]["status"] == "covered"
    local_route = cli(*route_args, "--brief", script="sightline.py")
    assert local_route["coverage"] == local["coverage"] and local_route["unchanged"] == ["gate", "past"]

    # No loaded models from the zone beyond the target, or outside its
    # small projected box, are needed. A rotated and scaled near zone
    # contains a real wall off the target sight line.
    entries.pop(0)
    entries += [dict(entries[0], id="distant", position=[20,0,0]),
                dict(entries[0], id="side", position=[0,0,8])]
    add_box("offside", 0, 8, 4, [.5, 2, .5], [3.5, 0, 3], yaw=90, scale=2, depth=5)
    entries[-1]["id"] = "near"
    clear = home/"clear.json"
    save(clear, dict(format=1, seed=2, zones=entries))
    off = Path(json.loads(run("world-pack", clear, home/"off", "near"))["pack"])
    free, _ = observe([far, off], spec, ["far/item"], image=False, world=clear)
    assert free["coverage"]["status"] == "covered" and free["targets"][0]["visiblePixels"] == 5886
    save(home/"clear-report.json", free)
    skipped, _ = observe([far], spec, ["far/item"], image=False, world=clear)
    assert skipped["coverage"]["missingZones"] == ["near"]
    # A missing model is distinct from missing zone coverage.
    damaged = read(off)
    damaged["meshes"] = {key: "meshes/missing.json" for key in damaged["meshes"]}
    save(home/"damaged.json", damaged)
    partial, _ = observe([far, home/"damaged.json"], spec, ["far/item"], image=False, world=clear)
    assert not partial["complete"] and partial["coverage"]["status"] == "covered"
    route = compare([far, home/"damaged.json"], [far, off], "far/item", [dict(spec, name="gate")], world=clear)
    assert route["uncertain"] == ["gate"] and "before:missingModels" in route["views"][0]["reasons"]
    change = compare([far, near], [far, off], "far/item", [dict(spec, name="gate")],
                     before_world=world, after_world=clear)
    assert change["improved"] == ["gate"]
    stale = compare([far, near], [far, off], "far/item", [dict(spec, name="gate")], world=world)
    assert stale["uncertain"] == ["gate"]
    assert stale["views"][0]["after"]["coverage"]["reason"] == "zoneMismatch"
    assert brief_sightline(stale)["coverageByView"]["gate"]["after"]["reason"] == "zoneMismatch"

    # Two failures at the tail of a long route must survive summarisation.
    small = dict(spec, width=128, height=72)
    cameras = [dict(small, name=f"view-{i}", eye=[11,1.6,4], fov=80) for i in range(126)]
    cameras.extend([dict(small, name="off", target=[-15,1.8,4]), dict(small, name="loss")])
    save(home/"walk.json", dict(views=cameras))
    long_args = ["--watch", "far/item", "--views", home/"walk.json", "--brief", "--no-image"]
    short = cli("--before", off, far, "--after", near, far, "--before-world", clear,
                "--after-world", world, *long_args, "-o", home/"long", script="sightline.py")
    full = read(Path(short["details"]))
    assert short["total"] == len(full["views"]) == 128 and short["omitted"] == 125
    assert short["counts"] == dict(regressed=1, uncertain=1, improved=0, unchanged=126)
    assert short["regressed"] == full["regressed"] == ["loss"]
    assert short["uncertain"] == full["uncertain"] == ["off"]
    assert short["mainOccluder"]["loss"]["zone"] == "near"
    assert short["coverageCounts"]["after"] == dict(covered=127, unknown=1)
    assert short["issues"]["off"]["reasons"] == full["views"][-2]["reasons"]
    assert len(json.dumps(short, separators=(",", ":"))) < 1800
    save(home/"long/brief.json", short)
    # A missing neighbour follows an earlier uncertainty of a different kind.
    cameras.extend(dict(small, name=f"extra-{i}") for i in range(32))
    missing = brief_sightline(compare([far], [far], "far/item", cameras, world=world))
    assert missing["counts"]["uncertain"] == 34 and missing["reasonCounts"]["before:missingZones"] == 33
    assert missing["coverageByView"]["loss"]["before"]["missingZones"] == ["near"]
    assert missing["uncertain"] == ["off", "loss"] and len(missing["pixels"]) == 3
    print("OK  long routes retain tail regression, uncertainty, missing zone and exact route counts")

    # The centre ray misses this thin zone. Some target pixels still cross it.
    entries[-1] = dict(id="strip", width=10, depth=.2, recipe="strip.json", position=[0,0,4.3])
    strip = home/"strip.json"
    save(strip, dict(format=1, seed=2, zones=entries))
    edge, _ = observe([far], spec, ["far/item"], image=False, world=strip)
    assert edge["coverage"]["missingZones"] == ["strip"]
    outside, _ = observe([far], dict(spec, target=[0,1.6,4]), ["far/item"], image=False, world=strip)
    assert outside["coverage"]["status"] == "unknown"
    bad = home/"bad.json"
    for extra, message in [(entries[0], "duplicate zone"), (dict(entries[0], id="dup"), "zone overlap"),
                           (dict(entries[0], yaw=10), "invalid zone bounds")]:
        save(bad, dict(format=1, seed=2, zones=[entries[0], extra]))
        cli(far, *args, "--world", bad, "--no-image", error=message)
    bad.write_text('{"zones":[],"zones":[]}')
    cli(far, *args, "--source", bad, "--no-image", error="duplicate field")
    print("OK  missing near zone flagged at 5886/5886, loaded 0/5886, clear 5886/5886, "
          "route uncertainty, partial rays, near clip, rotated scale, mismatched world")


def verify(d):
    optical_bench(d)
    parent_chain(d)
    zones(d)
    zone_coverage(d)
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
