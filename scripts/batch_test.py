"""Run after the native build. Add --tide out/tide to include the fourth draft."""
import argparse
from pathlib import Path
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save, unchanged
from locate_test import query, refuse


def lamps(folder):
    source, story = folder / "test.json", folder / "labels.json"
    blocked, picked, group = (folder / name for name in ("no", "one", "all"))
    opts = ["--labels", story]
    doc = read(ROOT / "examples/lamp-row.json")
    first = doc["scene"][0]
    doc["scene"].append(dict(first, id="row2", position=[0, 0, 4]))
    doc["scene"].append(dict(first, id="empty", width=.5))
    save(source, doc)
    labels = {"row": "候车长廊", "row/r0c1": "末班车", "empty": "停用"}
    save(story, {"labels": labels})
    root_ids = ["row/r0c" + str(i) for i in range(3)]
    report = query("multiple", source, "候车长廊", *opts, "--limit", "1", "--save-set", group)
    assert report["staleLabels"] == ["empty"] and report["remaining"] == 2
    assert report["editedNodes"] == 1 and report["selectedNodes"] == 15
    assert read(group)["ids"] == root_ids
    run("locate", source, "--check-set", group)
    query("multiple", source, "候车长廊", *opts, "--limit", "1", "--save", blocked)
    query("none", source, "--batch", "row/r0c0", "--save-set", blocked)
    query("none", source, "--batch", "empty", "--save-set", blocked)
    query("ambiguous", source, "shaft", "--in", "候车长廊", *opts, "--save-set", blocked)
    hit = query("unique", source, "末班车", *opts, "--save", picked)["hits"][0]
    assert hit["batchName"] == "候车长廊" and hit["name"] == "末班车" and hit["id"] == root_ids[1]
    assert query("unique", source, "shaft", *opts, "--in", "末班车")["hits"][0]["edit"] == {"height": .32}

    # The only altered name or binding is outside the one-row preview.
    save(story, {"labels": dict(labels, **{root_ids[-1]: "车站"})})
    run("locate", source, "--check-set", group, error="stale set")
    save(story, {"labels": labels})
    save(source, dict(doc, edits=doc["edits"] + [
        dict(id=root_ids[-1], asset="post", params={"color": [4, 12, 23]})]))
    run("locate", source, "--check-set", group, error="stale set")
    save(source, doc)

    for key in ("row2", "row2/r0c0", "row/r0c0/shaft"):
        save(story, {"labels": dict(labels, **{key: "候车长廊"})})
        query("ambiguous", source, "候车长廊", *opts, "--limit", "1", "--save-set", blocked)
    save(story, {"labels": dict(labels, row2="候车长廊")})
    limited = query("multiple", source, "候车长廊", *opts, "--batch", "row2", "--save-set", folder / "second")
    assert [h["id"] for h in limited["hits"]] == [s.replace("row/", "row2/") for s in root_ids]
    save(story, {"labels": dict(labels, deleted="候车长廊")})
    query("stale", source, "候车长廊", *opts, "--save-set", blocked)
    assert not blocked.exists()

    # The existing per-instance workflow must still resolve the original pick.
    save(story, {"labels": labels})
    work = folder / "work"
    run("try-edit", picked, '{"color":[4,12,23]}', work)
    run("focus-apply", work)
    run("layout", source, folder / "original")
    run("layout", work / "result.json", folder / "edited")
    before = rows(read(folder / "original/layout.json"))
    after = rows(read(folder / "edited/layout.json"))
    changed = {k for k in before if before[k] != after[k]}
    assert root_ids[1] in changed and all(k == root_ids[1] or before[k]["parent"] == root_ids[1] for k in changed)
    unchanged(before, after, changed)
    assert read(source) == doc and after[root_ids[1]]["params"]["color"] == [4, 12, 23]
    assert after[root_ids[1] + "/shaft"]["params"]["height"] == .32
    print("OK  named roots, one edit, stale or ambiguous names, unseen changes, retained original")


def nested(folder):
    world = ROOT / "worlds/district/world.json"
    parent, rule = "lights/mark1", "lights/mark1/light"
    story = folder / "district.json"
    save(story, {"labels": {"east0/" + rule: "潮汐灯", "west0/" + rule: "极光灯"}})
    east = ["--zone", "east0", "--labels", story]
    match = query("unique", world, "潮汐灯", *east, "--children", parent)
    assert match["ignoredLabels"] == 1 and match["staleCount"] == 0
    hit = match["hits"][0]
    assert hit["id"] == rule + "/r0c0" and hit["batch"] == rule and hit["parent"] == parent
    query("none", world, "极光灯", *east)
    query("none", world, "潮汐灯", *east, "--under", "lights/mark0")
    group = folder / "lamp-set"
    query("unique", world, "潮汐灯", *east, "--save-set", group)
    assert read(group)["ids"] == [hit["id"]] and read(group)["zone"] == "east0"
    run("locate", world, "--check-set", group)
    refuse(world, "潮汐灯", *east, "--offset", "0", "--save-set", folder / "bad")
    cafe = query("multiple", ROOT / "examples/cafe.json", "--batch", "tables")
    assert [hit["asset"] for hit in cafe["hits"]] == ["table", "table", "window", "table"]
    print("OK  nested rule follows actual parent and zone, refinement keeps source batch")


def tide(folder, root):
    source = root / "s4/recipe.json"
    group = folder / "beds"
    opts = ["--labels", root / "story.json"]
    assert query("multiple", source, "planters", *opts)["total"] == 252
    beds = query("multiple", source, "路口花坛", *opts, "--limit", "1", "--save-set", group)
    assert beds["total"] == 3 and beds["selectedNodes"] == 252 and beds["staleCount"] == 0
    assert read(group)["ids"] == ["planters/mark" + str(i) for i in range(3)]
    run("locate", source, "--check-set", group)
    query("unique", source, "--id", "planters/mark1", *opts, "--save", folder / "bed")
    avenue = query("multiple", source, "香樟行道树", *opts)
    assert avenue["hits"][1]["name"] == "进镇路口的香樟" and avenue["hits"][1]["edited"]
    print("OK  3 planter roots, 252 nodes, one tree name retained")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--tide", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory() as tmp:
        lamps(Path(tmp))
        nested(Path(tmp))
        if args.tide:
            tide(Path(tmp), args.tide)
