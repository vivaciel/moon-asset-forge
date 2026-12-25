"""Compare locate with real layouts and legacy exact lookups, without any review app."""
import argparse
import json
import math
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import CLI, ROOT, read, rows, run, save


def query(status, *args, cwd=ROOT):
    report = json.loads(run("locate", *args, cwd=cwd))
    assert report["status"] == status, (args, report)
    assert not report["geometry"]
    if status != "ambiguous":
        hits = report["hits"]
        assert report["remaining"] == max(0, report["total"] - report["offset"] - len(hits))
        assert len(hits) == len({(h.get("zone"), h["id"]) for h in hits})
        if status == "unique":
            assert report["total"] == len(hits) == 1
        if status == "none":
            assert report["total"] == 0 and not hits
    return report


def refuse(*args, cwd=ROOT):
    p = subprocess.run([CLI, "locate", *args], cwd=cwd, capture_output=True, timeout=30)
    assert p.returncode == 1, (args, p)


def lamps(folder):
    # Same placement rule. row/r0c1, row/r0c10 and row/r0c11 now coexist.
    assert query("multiple", "examples/lamp-row.json", "联动")["total"] == 3
    scene = read(ROOT / "examples/lamp-row.json")
    scene["scene"][0]["width"] = 17
    source = folder / "lamps.json"
    save(source, scene)
    run("layout", source, folder / "lamps")
    layout = rows(read(folder / "lamps/layout.json"))
    parent = "row/r0c1"
    key = parent + "/shaft"
    assert "row/r0c10/shaft" in layout
    tagged = query("multiple", source, "联动", "--limit", "20")
    assert {r["id"] for r in tagged["hits"]} == {k for k, v in layout.items() if v["parent"] is None}
    expected = {k for k, r in layout.items() if r["parent"] == parent}
    for selector in ("--under", "--children"):
        found = query("multiple", source, selector, parent)
        assert {r["id"] for r in found["hits"]} == expected and not found["remaining"]
        refuse(source, selector, "row")
    assert query("unique", source, "shaft", "--under", parent)["hits"][0]["edit"] == {"height": .32}
    query("none", source, "row/r0c10/shaft", "--under", parent)
    query("none", source, "--children", key)
    refuse(source, "--children", key, "--in", "联动")

    # Total, uniqueness and permission to save depend on all matches, not the page.
    shafts = {k for k in layout if k.endswith("/shaft")}
    first = query("multiple", source, "/shaft")
    assert first["zone"] is None and len(first["hits"]) == 5 and first["total"] == len(shafts)
    page_ids = []
    for offset in range(0, len(shafts), 3):
        page = query("multiple", source, "/shaft", "--offset", str(offset), "--limit", "3")
        assert page["offset"] == offset and page["total"] == len(shafts)
        if page["remaining"]:
            assert page["nextOffset"] == offset + len(page["hits"])
        page_ids.extend(r["id"] for r in page["hits"])
    assert len(page_ids) == len(shafts) and set(page_ids) == shafts
    blocked = folder / "blocked.json"
    query("multiple", source, "/shaft", "--limit", "1", "--save", blocked)
    past = query("past-end", source, "--id", key, "--offset", "1", "--save", blocked)
    assert not past["hits"] and not blocked.exists()
    refuse(source, "shaft", "--id", key)
    refuse(source, "--offset", "-1")
    refuse(source, "--limit", "0")
    assert not blocked.exists()

    # Equal visible names and orphan labels must not silently narrow to a saved hit.
    labels = folder / "story.json"
    stale = "row/r0c99/shaft"
    save(labels, {"labels": {parent: "岸边灯", "row/r0c10": "岸边灯",
                             key: "灯杆", "row/r0c55/shaft": "灯杆", stale: "拆掉的灯杆"}})
    opts = ["--labels", labels]
    query("ambiguous", source, "灯杆", *opts, "--in", "岸边灯", "--save", blocked)
    orphan = query("none", source, "拆掉的灯杆", *opts, "--save", blocked)
    assert stale in orphan["staleLabels"] and not blocked.exists()
    query("stale", source, "灯杆", *opts, "--save", blocked)
    assert not blocked.exists()
    hit = query("unique", source, *opts, "--id", key)["hits"][0]
    assert hit["id"] == key and hit["edited"] and hit["params"]["height"] == .32
    save(folder / "stale.json", orphan)
    assert read(source) == scene
    assert not list(folder.rglob("*.obj")) and not list(folder.rglob("pack.json"))
    scene["edits"].append(scene["edits"][0])
    save(folder / "duplicate.json", scene)
    refuse(folder / "duplicate.json", "--id", key, "--save", blocked)
    assert not blocked.exists()
    print("OK  similar paths, pagination, ambiguous and stale names, duplicate edit rejected")


