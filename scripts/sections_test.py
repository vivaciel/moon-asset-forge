"""Read a short guide, follow actual choices and check untouched outputs."""
import argparse
import json
import os
from shutil import copy2
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from entry_test import call, first, search
from focus import CLI, ROOT, obj, read, rows, run, save


def scoped(kind, *args, **kw):
    page = call("search", "--in", kind, *args, **kw)
    assert len(page["hits"]) <= 3
    return page


def scene_words(d):
    from portable.read_pack import load
    phrase = "白墙黛瓦间悬挂着布匹，街角有咖啡杯，三渲二"
    page = call("search", phrase)
    assert not page["hits"] and not page["total"]
    picks = page["suggestions"]
    assert len([h for group in picks.values() for h in group]) <= 5
    assert picks["渲染"][0]["id"] == "ink@1"
    assert any(h["id"] == "cafe:latte@1" for h in picks["资产"])
    assert any(h["id"] == "挂布" for h in picks["工具"])
    assert any(h["id"] == "forge/tile@1.0.0" for h in picks["资产"])
    assert list(scoped("资产", phrase)["suggestions"]) == ["资产"]
    assert "suggestions" not in search("forge/tree@9 林地")
    assert "suggestions" not in search("不要咖啡杯，别用松树")
    choices = search("松树下的路灯，不要咖啡杯，夜色，三渲二")["suggestions"]
    assert set(choices) == {"资产", "画风", "渲染"}
    assert [h["term"] for h in choices["资产"]] == ["松树", "路灯"]
    for group in choices.values():
        for hit in group:
            call(*hit["next"])
    run("search", phrase, "--out", d/"guess.json", error="没有命中")
    assert not (d/"guess.json").exists()
    for key in ["沿线排列", "沿曲面铺鳞片", "半圆", "布匹", "百叶窗", "线脚"]:
        path = d / (key + ".json")
        call("search", key, "--out", path)
        call("check", path)
    assert first("沿线排列", "--with", "studio/case@1")[-1] == "studio/case@1"
    assert call("surface", d/"沿曲面铺鳞片.json", "面", "0.5", "0.5")["frames"][0]["worldNormal"]
    assert first("外部脚本") == ["pack", "FILE", "NEW"]
    for points, expected in [([[0, 0], [0, 1], [0, 1], [1, 1], [1, 0]], "重复"),
                             ([[0, 0], [1, 0], [2, 0], [1, 1]], "共线")]:
        save(d/"bad-edge.json", {"parts": {"rim": {"outline": points, "depth": .05}}})
        err = run("check", d/"bad-edge.json", error=expected)
        assert all(k in err for k in ("parts.rim.outline", "profiles.main[", "outline[1]", "outline[2]"))
    # The seventh of fourteen hinged windows. Local child coordinates must
    # stay fixed, while vertices move around the same authored hinge.
    source = d/"百叶窗.json"
    doc = read(source)
    slots = doc["repeat"]["slots"] = [dict(key=str(i), position=[i, 0, 0]) for i in range(1, 15)]
    save(source, doc)
    path = "窗/7"
    after, paint = d/"opened.json", d/"paint.json"
    call("locate", source, "--id", path, "--params", '{"yaw":60}', "--out", after)
    call("locate", after, "--id", path+"/上", "--params", '{"color":"#FFD895"}', "--out", paint)
    for src in (source, after, paint):
        call("pack", src, src.with_suffix(""))
    a, b, c = [rows(read(src.with_suffix("")/"pack.json")) for src in (source, after, paint)]
    assert len(a) == 14*7 and a.keys() == b.keys() == c.keys()
    assert [i for i in a if a[i] != b[i]] == [path]
    assert [i for i in b if b[i] != c[i]] == [path+"/上"]
    assert abs(b[path]["position"][0]-7.225) < 1e-8
    vertices, colors, faces, ids = load(paint.with_suffix("")/"pack.json")
    assert len(colors) == len(vertices) and len(ids) == len(faces)
    face = ids.index(path+"/上")
    assert all(7 < vertices[i][0] < 8 for i in faces[face])
    slots.reverse()
    slots[0]["position"][2] = 1
    fresh, result = d/"new.json", d/"merged.json"
    save(fresh, doc)
    call("reapply", paint, fresh, result, "--base", source)
    merged = read(result)
    assert merged["repeat"]["slots"][7]["yaw"] == 60
    assert merged["repeat"]["slots"][0] == slots[0] and merged["edits"] == read(paint)["edits"]
    slots[7]["yaw"] = 30
    save(fresh, doc)
    run("reapply", after, fresh, d/"conflict.json", "--base", source, error="摆位冲突")
    assert not (d/"conflict.json").exists()
    doc["repeat"]["pivot"] = [1, 0]
    save(fresh, doc)
    run("check", fresh, error="pivot")
    print("OK  catalog suggestions, original outline indices, hinged batch, one slat and pack owners")


