"""Check the actual s4 migration and a separate, offset set of layers."""
import argparse
from copy import deepcopy
import json
import math
from pathlib import Path
from tempfile import TemporaryDirectory

from acceptance import export, nodes, transform
from focus import ROOT, read, rows, run, save


def separation(table, count):
    return max(math.dist(table[f"avenue/mark{i}"]["position"],
                         table[f"planters/mark{i}"]["position"]) for i in range(count))


def town(tmp):
    base = ROOT / "out/tide/s4"
    raw = read(base / "recipe.json")
    scene = {r["id"]: r for r in raw["scene"]}
    path = next(r for r in raw["spaces"] if r["id"] == "allee")
    original = rows(read(base / "layout.json"))
    assert separation(original, 3) == 0
    scene["avenue"]["params"]["spacing"] = 2.9
    independent = nodes(raw)
    assert math.isclose(separation(independent, 3), .6)
    scene["avenue"]["params"]["spacing"] = 3.2
    beds = scene["planters"]
    for key in ("params", "space", "rule"):
        del beds[key]
    beds["follow"] = "avenue"
    source = tmp / "shared.json"
    save(source, raw)
    run("build", source, tmp)
    run("pack", source, tmp, base / "style.json")
    for key in ("scene.obj", "layout.json", "pack.json"):
        assert (base / key).read_bytes() == (tmp / key).read_bytes(), key
    opts = ["--labels", base.parent / "story.json", "--limit", "1"]
    group = json.loads(run("locate", source, "路口花坛", *opts, "--save-set", tmp / "beds.json"))
    assert group["total"] == 3 and group["selectedNodes"] == 252
    assert group["hits"][0]["batch"] == "planters"
    run("locate", source, "--check-set", tmp / "beds.json")
    frozen = json.loads(run("freeze", source))
    assert nodes(frozen) == original
    edge = original["planters/mark2/edge"]["asset"]
    raw["edits"].append(dict(id="planters/mark2/edge", asset=edge, params=dict(color=[9, 29, 43])))
    scene["avenue"]["params"]["spacing"] = 2.9
    save(tmp / "spacing.json", raw)
    linked = nodes(raw)
    assert separation(linked, 3) == 0
    assert linked["planters/mark2/edge"]["params"]["color"] == [9, 29, 43]
    assert linked["avenue/mark1"]["params"]["height"] == 2.34
    assert {k for k in original if original[k] != linked[k]} == {
        "avenue/mark1", "avenue/mark2", "planters/mark1", "planters/mark2", "planters/mark2/edge"}
    for key in original:
        for field in ("asset", "parent", "rotation", "scale", "seed", "params"):
            if (key, field) != ("planters/mark2/edge", "params"):
                assert original[key][field] == linked[key][field]
    path["points"][1] = [10, 1.17, 7]
    longer = nodes(raw)
    assert all(longer[k] == linked[k] for k in linked)
    assert len(longer) == len(linked) + 85 and separation(longer, 4) == 0
    path["points"][1] = [18.7, 1.17, -1.7]
    save(tmp / "turned.json", raw)
    turned = nodes(raw)
    assert separation(turned, 4) == 0 and turned.keys() == longer.keys()
    for k, before in longer.items():
        after = turned[k].copy()
        if k in {f"{layer}/mark{i}" for layer in ("avenue", "planters") for i in range(4)}:
            assert before["rotation"] != after["rotation"]
            after.update(position=before["position"], rotation=before["rotation"])
        assert before == after, k
    path["points"][1] = [13, 1.17, -1.7]
    export(raw, error="stale target planters/mark2/edge")
    print(f"s4 layout, OBJ and styled pack identical ({len(original)} nodes), "
          f"spacing drift {separation(independent, 3):.1f} -> 0 m, 3 -> 4 pairs, "
          f"two local edits retained, {len(turned)} nodes after turning")


def offsets():
    # Three layers in sibling groups. Offsets are in the accepted slot frame.
    lead = dict(id="marks", asset="a", rule="studio/along@1", reserve=.7,
                space="axis", params=dict(spacing=2), scale=1.5)
    layer = dict(id="offset", asset="b", follow="marks", position=[.3, 0, 0],
                 scale=.5, yaw=90)
    mix = dict(id="mixed", mix=[dict(asset="b"), dict(asset="c")],
               reserve=.2, follow="marks", position=[-.3, 0, 0])
    group = dict(id="pair", size=[20, 4, 20], anchor=[1, 0, 1],
                 spaces=[dict(id="axis", points=[[0, 0, 0], [2, 0, 0], [2, 0, -2]])],
                 children=[lead, layer, mix])
    raw = dict(format=1, seed=21, assets=[
        dict(id="a", source="studio/marker@1"),
        dict(id="b", source="studio/marker@1"),
        dict(id="c", external="kit/light", radius=.2, version="2"), group],
        scene=[dict(id="one", asset="pair", yaw=20), dict(id="two", asset="pair",
               override=dict(rules=dict(marks=dict(spacing=4))))])
    data = nodes(raw)
    assert len(data) == 17
    for parent, count in (("one", 3), ("two", 2)):
        for i in range(count):
            ref = data[f"{parent}/marks/mark{i}"]
            for name, x in (("offset", .3), ("mixed", -.3)):
                row = data[f"{parent}/{name}/mark{i}"]
                assert row["parent"] == parent
                assert math.dist(row["position"], transform(ref, [x, 0, 0])) < 1e-9
                if name == "offset":
                    assert ref["rotation"] != row["rotation"] and row["scale"] == [.75] * 3
    for ref in ("missing", "offset", "mixed", "one/marks"):
        layer["follow"] = ref
        export(raw, error="expected earlier sibling rule")
    layer["follow"] = "marks"
    for change, why in ((dict(space="axis"), "unknown field"),
                        (dict(rule="studio/along@1"), "unknown field"),
                        (dict(scale=4), "exceeds shared reservation"),
                        (dict(pitch=30), "exceeds shared reservation")):
        snapshot = deepcopy(raw)
        snapshot["assets"][-1]["children"][1].update(change)
        export(snapshot, error=why)
    layer["position"] = [0, 4, 0]
    export(raw, error="exceeds group size")
    layer["position"] = [.3, 0, 0]
    # A radial source is open above, but the parent group has a ceiling.
    group["children"].append(dict(id="roof", asset="panel", follow="marks", position=[0, 3, 0]))
    raw["assets"].append(dict(id="panel", external="kit/plate", size=[.1, .1, .1], version="1"))
    export(raw, error="exceeds group size")
    group["children"].pop()
    lead["params"]["start"] = 6
    report, _, _ = export(raw)
    assert report["instances"] == 2 and "one/offset: no units fit" in report["warnings"]
    mix["mix"][1]["asset"] = "bad"
    export(raw, error="missing bad")
    budget = dict(format=1, seed=1,
                  assets=[dict(id="ext", external="kit/unit", size=[1, 1, 1], version="1")],
                  scene=[dict(id="a", asset="ext", rule="forge/pave@1.0.0", width=101, depth=100),
                         dict(id="b", asset="ext", follow="a")])
    export(budget, error="instance budget exceeded")
    print("offset, scale, local frames, nested mix, empty, misses, tilt and combined budget passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    if args.keep:
        args.keep.mkdir()
        town(args.keep.resolve())
    else:
        with TemporaryDirectory() as folder:
            town(Path(folder))
    offsets()
