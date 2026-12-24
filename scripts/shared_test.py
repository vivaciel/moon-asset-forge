"""Compare the shared-field preview to independent, physical edits of copied libraries."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save

WORLD = "worlds/district/world.json"
TEMPLATE = "worlds/district/block.json"
SIGN = "harbor:shopSign@1"
PAVER = "harbor:paver@1"
COLOR = [140, 34, 92]
EXCEPTION = ("east0", "shops/r0c1/front/shopSign")


def inputs(d):
    return {p.relative_to(d): p.read_bytes() for p in d.rglob("*") if p.is_file()}


def render(d, out):
    """Use the pre-existing single-zone export path, including its real OBJ writer."""
    snapshots = {}
    for zone in read(d / WORLD)["zones"]:
        name = zone["id"]
        run("world-build", WORLD, out, name, cwd=d)
        layout = read(out / name / "layout.json")
        snapshots[name] = layout["assets"], rows(layout), (out / name / "scene.obj").read_bytes()
    return snapshots


def compare(d, before, target, field, value):
    live = d / "live"
    proposal = ["world-impact", WORLD, target, field, json.dumps(value)]
    report = json.loads(run(*proposal, "--all", cwd=live))
    assert report["complete"] and report["nodes"] == 2448
    assert report["zones"] == report["referenced"] == len(before) == 24
    assert report["populated"] == 2
    details = {z["zone"]: z for z in report["details"]}
    assert details.keys() == before.keys()

    # Make the exact proposed edit in a private copy, outside the live project.
    work = d / (target + "-" + field).replace(":", "-")
    (d / (work.name + ".json")).write_text(json.dumps(report, indent=2))
    shutil.copytree(live, work)
    spec = json.loads(run("show", target, cwd=work))
    source = work / spec["file"]
    doc = read(source)
    definition = next(a for a in doc["assets"] if a["id"] == spec["definition"]["id"])
    definition["params"][field] = value
    save(source, doc)
    after = render(work, work / "exports")

    affected, geometry, evidence = [], [], {}
    for name, (assets, original, obj) in before.items():
        other, candidate, new_obj = after[name]
        assert original.keys() == candidate.keys()
        changed = {k for k in original if original[k] != candidate[k]}
        if changed:
            affected.append(name)
        if obj != new_obj:
            geometry.append(name)
        # Both tile and clay reference paver but override its colour locally.
        hits = {k for k, row in original.items()
                if row["asset"] in ({"tile", "clay"} if target == PAVER else {SIGN})}
        kept = {k for k in hits if target == PAVER or ((name, k) == EXCEPTION and field == "color")}
        assert changed == hits - kept
        for k in hits:
            a, b = original[k], candidate[k]
            assert b == (a if k in kept else dict(a, params={**a["params"], field: value}))
            if (name, k) == EXCEPTION:
                assert b["params"]["color"] == [31, 88, 80]
            evidence[name, k] = ("overridden" if k in kept else "effective",
                                 a["params"][field], b["params"][field])
        z = details[name]
        assert z["referenced"] and z["assetsChanged"] == (assets != other)
        assert z["geometryChanged"] == (obj != new_obj)
        assert z["instances"] == len(hits) and z["overridden"] == len(kept)
        assert z["changed"] == z["effective"] == len(changed)
        assert set(z["changedIds"]) == changed
    assert report["objAffected"] == geometry
    assert report["changed"] == len([item for item in evidence.values() if item[0] == "effective"])
    assert report["assetsChanged"] == sum(z["assetsChanged"] for z in details.values())
    assert report["assetsChanged"] == (0 if target == PAVER else 24)
    assert set(report["affected"]) == set(affected)
    assert report["instances"] == len(evidence) == (400 if target == PAVER else 8)
    assert report["overridden"] == sum(r[0] == "overridden" for r in evidence.values())
    assert report["effective"] == len(evidence) - report["overridden"]
    assert report["unchanged"] == 0
    assert len(report["examples"]) == len(evidence) and report["omitted"] == 0
    for e in report["examples"]:
        assert (e["status"], e["before"], e["after"]) == evidence[e["zone"], e["id"]]
    assert geometry == ([] if field == "smooth" or target == PAVER else ["east0", "west0"])
    if field == "smooth":
        # The OBJ does not carry normals. Compare pack keys independently.
        for label, cwd in (("smooth-base", live), ("smooth-trial", work)):
            run("world-pack", WORLD, d / label, "east0", cwd=cwd)
        a, b = [rows(read(d / name / "pack-east0.json")) for name in ("smooth-base", "smooth-trial")]
        assert {k for k in a if a[k].get("mesh") != b[k].get("mesh")} == {
            k for z, k in evidence if z == "east0"}
    print("OK ", target, field, "instances", len(evidence), "effective", report["effective"],
          "overridden", report["overridden"], "OBJ", geometry)


def verify(d):
    live = d / "live"
    for folder in ("project", "examples", "worlds"):
        shutil.copytree(ROOT / folder, live / folder)
    shutil.copyfile(ROOT / "forge.index.json", live / "forge.index.json")
    original = inputs(live)
    before = render(live, d / "before")
    compare(d, before, SIGN, "color", COLOR)
    compare(d, before, SIGN, "segments", 2)
    # Smooth shading changes a pack's normals, absent from this OBJ format.
    compare(d, before, SIGN, "smooth", False)
    compare(d, before, PAVER, "color", COLOR)

    cmd = ["world-impact", WORLD, SIGN]
    small = json.loads(run(*cmd, "color", json.dumps(COLOR), "--layout", cwd=live))
    assert "details" not in small and small["effective"] == 7 and small["overridden"] == 1
    assert not small["complete"] and small["objAffected"] is None
    assert len(small["examples"]) + small["omitted"] == 8 and small["omitted"] > 0
    noop = json.loads(run(*cmd, "color", "[255,227,170]", "--layout", cwd=live))
    assert noop["unchanged"] == 7 and noop["overridden"] == 1 and not noop["affected"]
    # A template can itself be the registered source of the local definitions.
    direct = json.loads(run("world-impact", "worlds/harbor/world.json", SIGN, "color",
                            json.dumps(COLOR), "--layout", cwd=live))
    assert direct["effective"] == direct["changed"] == 16 and direct["populated"] == 4
    run(*cmd, "segments", "0", error="error:", cwd=live)
    run("world-impact", WORLD, "harbor:shopSign@999", "segments", "2", error="error:", cwd=live)
    assert inputs(live) == original
    # Same qualified asset IDs after freeze, but there are no live refs left.
    frozen_copy = d / "frozen"
    shutil.copytree(live, frozen_copy)
    frozen = run("freeze", TEMPLATE, cwd=live)
    (frozen_copy / TEMPLATE).write_text(frozen)
    locked = json.loads(run(*cmd, "color", json.dumps(COLOR), cwd=frozen_copy))
    assert locked["complete"] and not locked["affected"]
    assert locked["instances"] == locked["referenced"] == 0
    # A missing final template must not yield a partial success.
    world = read(live / WORLD)
    world["zones"][-1]["recipe"] = "missing.json"
    broken = d / "missing"
    shutil.copytree(live, broken)
    save(broken / WORLD, world)
    run(*cmd, "segments", "2", error="error:", cwd=broken)
    assert inputs(live) == original
    print("OK  read only, compact layout report, invalid field value, missing preset/template and frozen IDs")


if __name__ == "__main__":
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path, help="new directory for isolated copies, layout and OBJ comparisons")
    args = parser.parse_args()
    if args.keep:
        args.keep.mkdir()
        verify(args.keep.resolve())
    else:
        with TemporaryDirectory() as temp:
            verify(Path(temp))
