"""Follow short search with actual project assets, rule examples and exported layouts."""
import json
from math import isclose
from pathlib import Path
from tempfile import TemporaryDirectory

from focus import ROOT, obj, read, rows, run, save


def call(*args, cwd=ROOT):
    return json.loads(run(*args, cwd=cwd))


def search(*args, cwd=ROOT):
    result = call("search", "--short", *args, cwd=cwd)
    assert len(result["hits"]) <= 3
    return result


def first(*args, cwd=ROOT):
    return search(*args, cwd=cwd)["hits"][0]["next"]


def discovery(d):
    entry = call("guide", "--short", cwd=d)
    assert entry["next"] == ["search", "--short", "关键词"]
    # Every suggested first search must work without the project catalog.
    for keyword in entry["provide"]["关键词"].replace(" 或 ", "、").split("、"):
        assert search(keyword, cwd=d)["hits"], keyword
    trees = first("树", "林地", cwd=d)
    assert trees[-1] == "forge/tree@1.5.0"
    save(d / "trees.json", call(*trees, cwd=d))
    assert call("build", "trees.json", "trees", cwd=d)["instances"] == 6
    saved = first("forge/tree@1.0.0 林地", cwd=d)
    save(d / "saved.json", call(*saved, cwd=d))
    assert call("build", "saved.json", "saved", cwd=d)["instances"] == 41
    assert first("树", "种子") == ["show", "forge/tree@1.5.0", "--example"]
    assert first("沿路 等距") == ["show", "studio/along@1", "--example"]
    assert first("给树林换个颜色") == ["style", "autumn@1"]
    assert first("海蓝坐垫 餐椅") == ["shelf", "sea-seat@1"]
    assert first("快速起形")[1] == "forge/block@1"
    plan = call(*first("大地图 分区"))
    save(d / "plan.json", plan)
    assert call("land", d / "plan.json", "--preflight")["ok"]
    assert search("小熊", "砌墙")["trySeparately"] == ["砌墙"]
    partial = search("沿路放还没登记的路灯")
    assert not partial["hits"] and {"路灯", "沿路"} <= set(partial["trySeparately"])
    for word in ("林地 种子", "沿路 随机", "forge/tree@1 林地", "用石榴树种一片森林"):
        assert not search(word)["hits"], word
    assert not search("林地", "--with", "forge/tree@1")["hits"]
    assert first("forge/tree@1.1.0 林地")[-1] == "forge/tree@1.1.0"
    assert first("paths:pair@1")[1] == "paths:pair@1"
    pairs = {h["id"]: h for h in search("双砖")["hits"]}
    assert "paths:pair@1" in pairs["weave:pair@1"]["also"]
    assert pairs["promenade:slab@1"]["variantOf"] == "paths:panel@1"
    assert call("search", "双砖") == search("双砖")
    assert {"weave:pair@1", "paths:pair@1"} <= {h["id"] for h in call(*search("双砖")["full"])["hits"]}
    ids = []
    while True:
        page = search("砖", "--offset", str(len(ids)))
        ids.extend(h["id"] for h in page["hits"])
        if page["nextOffset"] is None:
            break
        assert page["nextOffset"] == len(ids)
    assert len(ids) == len(set(ids)) == page["total"] and len(ids) > 3
    assert "cafe:stile@1" not in ids
    run("search", "--short", "树", "--offset", "-1", error="offset")
    run("search", "--short", "林地", "--with", "@", error="--with")
    assert "layout.json" in run("layout", "--help") and "scene.obj" in run("build", "--help")
    # Tags from an independent project are available without recompilation.
    project = d / "project"
    project.mkdir()
    item = {"assets": [{"id": "shell", "source": "forge/brick@1.0.0"}],
            "about": {"shell": {"purpose": "手捡单件", "tags": ["海贝"]}}}
    save(project / "bay.json", item)
    args = first("用海贝砌墙", cwd=d)
    assert args[-1] == "bay:shell@1" and call(*args, cwd=d)["assets"][0]["ref"] == args[-1]
    save(project / "inlet.json", item)
    assert search("海贝", cwd=d)["total"] == 2
    assert first("砌墙", "--with", "inlet:shell@1", cwd=d)[-1] == "inlet:shell@1"
    print("OK  short results, groups, variants, versions, custom labels, map preflight")


