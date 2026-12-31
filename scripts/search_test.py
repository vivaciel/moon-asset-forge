"""Check the paged catalog, follow the actual hints and build code examples."""
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, run, save


def query(text, offset=0, cwd=ROOT):
    page = json.loads(run("search", "--full", text, "--offset", str(offset), cwd=cwd))
    assert page["offset"] == offset and len(page["hits"]) <= 5
    assert page["locate"] == ["locate", "FILE", text]
    return page


def catalog(folder):
    first = query("草")
    assert first["nextOffset"] == 5
    assert {h["kind"] for h in first["hits"]} >= {"generator", "rule", "preset"}
    assert all(h["match"] == "exact" and "草稿" not in h["purpose"] for h in first["hits"])
    hits, page = [], first
    while True:
        assert page == query("草", page["offset"])
        hits.extend(page["hits"])
        if page["nextOffset"] is None:
            break
        assert page["nextOffset"] == len(hits)
        page = query("草", page["nextOffset"])
    assert first["total"] == len(hits) == len({h["id"] for h in hits})
    assert any(h["match"] == "partial" and "草稿" in h["purpose"] for h in hits)
    assert not query("草", len(hits))["hits"]
    expectations = {
        "海蓝坐垫": {"sea-seat@1"}, "沿路": {"studio/along@1"},
        "成团": {"forge/cluster@1", "studio/survey@1"},
        "草地": {"forge/grass@1.0.0", "forge/grass@1.1.0"}, "散布": {"forge/scatter@1.0.0"},
        "随机": {"forge/tree@1.2.0", "forge/tree@1.3.0", "forge/tree@1.4.0", "forge/tree@1.5.0", "forge/scatter@1.0.0"}, "石头": {"forge/rock@1"},
        "双砖": {"paths:pair@1", "weave:pair@1"},
    }
    for word, ids in expectations.items():
        answer = query(word)
        results = list(answer["hits"])
        while answer["nextOffset"] is not None:
            answer = query(word, answer["nextOffset"])
            results.extend(answer["hits"])
        assert ids <= {r["id"] for r in results}, word
        for h in results:
            assert h["source"] and h["purpose"]
            sample = json.loads(run(*h["next"]))
            if h["kind"] == "kept":
                assert sample["hits"][0]["id"] == h["id"]
            else:
                save(folder / "sample.json", sample)
                assert json.loads(run("check", folder / "sample.json"))["triangles"] > 0
        print(word, len(run("search", "--full", word).encode()), "bytes")
    assert query("SEA-seat@1")["hits"][0]["match"] == "id"
    assert query("海蓝坐垫 餐椅")["hits"][0]["id"] == "sea-seat@1"
    assert query("无此标签XYZ")["hint"]
    run("search", "--full", "草", "--offset", "-1", error="offset")
    run("search", "--full", "草", "--offset", "0.2", error="integer")
    run("search", "--full", " ", error="search text")
    run("show", "studio/along@0", "--example", error="missing exact version")
    print("OK  grass page", len(run("search", "--full", "草").encode()), "bytes,", len(hits), "total")


def registrations(folder):
    project = folder / "project"
    project.mkdir()
    for namespace, tag in [("ash", "冷光"), ("elm", "冷光"), ("fir", "冷光源")]:
        save(project / (namespace + ".json"), {
            "assets": [{"id": "spot", "source": "studio/marker@1"}],
            "about": {"spot": {"purpose": "指路标记", "tags": [tag]}},
        })
    matches = query("冷光", cwd=folder)["hits"]
    assert {h["id"] for h in matches[:2]} == {"ash:spot@1", "elm:spot@1"}
    assert matches[2]["id"] == "fir:spot@1" and matches[2]["match"] == "partial"
    assert query("spot", cwd=folder)["total"] == 3
    save(folder / "forge.index.json", {"recipes": ["absent.json"]})
    assert query("冷光", cwd=folder)["missing"] == ["absent.json"]
    save(project / "duplicate.json", dict(read(project / "ash.json"), namespace="ash"))
    run("search", "--full", "冷光", cwd=folder, error="duplicate")
    print("OK  new same-name registrations, exact vs partial, missing source, duplicate")


def planting(folder):
    # Follow the returned steps from an empty project, with no asset files installed.
    def search(text, *flags):
        return json.loads(run("search", text, *flags, cwd=folder))

    city = search("地图规划", "--out", "city.json")
    for word in ("区域设计", "富人区", "穷人区", "建筑风格"):
        assert search(word)["example"] == read(folder / city["saved"])
    command, _, space, request = search("隔壁")["hits"][0]["next"]
    result = json.loads(run(command, city["saved"], space, request, cwd=folder))
    assert [r["direction"] for r in result["results"] if r["fits"]] == ["+X", "+Z"]
    print("OK  named districts and four-way clearance straight from search")

    page = search("铺满草地")
    saved = search("自动铺草", "--out", "grass.json")
    assert read(folder / saved["saved"]) == page["example"]
    assert page["example"]["land"] == {"grass": True}
    assert page["hits"][0]["next"] == ["world-plan", "草稿.json", "NEW"]
    command, plan, target = saved["next"]
    assert [command, plan, target] == ["world-plan", "grass.json", "NEW"]
    world = json.loads(run(command, plan, "world", cwd=folder))
    assert world["positions"] > 0 and not world["warnings"]
    rows = search("沿路种树")["hits"]
    assert {h["id"] for h in rows} == {"studio/along@1", "studio/frontage@1"}
    for hit in rows:
        assert hit["next"][-1] == "forge/tree@1.5.0"
        source = json.loads(run(*hit["next"], cwd=folder))
        save(folder / "row.json", source)
        assert json.loads(run("check", "row.json", cwd=folder))["triangles"] > 0
    print("OK  ground plan and roadside planting from search, no project catalog")


def code(folder):
    n = 0
    for entry in map(json.loads, run("list").splitlines()):
        if entry["kind"] not in {"generator", "component", "rule"}:
            continue
        hit = query(entry["id"])["hits"][0]
        assert hit["match"] == "id" and hit["id"] == entry["id"]
        doc = json.loads(run(*hit["next"]))
        assert entry["id"] in json.dumps(doc, ensure_ascii=False)
        save(folder / "code.json", doc)
        assert json.loads(run("check", folder / "code.json"))["triangles"] > 0
        n += 1
    print("OK ", n, "catalog examples built with meshes")


if __name__ == "__main__":
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    with TemporaryDirectory() as tmp:
        planting(Path(tmp))
        catalog(Path(tmp))
        code(Path(tmp))
        registrations(Path(tmp))