def district(folder):
    source = ROOT / "worlds/district/world.json"
    east = ["--zone", "east0"]
    west = ["--zone", "west0"]
    signs = query("multiple", source, "招牌", *east)
    assert signs["zone"] == "east0" and signs["total"] == 4
    key = "shops/r0c1/front/shopSign"
    assert [h["id"] for h in signs["hits"] if h["edited"]] == [key]
    assert all(h["match"] for h in signs["hits"])
    save(folder / "signs.json", signs)
    query("none", source, "招牌", "--zone", "east1")
    for zone, color in (("east0", [31, 88, 80]), ("west0", [255, 227, 170])):
        report = query("unique", source, "--zone", zone, "--id", key)
        hit = report["hits"][0]
        old = json.loads(run("world-find", source, zone, "--id", key))["instance"]
        assert report["zone"] == zone and hit["id"] == key
        assert hit["asset"] == old["asset"] and math.dist(hit["position"], old["worldPosition"]) < 1e-8
        assert hit["params"] == old["params"] and hit["params"]["color"] == color
        assert hit["edit"] == old["edit"]["params"] and hit["edited"] == bool(hit["edit"])
        save(folder / (zone + ".json"), report)

    # A slash-delimited rule name sits between the real parent and child.
    parent = "lights/mark1"
    child = parent + "/light/r0c0"
    direct = query("unique", source, *east, "--children", parent)
    assert direct["hits"][0]["id"] == child
    descendants = query("multiple", source, *east, "--under", parent)
    assert {h["id"] for h in descendants["hits"]} == {child + s for s in ("", "/base", "/shaft", "/socket", "/glass")}
    refuse(source, *east, "--under", parent + "/light")

    labels = folder / "district-labels.json"
    save(labels, {"labels": {"east0/shops/r0c1": "薄荷铺", "east0/shops/r0c1/front": "东门面",
                             key: "无分区匾额", "east0/deleted": "已移走匾额",
                             "east0/" + key: "东岸匾额", "west0/" + key: "西岸匾额"}})
    opts = ["--labels", labels]
    other = query("none", source, "东岸匾额", *west, *opts)
    assert not other["staleLabels"] and other["ignoredLabels"] > 0
    stale = query("none", source, "无分区匾额", *east, *opts)
    assert stale["staleLabels"] == ["east0/deleted"]
    across = query("multiple", source, "招牌")
    assert across["total"] == 8 and across["nextOffset"] == len(across["hits"]) == 5
    assert {hit["zone"] for hit in across["hits"]} == {"east0", "west0"}
    saved = folder / "picked.json"
    unique = query("unique", source, "招牌", *east, *opts, "--in", "薄荷铺", "--in", "东门面", "--save", saved)
    assert unique["hits"][0]["id"] == key and saved.is_file()
    pick = read(saved)
    assert pick["hit"] == unique["hits"][0] and pick["context"]["zone"] == "east0"
    before = saved.read_bytes()
    refuse(source, *west, "--id", key, "--save", saved)
    assert saved.read_bytes() == before
    print("OK  labels optional, real parent chain, nested scopes, same ID across zones and retained override")


def roles(folder):
    # The local alias "window" refers to the shared cafe:window@1 definition.
    source = ROOT / "examples/cafe.json"
    scope = ["--in", "靠窗双人桌", "--in", "左椅"]
    seat = query("unique", source, "坐垫", *scope)["hits"][0]
    pad = query("unique", source, "靠背", *scope)["hits"][0]
    assert seat["id"] == "tables/r1c0/left/seat" and seat["edit"] == {"color": [254, 177, 49]}
    assert pad["id"] == "tables/r1c0/left/pad" and not pad["edited"]
    save(folder / "seat.json", seat)

    local = folder / "custom"
    (local / "project").mkdir(parents=True)
    (local / "project/cafe.json").write_bytes((ROOT / "project/cafe.json").read_bytes())
    query("none", source, "坐垫", *scope, cwd=local)
    names = local / "forge.labels.json"
    save(names, {"roles": {"cafe:window@1": {"right": "常客专座"}}})
    right = query("unique", source, "坐垫", "--in", "常客专座", cwd=local)["hits"][0]
    assert right["id"] == "tables/r1c0/right/seat" and not right["edited"]
    assert right["params"]["color"] == [223, 74, 48] and right["edit"] == {}
    assert right["placement"]["color"] == right["params"]["color"]
    save(names, {"roles": {"cafe:window@1": {"right": 42}}})
    refuse(source, "坐垫", cwd=local)
    print("OK  project aliases, custom roles, seat vs backrest, placement vs instance edits")


def run_all(folder):
    example = json.loads(run("show", "harbor:mint@1", "--example"))
    assert example == json.loads(run("show", "harbor:mint@1", "--brief"))["example"]
    lamps(folder)
    district(folder)
    roles(folder)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path, help="new directory for evidence")
    args = parser.parse_args()
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    if args.keep:
        args.keep.mkdir()
        run_all(args.keep)
    else:
        with TemporaryDirectory() as tmp:
            run_all(Path(tmp))