def topics(d):
    assert call() == call("guide", "--short") == call("search", "--short")
    assert "search --in" in run("--help") and "search --full" in run("search", "--help")
    index = call("search")
    assert not call("search", cwd=d)["画风"]
    looks = scoped("画风")
    assert len(looks["hits"]) == looks["nextOffset"] == 3
    labels = {h["id"]: h["purpose"].split("，")[0] for h in looks["hits"]}
    labels.update(looks["otherLooks"])
    assert list(labels.values()) == index["画风"]
    assert set(labels) == {p.stem for p in (ROOT / "art").glob("*@*.json")}
    for key, name in labels.items():
        assert scoped("画风", name)["hits"][0]["id"] == key
    assert "otherLooks" not in scoped("画风", "--offset", "3")
    assert "otherLooks" not in scoped("画风", "古风")
    assert first("提高完成度") == ["search", "--in", "画风"]
    assert all(h["id"] != "画风" for h in search("提高完成度", cwd=d)["hits"])
    assert first("三渲二")[-1] == "render/ink@1.json"
    assert scoped("画风", "色块")["hits"][0]["id"] == "cel@1"
    assert index["工具"] == scoped("工具")["topics"]
    assert index["资产"] == scoped("资产")["topics"]
    assert first("从零起形") == ["search", "自由起形"]
    assert not scoped("工具", "自然植被")["hits"]
    assert [h["query"] for h in search("自然植被")["hits"]] == index["资产"]["自然植被"]
    assert [h["query"] for h in search("自然植被", "--offset", "3")["hits"]] == search("自然植被")["more"]
    sample = scoped("资产", "随便看看")["hits"]
    assert len({h["id"] for h in sample if h["section"] == "资产"}) == 3
    run("search", "随便看看", "--out", d/"unused.json", error="只浏览")
    assert not (d/"unused.json").exists()
    for words in (["画风"], ["渲染"], ["松树"], ["松树", "林地"], ["砖", "--offset", "3"]):
        assert call("search", *words) == search(*words)
    assert call("search", "画风") == scoped("画风")
    assert call("search", "渲染") == scoped("渲染")
    assert first("咖啡馆", "草稿") == first("占位", "咖啡馆") == first("咖啡馆")
    assert first("咖啡馆 起形") == first("咖啡馆")
    assert call("search", "配色") == call("search", "调色") == scoped("画风")
    assert first("改色") == first("换色") == ["locate", "FILE", "部位"]
    assert first("批量改色") == ["style", "--example"]
    assert first("咖啡杯")[1] == "cafe:latte@1"
    assert first("店招", "咖啡杯")[1] == "cafe:insignia@1"
    assert first("杯把")[1] == "cafe:handle@1"
    assert all(row["kind"] == "preset" for row in search("松树")["hits"])
    assert first("松树 换色") == ["style", "autumn@1"]
    rule = scoped("工具", "树枝规则")["hits"][0]
    assert rule["kind"] == "tool" and rule["next"] == first("树枝规则")
    assert "--branches" in call(*rule["next"])["viewer"]
    assert not scoped("资产", "树枝规则")["hits"]
    assert first("细化") == ["guide", "--short", "FILE"]
    assert scoped("工具", "用蓝砖砌墙")["hits"][0]["next"] == first("用蓝砖砌墙")
    assert search("风格") == scoped("art")
    assert search("画风 色块") == scoped("画风", "色块")
    assert scoped("assets", "cafe:leg@1")["hits"][0]["part"]
    for section, excluded in [("工具", "咖啡杯"), ("资产", "三渲二"), ("画风", "换季"), ("渲染", "蓝莓")]:
        assert not scoped(section, excluded)["hits"]
        ids = set()
        start = 0
        while True:
            page = scoped(section, "--offset", str(start))
            assert page["section"] == section
            for item in page["hits"]:
                assert not item.get("part") and item["id"] not in ids
                ids.add(item["id"])
                if section == "资产":
                    assert item["kind"] not in {"technique", "rule", "detail", "art", "render"}
                if section == "工具":
                    assert item["kind"] not in {"style", "scene", "art", "render", "kept"}
                if section in {"画风", "渲染"}:
                    assert item["kind"] == ("art" if section == "画风" else "render")
            start = page["nextOffset"]
            if start is None:
                break
            assert start == len(ids)
        assert len(ids) == page["total"] > 0
    assert not scoped("画风", cwd=d)["hits"]
    run("search", "--in", "unknown", error="--in")
    run("search", "--in", "画风", "色块", "--with", "cafe:latte@1", error="--with")
    for name in ("art", "render", "project", "scenes"):
        (d / name).mkdir()
    save(d / "project/bad.json", {"assets": False})
    save(d / "art/other@1.json", read(ROOT / "art/dusk@1.json"))
    save(d / "art/dusk@1.json", read(ROOT / "art/dusk@1.json"))
    save(d / "render/bad@1.json", {})
    # Untrusted metadata cannot supply arbitrary verbs or substitute a missing version.
    save(d / "scenes/look@1.json", dict(read(ROOT / "scenes/cafe@1.json"), recipe="../other.json"))
    run("guide", "--short", "scenes/look@1.json", cwd=d, error="project-relative")
    isolated = scoped("art", cwd=d)
    assert isolated["total"] == 1 and isolated["hits"][0]["id"] == "dusk@1"
    assert isolated["invalidCards"]["total"] == 1, isolated
    assert scoped("工具", "砌墙", cwd=d)["total"] == 1
    print("OK  scoped pages, editable parts, tagged cup, isolated invalid catalogs")


