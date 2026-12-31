"""Read exported surfaces and their attached objects without using the SDK."""
import argparse
from copy import deepcopy
import json
from math import dist
from pathlib import Path
import shlex
from shutil import copyfile
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, obj, read, rows, run, save
from sweep_test import volume


def mean(points):
    return [sum(axis) / len(points) for axis in zip(*points)]


def direction(p, q):
    return [(b - a) / dist(p, q) for a, b in zip(p, q)]


def query(call, source, name, coords):
    args = [str(x) for point in coords for x in point]
    frames = call("surface", source, name, *args)["frames"]
    assert [f["at"] for f in frames] == coords
    return frames


def point(p, u, v):
    width = p["span"] * (1 - p["taper"] * (2*v - 1)**2)
    bend = (1-v) * p["backLift"] + v * p["lift"]
    return [(u-.5) * width, p["thickness"] + p["rise"] * (1-v)**2 + (2*u-1)**2 * bend,
            (v-.5) * p["depth"]]


def shell(d, p, scale=1):
    # Weld by actual OBJ coordinates, including coincident vertices at colour seams.
    vertices, faces = obj(d)
    pts = [v[:3] for v in vertices]
    n, m = p["stepsU"], p["stepsV"]
    count = (n+1) * (m+1)
    end = 2 * count + 8 * (n+m)
    triangles = [tuple(tuple(pts[i-1]) for i in f) for f in faces[:4*(n*m+n+m)]]
    observed = volume(triangles)  # every directed edge exactly once
    widths = [2*point(p, 1, i/m)[0] for i in range(m+1)]
    expected = sum((a+b)/2 for a, b in zip(widths, widths[1:])) * p["depth"] / m * p["thickness"]
    assert abs(observed - expected * scale**3) < 1e-9
    assert all([round(255*c) for c in v[3:]] == p["edgeColor"] for v in vertices[2*count:end])
    assert all(x in pts[:2*count] for x in pts[2*count:end])
    return pts[:count], pts[end:]