def build(d, name, data):
    path = d / (name + ".json")
    save(path, data)
    meta = call("build", path, d / name)
    assert not meta["warnings"]
    layout = rows(read(d / name / "layout.json"))
    assert meta["instances"] == len(layout)
    return meta, layout


def drafts(d):
    wall = first("蓝砖", "砌墙")
    assert wall == first("用蓝砖砌墙") == first("墙", "--with", "paving:blue@1")
    assert first("砖 砌墙")[1] == "forge/wall@1.0.0"
    blue = call(*wall, "--size", "2.4", "1.2")
    assert blue["assets"] == [{"id": "unit", "ref": "paving:blue@1"}]
    meta, bricks = build(d, "wall", blue)
    assert len(bricks) == 190 and meta["triangles"] == 2280
    assert all(isclose(a, b) for a, b in zip(meta["bounds"][1][:2], (2.4, 1.2)))
    assert len({b["position"][1] for b in bricks.values()}) == 20
    assert all(b["params"]["color"] == [83, 108, 125] for b in bricks.values())
    run(*wall, "--size", "-1", "1", error="width")
    lamps = first("路灯 沿路")
    assert lamps == first("沿路摆一排路灯") and lamps[-1] == "harbor:boulevard@1"
    _, street = build(d, "street", call(*lamps))
    assert len(street) == 18
    assert [s["position"][0] for s in street.values() if s["parent"] is None] == [0, 1.5, 3]
    run(*lamps, "--size", "4", "4", error="points")
    trees = first("松树 林地")
    assert trees == first("用松树种一片森林") == first("种一片松树林")
    assert trees[-1] == "vegetation:pine@1"
    _, grove = build(d, "grove", call(*trees))
    assert len(grove) == 41
    blocked = search("松树 砌墙")
    assert not blocked["hits"] and "stackable" in blocked["hint"]
    run("show", "forge/wall@1.0.0", "--example", "--with", trees[-1], error="stackable")
    run(*trees[:-1], "@examples/vegetation-external.json", error="完整配方")
    run(*trees[:-1], "forge/tree@1", error="missing exact version")
    ext = dict(read(ROOT / "examples/vegetation-external.json")["assets"][1], id="unit")
    save(d / "外部 树.json", ext)
    external = first("森林", "--with", "@外部 树.json", cwd=d)
    data = call(*external, cwd=d)
    assert data["assets"] == [ext]
    save(d / "external.json", data)
    call("layout", "external.json", "positions", cwd=d)
    positions = rows(read(d / "positions/layout.json"))
    assert not (d / "positions/scene.obj").exists()
    assert positions.keys() == grove.keys()
    for key, node in positions.items():
        for field in ("parent", "asset", "position", "rotation", "scale", "seed"):
            assert node[field] == grove[key][field]
    print("OK  190 blue bricks, 3 lamps, 41 pines and matching external placements")


def restyle(d):
    source = d / "grove.json"
    recipe = read(source)
    key = next(iter(rows(read(d / "grove/layout.json"))))
    edit = call("find", source, "--id", key)["edit"]
    edit["params"]["crownColor"] = [187, 35, 55]
    recipe["edits"] = [edit]
    _, before = build(d, "red", recipe)
    result = call("style", d / "red.json", "autumn@1", d / "fall")
    assert result["changed"] == 40 and result["moved"] == 0
    assert result["protectedEdits"] == 1 and result["sampleProtected"] == [key]
    report = read(Path(result["report"]))
    assert report["protectedEdits"] == [key] and report["changed"][:3] == result["sampleChanged"]
    _, after = build(d, "gold", read(Path(result["copy"])))
    assert after[key] == before[key]
    for k, node in before.items():
        if k != key:
            assert after[k] == dict(node, params=dict(node["params"], crownColor=[217, 141, 49]))
    a, fa = obj(d / "red")
    b, fb = obj(d / "gold")
    assert fa == fb and [v[:3] for v in a] == [v[:3] for v in b] and a != b
    guide = call("guide", "--short", d / "fall")
    args = [dict(NEW=d / "again", CARD="autumn@1").get(t, t) for t in guide["restyle"]]
    assert args[1] == guide["original"]
    again = call(*args)
    assert again["changed"] == 40 and read(Path(again["copy"])) == read(Path(result["copy"]))
    print("OK  40 crowns changed, one edited crown protected, same OBJ geometry, replayable input")


if __name__ == "__main__":
    with TemporaryDirectory() as tmp:
        folder = Path(tmp)
        discovery(folder)
        drafts(folder)
        restyle(folder)