def drawings(d):
    d.mkdir()
    for term in ('水面', '同形', '自动 LOD', '风吹草'):
        name = d / (term + '.json')
        call('search', term, '--out', name)
        assert call('check', name)['triangles'] > 0
    assert read(d/'风吹草.json')['assets'][0]['source'] == 'forge/grass@1.1.0'
    assert call('pack', d/'同形.json', d/'oak')['prototypes'] == 1
    assert first('LOD') == ['detail', '--example']
    assert "贴在上面" in search("贴面")["hint"]
    sloped = scoped("工具", "贴在上面", cwd=d)["example"]
    assert sloped == search("被遮挡", cwd=d)["example"]
    save(d / "roof.json", sloped)
    call("build", "roof.json", "roof", cwd=d)
    placed = rows(read(d / "roof/layout.json"))
    assert placed["底板"]["rotation"] == placed["饰片"]["rotation"] != [0, 0, 0, 1]
    assert "drawing" in search("原坐标")["hits"][0]["purpose"]
    for key, source, params, patch in [
        ("flag", "sweep@1", search("剪影")["example"]["parts"]["剪影"],
         {"depth": 0.05, "rim": [10, 20, 30]}),
        ("line", "sweep@1", search("弯线")["example"]["parts"]["弯线"], {"width": 0.03}),
        ("tile", "rounded-box@1", {"size": [1, 0.5, 1]}, {"size": [1, 0.3, 2]}),
    ]:
        old, new = d / (key + ".json"), d / (key + "-edit.json")
        doc = {"format": 1, "seed": 42,
               "assets": [{"id": "a", "source": "forge/" + source, "params": params}],
               "scene": [{"id": key, "asset": "a"}]}
        save(old, doc)
        call("locate", old, "--id", key, "--params", json.dumps(dict(patch, roll=12)), "--out", new)
        assert read(old) == doc and read(new)["assets"][0]["params"] == dict(params, **patch)
        assert read(new)["scene"][0]["roll"] == 12
        call("build", new, d / key)
    run("locate", old, "--id", "tile", "--params", '{"scale":[1,2,1]}',
        "--out", d / "invalid.json", error="等比缩放")
    assert not (d / "invalid.json").exists()
    print("OK  search to slope contact, editable full drawings, uniform scale hint")


