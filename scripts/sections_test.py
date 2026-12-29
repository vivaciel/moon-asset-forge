"""Read a short guide, follow actual choices and check untouched outputs."""
import argparse
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from entry_test import call, first, search
from focus import ROOT, obj, read, rows, run, save


def scoped(kind, *args, **kw):
    page = call("search", "--in", kind, *args, **kw)
    assert len(page["hits"]) <= 3
    return page


def topics(d):
    assert call() == call("guide", "--short") == call("search", "--short")
    assert first("咖啡杯")[1] == "cafe:latte@1"
    assert first("店招", "咖啡杯")[1] == "cafe:insignia@1"
    assert first("杯把")[1] == "cafe:handle@1"
    assert all(row["kind"] == "preset" for row in search("松树")["hits"])
    assert first("松树 换色") == ["style", "autumn@1"]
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


def images(d):
    def guide(section, query):
        return call(*scoped(section, query)["hits"][0]["next"])["next"]
    art, render = guide("画风", "暮蓝"), guide("渲染", "描边")
    assert art[:3] == render[:3] == ["python3", "scripts/preview.py", "OBJ"]
    save(d / "cup.json", call(*first("咖啡杯")))
    call("build", d / "cup.json", d / "cup")
    source = d / "cup/scene.obj"
    base = source.read_bytes()

    def draw(name, flags, error=None):
        target = d / (name + ".png")
        r = subprocess.run([sys.executable, "-W", "error", art[1], source, *flags, "--output", target],
                           capture_output=True, cwd=ROOT, timeout=60)
        if error:
            assert r.returncode != 0 and error in r.stderr, r
            return
        assert not r.returncode, r.stderr
        return target.read_bytes()

    both = art[3:5] + render[3:5]
    ink = draw("ink", both)
    assert ink == draw("again", both)
    assert len({ink, draw("palette", art[3:5]), draw("shading", render[3:5])}) == 3
    draw("ink", both, b"new output")
    bad = read(ROOT / render[4])
    bad["settings"]["bands"] = 0
    save(d / "bad.json", bad)
    draw("bad", ["--render", d / "bad.json"], b"bands")
    assert not (d / "bad.png").exists() and source.read_bytes() == base
    print("OK  independent palette, shading, deterministic PNG, rejected corrupt settings and overwrite")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--images", action="store_true")
    with TemporaryDirectory() as tmp:
        folder = Path(tmp)
        if parser.parse_args().images:
            images(folder)
        else:
            topics(folder)
            stages(folder)
