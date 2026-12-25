"""Exercise automatic partitions, spatial selection and replay using only the CLI."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import subprocess

from focus import ROOT, read, rows, run, save


def get(*args):
    return json.loads(run(*args))


def partitions(d):
    data = get("world-plan", "--grid-example")
    src, base = d / "in.json", d / "base"
    save(src, data)
    report = get("world-plan", src, base)
    w = base / "world.json"
    assert report["zones"] == 3 and report["instances"] == 8
    assert get("guide", src)["plan"]["zones"] == 3
    assert [z["width"] for z in read(w)["zones"]] == [3.5, 5, 3.5]
    assert read(base / "plan.json") == data
    assert get("trace", src, "edges/mark1")["slot"]["zone"] == "r0c1"
    owned = get("slots", src, "lights")
    assert owned["edits"] == data["edits"] and owned["scene"][1] == data["scene"][1]
    save(d / "owned.json", owned)
    get("world-plan", d / "owned.json", d / "owned")
    def poses(folder):
        return [{k:v for k,v in row.items() if k != "rule"}
                for row in read(folder / "slots.json")["slots"]]
    assert poses(base) == poses(d / "owned")
    # Equal cuts would split the existing 1 m reserve, not the smaller marker.
    save(d / "manual.json", dict(data, zones=[
        dict(id=f"z{i}", width=4, depth=4, position=[4*i, 0, 0]) for i in range(3)]))
    run("world-plan", d / "manual.json", d / "bad", error="outside zone")
    assert not (d / "bad").exists()
    # This query touches two zones. Saving a 1-item page must not make it unique.
    near = ["locate", w, "--batch", "lights", "--near", "3", "2", "1.5"]
    page = get(*near, "--limit", "1", "--save", d / "ambiguous")
    assert page["scannedZones"] == page["total"] == 2 and not (d / "ambiguous").exists()
    assert get(*near, "--offset", "1")["hits"][0]["id"] == "lights/mark1"
    run("locate", w, "--near", "0", "0", "-2", error="near.radius")
    run("locate", w, "--near", "0", "0", error="--near")
    run("locate", w, "--near", "0", "0", "1", "--near", "1", "2", "3", error="duplicate")
    pick = d / "single"
    hit = get("locate", w, "--batch", "lights", "--near", "4.5", "2", "0.2", "--save", pick)
    assert hit["zone"] == "r0c1" and hit["scannedZones"] == 1 and hit["total"] == 1
    packed = get("world-pack", w, d / "packed", hit["zone"])
    work = d / "edit"
    trial = get("try-edit", pick, '{"color":[20,62,81]}', work, "--brief", d / "detail")
    assert trial["next"] == get("guide", work)["next"] and trial["next"][0] == "accept"
    accepted = get("accept", work, packed["pack"], d / "adopted")
    assert accepted["ok"] and accepted["complete"] and accepted["changed"] == 1
    before, after = d / "before", d / "after"
    for world, path in ((w, before), (accepted["copy"], after)):
        get("world", world, path)
        get("world-build", world, path, "r0c1")
    for side in ("r0c0", "r0c2"):
        assert (before / side / "layout.json").read_bytes() == (after / side / "layout.json").read_bytes()
    a, b = [rows(read(path / "r0c1/layout.json")) for path in (before, after)]
    assert a.keys() == b.keys() and {k for k in a if a[k] != b[k]} == {"lights/mark1"}
    obj_a, obj_b = [(path / "r0c1/scene.obj").read_text().splitlines() for path in (before, after)]
    assert len(obj_a) == len(obj_b) and obj_a != obj_b
    assert all(p == q or (p.startswith("v ") and p.split()[:4] == q.split()[:4])
               for p, q in zip(obj_a, obj_b))
    # Shift the target to another zone without changing any world-space slot.
    data["zones"]["columns"] = 2
    save(d / "next.json", data)
    new = get("rebuild", accepted["record"], d / "next.json", d / "rebuilt")
    assert new["ok"] and new["complete"] and new["zone"] == "r0c0"
    for key, expected in (("mark1", [20, 62, 81]), ("mark2", [218, 36, 73])):
        row = get("locate", new["copy"], "--id", "lights/" + key)["hits"][0]
        assert row["params"]["color"] == expected
    def stable(folder):
        return [{k:v for k,v in item.items() if k != "zone"}
                for item in read(folder / "slots.json")["slots"]]
    assert stable(base) == stable(d / "rebuilt")
    print("OK  shifted seams, near selection, 7 unchanged, OBJ colours, replay across 3 -> 2 zones")


def staggered(d):
    # Neither of the two six-metre shapes can be split at z=5. Their
    # projections overlap, so the planner must cut columns first.
    data = dict(format=1, seed=5, zones=dict(width=10, depth=10, rows=2, columns=2),
                assets=[dict(id="box", source="forge/block@1", params=dict(size=[6,1,2]))],
                scene=[dict(id="row", asset="box", slots=[
                    dict(key="a", position=[2,0,3], yaw=90),
                    dict(key="b", position=[8,0,7], yaw=-90)])])
    save(d / "stagger.json", data)
    get("world-plan", d / "stagger.json", d / "stagger")
    w = read(d / "stagger/world.json")
    assert [z["id"] for z in w["zones"]] == ["r0c0", "r0c1", "r1c0", "r1c1"]
    assert all(abs(z["depth"] - size) < 1e-7 for z, size in zip(w["zones"], (6,4,4,6)))
    assert [r["zone"] for r in read(d / "stagger/slots.json")["slots"]] == ["r0c0", "r1c1"]
    print("OK  alternate cut direction, rotated boxes and empty zones")


def failures(d):
    data = get("world-plan", "--grid-example")
    for change, msg in [
        ({"columns": 2.3}, "integer"), ({"rows": 4096}, "4096"),
        ({"rows": 0}, "rows"), ({"width": 11}, "outside zone"), ({"column": 3}, "column"),
    ]:
        save(d / "bad.json", dict(data, zones=dict(data["zones"], **change)))
        run("world-plan", d / "bad.json", d / "refused", error=msg)
        assert not (d / "refused").exists()
    data["assets"] = [dict(id="bar", source="forge/block@1", params=dict(size=[12, 1, 1]))]
    data["scene"] = [dict(id="blocks", asset="bar", slots=[dict(key="long", position=[6, 0, 2])])]
    data.pop("edits")
    save(d / "bad.json", data)
    run("world-plan", d / "bad.json", d / "refused", error="no safe X cut")
    assert not (d / "refused").exists()
    print("OK  malformed grids, outside extent and unsplittable piece rejected before writes")


def large(d):
    # A real mixed project library, one rule across 128 zones. No new models.
    data = dict(format=1, seed=470,
                zones=dict(width=256, depth=32, columns=16, rows=8, position=[-128,0,-16]),
                assets=[dict(id=k, ref=f"harbor:{k}@1") for k in ("ivory","mint","ochre")],
                scene=[dict(id="shops", rule="forge/pave@1.0.0", reserve=[4,6.5,4],
                            mix=[dict(asset=k) for k in ("ivory","mint","ochre")],
                            position=[-128,0,-16], width=256, depth=32)])
    save(d / "large.json", data)
    result = get("world-plan", d / "large.json", d / "large")
    assert result["zones"] == 128 and result["positions"] == 512 and result["instances"] > 20000
    w = d / "large/world.json"
    points = read(d / "large/slots.json")["slots"]
    assert len({p["asset"] for p in points}) == 3
    # A missing remote file cannot affect a local query. An intersecting one must fail.
    missing = d / "large/zones/r7c15.json"
    missing.unlink()
    search = ["locate", w, "--batch", "shops", "--near", "-122", "-14"]
    nearby = get(*search,"1")
    assert nearby["scannedZones"] == 1 and nearby["zones"] == 128
    assert nearby["total"] == 1 and nearby["hits"][0]["position"] == [-122,0,-14]
    across = get(*search,"5")
    assert across["scannedZones"] == 2 and across["matchedZones"] == 2
    assert [h["position"] for h in across["hits"]] == [
        [-126,0,-14], [-122,0,-14], [-118,0,-14], [-122,0,-10]]
    run("locate", w, "--near", "125", "14", "2", error="r7c15.json")
    single = get("world-build", w, d / "model", "r0c0")
    assert single["instances"] > 40 and (d / "model/r0c0/scene.obj").stat().st_size > 1000
    print("OK  mixed", result["instances"], "nodes, 1/128 zones read, 4 hits across 2 zones, missing neighbour checked")


if __name__ == "__main__":
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    with TemporaryDirectory() as directory:
        path = Path(directory)
        partitions(path)
        staggered(path)
        failures(path)
        large(path)