def stages(d):
    scene = call(*first("咖啡馆"))
    src = ROOT / scene["currentInput"]
    original = src.read_bytes()
    own = d / "my room.json"
    data = read(src)
    data["assets"][0]["params"]["color"] = [12, 36, 98]
    save(own, data)
    guide = call("guide", "--short", own)
    for step, path, template in (("draft", "rough", "next"), ("build", "detail", "refine")):
        args = guide[step]
        assert args[0] == scene[template][0] and args[1] == str(own)
        args[2] = d / path
        result = call(*args)
        assert not result["warnings"] and len(obj(d / path)[1]) == result["triangles"]
    rough, fine = (rows(read(d / name / "layout.json")) for name in ("rough", "detail"))
    assert len(rough) == 159 and len(fine) == 535
    roots = [k for k, v in rough.items() if v["parent"] is None]
    assert set(roots) == {k for k, v in fine.items() if v["parent"] is None}
    for k in roots:
        for field in ("position", "rotation", "scale", "seed"):
            assert rough[k][field] == fine[k][field]
    assert rough["tables/r0c0"]["params"]["color"] == [12, 36, 98]
    assert fine["tables/r1c0/left/seat"]["params"]["color"] == [254, 177, 49]
    assert src.read_bytes() == original
    print("OK  cup and room discovered, draft to detail, all root transforms, seeds and gold seat")


def blockouts(d):
    d.mkdir()
    assert first("占位块") == first("占位")
    assert first("地砖") == first("路面")
    assert "yaw" in str(search("旋转")["hits"])
    assert scoped("画风", "--short") == scoped("画风")
    assert first("旅行箱 占位") == first("旅行箱占位块") == ["show", "atelier:trunk@1", "--draft"]
    run("show", "forge/tree@1", "--draft", error="missing exact version")
    run("show", "forge/wall@1.0.0", "--draft", error="expected generator")
    case = call(*first("旅行箱 占位"))
    case["scene"][0].update(position=[0.25, 0, -0.15], yaw=-14)
    scene = call("show", "cafe:table@1", "cafe:table@1", "harbor:boulevard@1", "--draft")
    assert len(scene["scene"]) == 3 and len(scene["refine"]) == 2
    assert scene["scene"][0]["asset"] == scene["scene"][1]["asset"]
    for name, doc, part, item, expected in [
        ("case", case, "锁扣中心", "p1/boss", 38),
        ("street", scene, "坐垫", "p2/left/seat", 216)
    ]:
        folder = d / name
        folder.mkdir()
        path = folder / "editable.json"
        save(path, doc)
        guide = call("guide", "--short", path)
        assert "yaw" in guide["hint"] and "draft" in guide
        call("build", path, folder / "before")
        located = call("locate", path, part)
        if name == "case":
            assert located["status"] == "unique" and call("locate", path, "锁扣")["total"] == 3
            public = call("show", located["hits"][0]["source"], "--brief")
            assert located["colorHelp"] == {k: public["params"][k]["help"] for k in ("color", "accent")}
            assert "profile" in located["colorHelp"]["accent"]
            assert "colorHelp" not in call("locate", path, "锁扣")
        hit = next(h for h in located["hits"] if h["id"] == item)
        doc["edits"] = [{"id": item, "asset": hit["asset"], "params": {"color": [5, 218, 226]}}]
        save(path, doc)
        call("build", path, folder / "draft", "--draft")
        call("build", path, folder / "fine")
        rough, old, new = (rows(read(folder / key / "layout.json")) for key in ("draft", "before", "fine"))
        for k in rough:
            for field in ("position", "rotation", "scale", "seed"):
                assert rough[k][field] == new[k][field]
        old[item]["params"]["color"] = [5, 218, 226]
        assert old == new
        (a, f), (b, g) = (obj(folder / key) for key in ("before", "fine"))
        assert len(a) == len(b) and f == g and all(x[:3] == y[:3] for x, y in zip(a, b))
        assert sum(x != y for x, y in zip(a, b)) == expected
        if name == "case":
            assert all(v[2] == 0 for v in hit["params"]["profile"])
            doc["edits"][0]["params"] = {"accent": [5, 218, 226]}
            save(path, doc)
            call("build", path, folder / "accent")
            assert (folder / "before/scene.obj").read_bytes() == (folder / "accent/scene.obj").read_bytes()
    # Explicit role labels on a preset keep priority over the source names.
    proj = d / "project"
    proj.mkdir()
    save(proj / "craft.json", {"assets": [{"id": "box", "source": "studio/case@1"}]})
    save(d / "forge.labels.json", {"roles": {"studio/case@1": {"boss": "源名", "lock": "外框"},
                                            "craft:box@1": {"boss": "自定义"}}})
    save(d / "probe.json", call("show", "craft:box@1", "--draft", cwd=d))
    for label, expected in [("自定义", 1), ("外框", 1), ("源名", 0)]:
        assert call("locate", "probe.json", label, cwd=d)["total"] == expected
    print("OK  generated blockouts, exact roles and inherited names, just 38 / 216 vertices recolored")