def measure(d, call, source, folder):
    stats = call("build", source, folder)
    nodes = rows(read(d/folder/"layout.json"))
    p = nodes["roof"]["params"]
    n, m = p["stepsU"], p["stepsV"]
    grid, items = shell(d/folder, p)
    # Verify the full lattice and the independent analytic frame on the interior.
    for i, actual in enumerate(grid):
        expected = point(p, (i % (n+1))/n, (i // (n+1))/m)
        expected[1] += 1
        assert dist(actual, expected) < 1e-10
    tiles = [[(i+.5)/8, (j+.5)/4] for j in range(4) for i in range(8)]
    frames = query(call, source, "roof", tiles + [[.125,1], [.875,1]])
    center, tilt, chord = [], [], []
    for i, (u, v) in enumerate(tiles):
        q = frames[i]
        eps = 1e-5
        for key, a, b in (("du", eps, 0), ("dv", 0, eps)):
            numeric = direction(point(p, u-a, v-b), point(p, u+a, v+b))
            assert dist(q[key], numeric) < 1e-8
        # Each tile has nine transverse rings. Check the bottom centroid
        # and the true base-to-cap direction, independent of layout rotations.
        tile = items[36*i:36*(i+1)]
        base, cap = [mean([x for j, x in enumerate(tile) if j % 4 // 2 == k]) for k in (0,1)]
        center.append(dist(base, q["world"]["position"]))
        tilt.append(dist(direction(base, cap), q["worldNormal"]))
        assert dist(direction(tile[0], tile[-4]), q["worldDu"]) < 1e-10
        # At 8x4 each centre is on the diagonal of a cell, at 16x8 or
        # finer it is a real knot. Compare with the actual triangular mesh.
        if (n,m) == (8,4):
            k = (i//8)*(n+1) + i%8
            facet = mean([grid[k],grid[k+n+2]])
        else:
            facet = grid[round(v*m)*(n+1)+round(u*n)]
        chord.append(dist(base,facet))
    lamp_errors = []
    for i, q in enumerate(frames[-2:]):
        lamp = items[-16+8*i:][:8]
        low, high = mean(lamp[:4]), mean(lamp[4:])
        lamp_errors.append(dist(high,q["world"]["position"]))
        assert dist(high,grid[m*(n+1)+round(q["at"][0]*n)]) < 1e-10
        assert dist(direction(low,high), [0,1,0]) < 1e-12
    assert max(center + tilt + lamp_errors) < 1e-10
    if (n,m) == (8,4):
        assert abs(max(chord) - .0330078125) < 1e-10
    else:
        assert max(chord) < 1e-10
    print(f"{folder:10} {stats['triangles']} triangles, seam 0, lamp {max(lamp_errors):.3g} m, "
          f"tile {max(center):.3g} m, normal {max(tilt):.3g}, chord {max(chord):.5g} m")
    return nodes


def hull(d, call, src):
    # Same panel and surface placement, now a tapered hull with two rows of studs.
    doc = deepcopy(src)
    doc["assets"][0]["params"].update(span=2.8, depth=5, rise=0, backLift=.85, lift=.95,
                                      taper=.72, stepsU=16, stepsV=24)
    doc["assets"][2].update(id="stud", params={"size":[.04,.02,.04]})
    doc["assets"].append(dict(id="assembly", size=[14,10,14], anchor=[.5,.2,.3], children=[
        dict(id="rivets", asset="stud", mount="hull", orient="surface",
             stations={"count":[2,7], "from":[.0625,.125], "to":[.9375,.875]}),
        dict(id="hull", asset="skin", position=[0,4,0], yaw=31, pitch=15, scale=1.2)]))
    doc["scene"] = [dict(id="boat", asset="assembly", position=[2,0,3], yaw=-35, pitch=8, scale=1.1)]
    save(d/"boat.json", doc)
    call("build", "boat.json", "boat")
    params = doc["assets"][0]["params"]
    grid, items = shell(d/"boat", params, 1.2 * 1.1)
    coords = [[u,v/8] for v in range(1,8) for u in [.0625,.9375]]
    frames = query(call,"boat.json","boat/hull",coords)
    gaps = []
    for i, q in enumerate(frames):
        box = items[8*i:8*i+8]
        low, high = mean(box[:4]), mean(box[4:])
        u,v = q["at"]
        assert dist(q["local"]["position"], point(params,u,v)) < 1e-10
        assert dist(q["dv"], direction(point(params,u,v-1e-5), point(params,u,v+1e-5))) < 1e-8
        gaps.append(dist(low,grid[round(v*24)*17 + round(u*16)]))
        assert dist(q["world"]["position"],low) < 1e-10
        assert dist(direction(low,high), q["worldNormal"]) < 1e-10
        assert dist(direction(box[0],box[1]), q["worldDu"]) < 1e-10
    assert max(gaps) < 1e-10
    slot = dict(frames[2]["world"], key="chosen")
    doc["scene"].append(dict(id="external", asset="stud", slots=[slot]))
    save(d/"slots.json", doc)
    hit = call("find","slots.json","--id","external/chosen")
    assert dist(hit["worldPosition"], slot["position"]) < 1e-10
    doc["assets"][0]["params"]["span"] = 40
    save(d/"wide.json",doc)
    run("check","wide.json",cwd=d,error="boat/hull: surface exceeds group size")
    print(f"boat       {len(gaps)} nested studs, max base gap {max(gaps):.3g} m, world slot replayed")


def replan(d, call, source, record):
    # Keep an unrelated sibling as a control. Rebuild through two changes,
    # one to the asset defaults and one to the host instance after binding.
    doc = deepcopy(source)
    doc["scene"].append(dict(id="fixed", asset="lamp", position=[5,0,4], yaw=39, scale=1.6))
    baseline = None
    for i, change in enumerate(({}, dict(lift=.2), dict(span=5.3,lift=1.4))):
        if i == 1:
            doc["assets"][0]["params"].update(change)
        if i == 2:
            doc["edits"] = [dict(id="roof",asset="skin",params=change)]
        file = f"replan{i}.json"
        save(d/file,doc)
        result = call("rebuild",record,file,f"retained{i}","--follow-mount")
        assert result["ok"] and result["complete"]
        record = result["record"]
        data = rows(read(d/result["pack"]))
        if baseline is not None:
            assert data["fixed"] == baseline["fixed"]
            assert data["lamps/east"]["mesh"] == baseline["lamps/east"]["mesh"]
            assert data["lamps/east"]["position"] != baseline["lamps/east"]["position"]
        baseline = data
        q = query(call,result["copy"],"roof",[[.875,1]])[0]
        p = data["roof"]["params"]
        top = point(p,.875,1)
        top[1] += 1
        assert dist(q["world"]["position"],top) < 1e-10
    # Automatic keys refer to actual coordinates. If the sample disappears,
    # an old direct edit cannot fall through to another index.
    doc = deepcopy(source)
    doc["edits"] = [dict(id="tiles/u0.0625v0.125",asset="tile",params=dict(color=[9,3,4]))]
    doc["scene"][1]["stations"]["count"] = [3,2]
    save(d/"fewer.json",doc)
    assert call("find","fewer.json","--id",doc["edits"][0]["id"])["params"]["color"] == [9,3,4]
    doc["scene"][1]["stations"]["count"] = [1,2]
    save(d/"fewer.json",doc)
    run("check","fewer.json",cwd=d,error="stale target tiles/u0.0625v0.125")
    print("OK  asset and instance reshaping, unrelated sibling unchanged, vanished UV edit rejected")


def guards(d, call, source, record):
    target = "lamps/east"
    for case in ("missing", "moved", "side", "offset", "lift", "different"):
        doc = deepcopy(source)
        station = doc["scene"][2]["stations"][-1]
        if case == "missing":
            station["key"] = "new"
        elif case == "moved":
            station["at"][1] = .99
        elif case == "side":
            station["orient"] = "surface"
        elif case == "offset":
            station["offset"] = [0,.03,0]
        elif case == "lift":
            station["lift"] = .02
        else:
            doc["scene"].append(dict(doc["scene"][0],id="other"))
            doc["scene"][2]["mount"] = "other"
        save(d/"bad.json", doc)
        issue = call("rebuild",record,"bad.json","reject-"+case,"--follow-mount")
        assert not issue["ok"] and issue["issues"][0]["id"] == target
        rejected = d/("reject-"+case)
        assert not (rejected/"record.json").exists()
        assert read(rejected/"result.json") == doc
    for stations, error in [
        ({"count":[1,2.1]}, "integer"), ({"count":[20000,2]}, "budget"),
        ({"count":[3,1],"from":[.6,0],"to":[.2,.5]}, "interval"),
        ({"count":[2,1],"to":1}, "pairs"), ({"count":[2]}, "pairs"),
        ([dict(key="x",at=[0,1])]*2, "duplicate"),
        ([dict(key="x",at=[0,1]),dict(key="y",at=.1)], "mix"),
        ([dict(key="x",at=[1,2])], "at[1]"), ([dict(key="x",at=[1])], "[u,v]"),
        ([dict(key="x",at=[0,1],orient="path")], "orient")]:
        doc = deepcopy(source)
        doc["scene"][2]["stations"] = stations
        save(d/"invalid.json", doc)
        run("check","invalid.json",cwd=d,error=error)
    for field, value in (("span",0), ("depth",-4), ("stepsU",1), ("stepsV",129), ("taper",1)):
        doc = deepcopy(source)
        doc["assets"][0]["params"][field] = value
        save(d/"invalid.json",doc)
        run("check","invalid.json",cwd=d,error=field)
    for args, error in [(("roof","0"),"pairs"),(("roof","0","1.2"),"roof.v"),
                        (("lamps/east","0","0"),"surface provider")]:
        run("surface","a.json",*args,cwd=d,error=error)
    print("OK  invalid samples, grid and shape budgets, wrong or lost bindings kept off the original")


def verify(d):
    def call(*args):
        return json.loads(run(*args,cwd=d))

    card = call("surface","--help")
    outputs = {}
    for k in ("start","shape","sample","save","adjust","edit","follow"):
        for command in card[k].split(" && "):
            args = shlex.split(command)
            assert args.pop(0) == "forge"
            if ">" in args:
                save(d/args[-1],call(*args[:-2]))
            else:
                outputs[k] = call(*args)
    source = read(d/"a.json")
    # The original roof must still replay without opting into cloth geometry.
    defaults = {k:v["default"] for k,v in outputs["shape"]["params"].items()}
    for key in ("folds", "foldDepth", "sag"):
        assert defaults.pop(key) is None
    assert source["assets"][0]["params"] == defaults
    assert outputs["edit"]["changed"] == outputs["follow"]["mountTargets"] == 1
    assert outputs["follow"]["complete"]
    assert call("pack","a.json","model")["prototypes"] == 3
    target, record = "lamps/east", "final/record.json"
    assert not call("rebuild",record,"a.json","strict")["ok"]
    before = measure(d,call,"a.json","base")
    after = measure(d,call,"final/result.json","new")
    assert before.keys() == after.keys()
    for name in before:
        assert before[name]["seed"] == after[name]["seed"]
        if name != "roof":
            assert before[name]["position"] != after[name]["position"]
    assert dist(after[target]["position"],[1.875,1.22625,1]) < 1e-10
    for raw, approved in (("b","final"),("model","live")):
        a,b = [rows(read(d/name/"pack.json")) for name in (raw,approved)]
        assert [k for k in a if a[k] != b[k]] == [target]
        assert b[target]["params"]["color"] == [36,161,170]
    for n in (16,8):
        doc = deepcopy(source)
        doc["assets"][0]["params"].update(stepsU=n,stepsV=n//2)
        file = f"detail{n}.json"
        save(d/file,doc)
        result = measure(d,call,file,f"detail{n}")
        assert all(v == result[k] for k,v in before.items() if k!="roof")
        assert result["roof"]["sockets"] == before["roof"]["sockets"]
        assert result["roof"]["size"] == before["roof"]["size"]
    # Reorder and insert a named station with its own normal offset. All
    # existing nodes including the accepted east lamp keep every field.
    revised = deepcopy(source)
    points = revised["scene"][2]["stations"]
    points.reverse()
    points.insert(1,dict(key="mid",at=[.25,.75],orient="surface",offset=[0,.06,0],lift=.03))
    save(d/"revised.json",revised)
    copy = call("rebuild",record,"revised.json","again","--follow-mount")
    assert copy["complete"]
    old,new = [rows(read(d/name/"pack.json")) for name in ("live","again")]
    assert all(new[k]==v for k,v in old.items())
    row = new["lamps/mid"]
    q = query(call,copy["copy"],"roof",[[.25,.75]])[0]
    expected = [p + (.06-.36)*n for p,n in zip(q["world"]["position"],q["worldNormal"])]
    expected[1] += .03
    assert dist(row["position"],expected) < 1e-10 and row["rotation"] == q["world"]["rotation"]
    # Transfer the accepted source without its original project, then change shape.
    saved = call("method-save","final/result.json","tinted@1")
    blank = d/"recipient"
    (blank/"methods").mkdir(parents=True)
    copyfile(d/saved["file"],blank/saved["file"])
    run("method-use","tinted@1","fresh",'{"assets":{"skin":{"params":{"lift":0.5,"span":4}}}}',cwd=blank)
    assert read(blank/"fresh/pack.json") == read(d/"live/pack.json")
    print("OK  34 unedited rows invariant, named station insertion, explicit follow and independent method")
    hull(d,call,source)
    replan(d,call,source,record)
    guards(d,call,source,record)
    assert source == read(d/"a.json") and read(d/"final/result.json")["edits"][0]["id"] == target


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep",type=Path)
    keep = parser.parse_args().keep
    subprocess.run(["moon","build","--target","native","--debug"],cwd=ROOT,check=True)
    if keep:
        keep.mkdir()
        verify(keep.resolve())
    else:
        with TemporaryDirectory() as folder:
            verify(Path(folder))