def viewer(d):
    # The viewer's bundler requires only the standard library. The optional
    # browser probe separately checks the real Three.js archive and shaders.
    from inspector.preview_pack import bundle, profiles
    from print_profiles import palette, settings
    art = call(*first("暮蓝"))
    assert art["next"] == ["build", "输入", "NEW", "--art", "art/dusk@1.json"]
    opts = {"prints": {"art": [{"name": "蓝", "value": palette(ROOT / art["next"][4])}],
                       "render": [{"name": "线", "value": settings(ROOT / "render/ink@1.json")}],
                       "keep": ["p1/boss"]}}
    path = d / "view.json"
    save(path, call("show", "atelier:trunk@1", "atelier:trunk@1", "--draft"))
    call("pack", path, d / "pack")
    pack = d / "pack/pack.json"
    original = pack.read_bytes()
    page = bundle([pack], opts, [])
    assert 'export function createPrintLook' in page and page.count('"protectInk":true') == 1
    opts["prints"]["keep"] = ["p2"]
    assert bundle([pack], opts, []).count('"protectInk":true') == 33
    for key in ("p3", "p1/bos"):
        opts["prints"]["keep"] = [key]
        try:
            bundle([pack], opts, [])
            raise AssertionError(key)
        except ValueError as exc:
            assert "--keep" in str(exc)
    assert 'export function createPrintLook' not in bundle([pack], {}, [])
    assert pack.read_bytes() == original
    assert 'function windField(' not in page and 'function plantDetail(' not in page
    # New vegetation offers local looks without changing the initial colors.
    plant = d / "leaf.json"
    for version in ("1.4.0", "1.5.0"):
        save(plant, call("show", "forge/tree@" + version, "--example"))
        call("pack", plant, d / version)
        pack = d / version / "pack.json"
        page = bundle([pack], {}, [])
        assert '"auto":true' in page and '"id":"cel@1"' in page
    wood = bundle([pack], {"finishes": {"default": "wood"}}, [])
    assert 'export function createPrintLook' not in wood
    assert 'function windField(' in wood and 'function plantDetail(' in wood
    assert '"id":"cel@1"' not in bundle([pack], {"prints": {"art": [], "render": [], "keep": []}}, [])
    # The new viewer builds its own index ranges, also when paused.
    marker = 'function plantDetail('
    assert marker in page and marker in bundle([pack], {"wind": [0, 0]}, [])
    for view in ({"model": True}, {"lod": False}):
        assert marker not in bundle([pack], view, [])
    for bad in ("off", 1, None):
        try:
            bundle([pack], {"lod": bad}, [])
            raise AssertionError(bad)
        except ValueError as exc:
            assert "lod" in str(exc)
    # Motion is optional. A calm landscape reproduces the static renderer,
    # without removing an independently enabled river.
    assert 'function windField(' in page
    assert 'function windField(' in bundle([pack], {"wind": [-1.2, 0]}, [])
    assert 'function windField(' not in bundle([pack], {"model": True}, [])
    calm = bundle([pack], {"wind": [0, 0], "finishes": {"bay": "shallows"}}, [])
    assert 'function windField(' not in calm and 'function shoreField(' in calm
    for bad in ("left", [True, 0], [1], [0, float("inf")]):
        try:
            bundle([pack], {"wind": bad}, [])
            raise AssertionError(bad)
        except ValueError as exc:
            assert "wind" in str(exc)
    # The matching is by exact card ID, not list order or filename.
    card = read(ROOT / "art/mini@1.json")
    name = d / "renamed.json"
    save(name, card)
    assert profiles([name], [], [])["art"][0]["vegetation"] == {"crown": "felt", "trunk": "felt"}
    save(name, dict(card, vegetation={"trunk": "metal"}))
    assert profiles([name], [], [])["art"][0]["vegetation"] == {"trunk": "metal"}
    for bad in ({"crown":"metal"}, {"trunk":"enamel"}, {"crown":[]}, None):
        try:
            bundle([pack], {"vegetation": bad}, [])
            raise AssertionError(bad)
        except ValueError as exc:
            assert "vegetation" in str(exc)
    save(name, dict(card, vegetation={"crown":"bogus"}))
    try:
        profiles([name], [], [])
        raise AssertionError("invalid finish")
    except ValueError as exc:
        assert "vegetation.crown" in str(exc)
    print("OK  interactive look optional, single ID or whole group kept, missing IDs rejected")


def images(d):
    # The shortcut must preview the whole single zone and keep the plan editable.
    plan = d/'lawn.json'
    call('search', '铺满草地', '--out', plan, '--preview')
    call('world-plan', plan, d/'lawn-plan')
    call('world-build', d/'lawn-plan/world.json', d/'lawn-export', 'r0c0')
    for key in ('scene.obj', 'layout.json'):
        assert (d/'lawn'/key).read_bytes() == (d/'lawn-export/r0c0'/key).read_bytes()
    data = read(plan)
    data['zones']['columns'] = 2
    save(d/'many.json', data)
    run('build', d/'many.json', d/'partial', '--preview', error='world-plan')
    assert not (d/'partial/scene.obj').exists()
    def guide(section, query):
        return call(*scoped(section, query)["hits"][0]["next"])["next"]
    art, render = guide("画风", "暮蓝"), guide("渲染", "描边")
    assert art[:3] == render[:3] == ["build", "输入", "NEW"]
    save(d / "cup.json", call(*first("咖啡杯")))
    call("build", d / "cup.json", d / "cup")
    source = d / "cup/scene.obj"
    base = source.read_bytes()
    # moon install copies just the executable. Even with an adjacent
    # moon.mod, an unrelated project's scripts must never be executed.
    exe = copy2(CLI, d / "forge")
    copy2(ROOT / "moon.mod", d)
    (d / "scripts").mkdir()
    (d / "scripts/preview.py").write_text("raise SystemExit(91)")
    env = dict(os.environ, FORGE_PYTHON=sys.executable)
    for tool, dest in [(CLI, "source"), (exe, "installed")]:
        subprocess.run([tool, "build", "cup", dest, "--render", "relief@1"], cwd=d,
                       env=env, check=True, capture_output=True, timeout=60)
    for file in ("preview.png", "preview.json"):
        assert (d / "source" / file).read_bytes() == (d / "installed" / file).read_bytes()
    assert "occlusion" not in read(d / "installed/preview.json")

    def installed(doc, name, *args):
        save(d / (name + ".json"), doc)
        result = subprocess.run([exe, "build", name + ".json", name, *args], cwd=d,
                                env=env, check=True, capture_output=True, timeout=60)
        report = json.loads(result.stdout)
        assert report.get("occlusion") == read(d / name / "preview.json").get("occlusion")
        return report

    # Measure both halves of the same view. Protected pixels keep the ungraded
    # RGB and original contrast; the other half must respond to the new look.
    import numpy as np
    from PIL import Image
    doc = {"parts": {name: {"size":[.7,1,.1], "position":[x,0,0], "color":"#DF4A29"}
                     for name, x in [("hero", -.55), ("hero2", .55)]}}
    installed(doc, "plain", "--preview", "--eye", "0", "0", "1")
    call("build", d/"plain", d/"faded", "--like", d/"plain", "--mist", "0.8", "--keep", "hero")
    a, b = [np.array(Image.open(d/name/"preview.png")) for name in ("plain","faded")]
    assert np.array_equal(a[:,:600],b[:,:600]) and np.any(a[:,600:] != b[:,600:])
    call("build", d/"plain", d/"graded", "--like", d/"faded", "--art", "dusk@1")
    c = np.array(Image.open(d/"graded/preview.png"))
    assert np.array_equal(a[240:640,200:400], c[240:640,200:400]) and np.any(c[:,800:1000] != b[:,800:1000])
    assert read(d/"graded/preview.json")["keep"] == ["hero"]
    run("build", d/"plain", d/"bad-level", "--mist", "1.1", error="--mist")
    # The face and rim make one authored detail. Only the new side of a
    # comparison is diagnosed, without guessing IDs for an existing OBJ.
    mark = {"outline": [[0, 0], [0.4, 0], [0.2, 0.3]], "depth": 0.03, "at": [0, 0.8, 0]}
    doc = {"parts": {"wall": {"size": [2, 2, 1]}, "mark_1": mark}}
    hidden = installed(doc, "hidden", "--preview", "--eye", "0", "0", "1")["occlusion"]
    assert hidden["count"] == 1
    assert hidden["examples"] == [{"id": "mark_1", "behind": "wall", "count": 1}]
    mark["at"] = "wall.front"
    assert "occlusion" not in installed(doc, "shown", "--compare", "hidden")
    assert read(d / "shown/preview.json")["camera"] == read(d / "hidden/preview.json")["camera"]

    def draw(name, flags, error=None):
        target = d / (name + ".png")
        r = subprocess.run([sys.executable, "-W", "error", "scripts/preview.py", source, *flags, "--output", target],
                           capture_output=True, cwd=ROOT, timeout=60)
        if error:
            assert r.returncode != 0 and error in r.stderr, r
            return
        assert not r.returncode, r.stderr
        return target.read_bytes()

    # The seven cards shade an identical OBJ. Pixel art can be switched
    # back to the palette alone, and a snapshot replays without its file.
    names = "cel mineral mini noir pixel silhouette wash".split()
    previews = {draw(name, ["--art", ROOT/f"art/{name}@1.json"]) for name in names}
    assert len(previews) == len(names)
    call("build", d/"cup", d/"blocks", "--like", d/"source", "--art", "pixel@1")
    item = read(d/"blocks/preview.json")
    assert item["render"] is None and item["camera"] == read(d/"source/preview.json")["camera"]
    call("build", d/"cup", d/"solid", "--like", d/"blocks", "--render", "none")
    assert read(d/"solid/preview.json")["paletteOnly"]
    call("build", d/"cup", d/"solid-again", "--like", d/"solid")
    assert (d/"solid/preview.png").read_bytes() == (d/"solid-again/preview.png").read_bytes()
    bad_art = item["art"]
    bad_art["print"]["pixel"] = 0
    save(d/"bad-art.json", bad_art)
    draw("invalid", ["--art", d/"bad-art.json"], b"art.print.pixel")
    assert source.read_bytes() == base
    print("OK  seven distinct looks, unchanged OBJ and camera, saved palette-only mode, invalid sampling rejected")

    both = art[3:5] + render[3:5]
    ink = draw("ink", both)
    assert ink == draw("again", both)
    assert len({ink, draw("palette", art[3:5]), draw("shading", render[3:5])}) == 3
    draw("ink", both, b"new output")
    # Change only the fitting bounds. No reference geometry or shadows in the output.
    save(d / "fir.json", call(*first("松树")))
    call("build", d / "fir.json", d / "fir")
    ref = d / "fir/scene.obj"
    ref_before = ref.read_bytes()
    framed = draw("view", [*both, "--frame-with", ref])
    assert ink != framed == draw("repeat", ["--frame-with", source, ref, ref, *both])
    assert ref.read_bytes() == ref_before
    draw("view", ["--frame-with", ref], b"new output")
    draw("missing", ["--frame-with", d / "absent.obj"], b"existing OBJ")
    assert not (d / "missing.png").exists()
    bad = read(ROOT / render[4])
    bad["settings"]["bands"] = 0
    save(d / "bad.json", bad)
    draw("bad", ["--render", d / "bad.json"], b"bands")
    assert not (d / "bad.png").exists() and source.read_bytes() == base
    print("OK  independent palette, shading, deterministic PNG, shared framing, rejected corrupt settings and overwrite")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--images", action="store_true")
    with TemporaryDirectory() as tmp:
        folder = Path(tmp)
        if parser.parse_args().images:
            images(folder)
        else:
            scene_words(folder)
            topics(folder)
            drawings(folder / "drawings")
            stages(folder)
            viewer(folder)
            blockouts(folder / "demos")
