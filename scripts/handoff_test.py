"""Hand off a styled assembly to a project with no original files."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save, unchanged

KEY = "jade-case@1"
FILE = "examples/luggage.json"
STYLE = "worlds/lacquer.json"
SOURCE = "pair/r0c1"


def reject(cwd, *args):
    run(*args, cwd=cwd, error="error:")


def contents(folder):
    return {p.relative_to(folder): p.read_bytes() for p in folder.rglob("*") if p.is_file()}


def compare(source, target, root):
    left, right = read(source / "pack.json"), read(target / "pack.json")
    before, after = rows(left), rows(right)
    parts = {k[len(SOURCE):] for k in before if k == SOURCE or k.startswith(SOURCE + "/")}
    assert len(parts) == 33 and parts == {
        k[len(root):] for k in after if k == root or k.startswith(root + "/")}
    for suffix in parts:
        a, b = before[SOURCE + suffix], after[root + suffix]
        assert a["params"] == b["params"]
        if not suffix:
            continue
        assert (root + a["parent"][len(SOURCE):]) == b["parent"]
        assert all(a[k] == b[k] for k in ("position", "rotation", "scale", "slot"))
        assert left["materials"][a["material"]] == right["materials"][b["material"]]
        assert (source / left["meshes"][a["mesh"]]).read_bytes() == (
            target / right["meshes"][b["mesh"]]).read_bytes()
    assert after[root + "/boss"]["material"] == "jade"
    return after


def author(d):
    with TemporaryDirectory() as tmp:
        a = Path(tmp)
        for name in (FILE, STYLE, "project/atelier.json"):
            (a / name).parent.mkdir(exist_ok=True)
            shutil.copyfile(ROOT / name, a / name)
        inputs = contents(a)
        frozen = json.loads(run("freeze", FILE, cwd=a))
        run("pack", FILE, d / "original", STYLE, cwd=a)
        run("locate", FILE, "--id", SOURCE, "--save", "pick.json", cwd=a)
        about = json.dumps({"purpose": "玉扣旅行箱", "tags": ["玉色"], "note": "保留锁扣材质"})
        args = ["--style", STYLE, "--about", about]
        run("keep", "pick.json", KEY, *args, cwd=a)
        first = contents(a / "shelf")
        assert first and all(str(a).encode() not in data for data in first.values())
        reject(a, "keep", "pick.json", KEY, *args)
        reject(a, "keep", "pick.json", "../escape@1", *args)
        assert first == contents(a / "shelf")
        run("keep", "pick.json", "jade-case@2", *args, cwd=a)
        assert all((a / "shelf" / k).read_bytes() == data for k, data in first.items())
        assert all((a / k).read_bytes() == data for k, data in inputs.items())
        shutil.copytree(a / "shelf", d / "new/shelf")
    return frozen


def place(d):
    new = d / "new"
    assert list(new.iterdir()) == [new / "shelf"]
    search = json.loads(run("shelf", "玉色", cwd=new))
    assert search["total"] == 2 and {r["id"] for r in search["hits"]} == {KEY, "jade-case@2"}
    entry = json.loads(run("shelf", KEY, cwd=new))["hits"][0]
    assert entry["kind"] == "kept" and "studio/case@1" in entry["requires"]
    assert entry["nodes"] == 33 and "jade" in entry["materials"]
    assert not json.loads(run("shelf", "不存在的标记", cwd=new))["total"]
    pose = '{"id":"other","position":[1,0,2],"yaw":90}'
    for name in ("jade-case", "jade-case@99", "玉扣旅行箱"):
        reject(new, "place", name, "-", "invalid", pose)
    reject(new, "place", KEY, "-", "invalid", '{"id":"other","scale":0}')
    assert not (new / "invalid").exists()
    report = json.loads(run("place", KEY, "-", "placed", pose, cwd=new))
    assert {"key": "jade", "count": 1} in report["partMaterials"]
    assert "jade" in search["hits"][0]["materials"] and "--material" in entry["parts"]
    placed = new / "placed"
    initial = contents(placed)
    reject(new, "place", KEY, "-", "placed", pose)
    after = compare(d / "original", placed, "other")
    assert len(after) == 33 and after["other"]["position"] == [1, 0, 2]
    assert abs(after["other"]["rotation"][1] - 2**-.5) < 1e-9
    assert SOURCE not in (placed / "result.json").read_text()
    run("pack", "placed/result.json", "again", "placed/style.json", cwd=new)
    compare(d / "original", new / "again", "other")
    root = json.loads(run("locate", "placed/result.json", "玉扣", cwd=new))
    assert root["hits"][0]["id"] == "other" and "--material" in root["hint"]
    # Follow the returned command without knowing the child path.
    args = ["jade" if a == "KEY" else "boss.json" if a == "PICK" else a for a in report["locate"]]
    found = json.loads(run(*args, cwd=new))
    key = found["hits"][0]["id"]
    assert key == "other/boss" and found["hits"][0]["material"] == "jade" and not found["geometry"]
    trial = json.loads(run("try-edit", "boss.json", '{"sides":16}', "detail", cwd=new))
    run("focus-apply", "detail", cwd=new)
    checked = json.loads(run("check-edit", "detail", "placed/pack.json", trial["checkStyle"], cwd=new))
    assert checked["changes"][0]["material"] == ["jade", "jade"]
    changed = rows(read(new / "detail/verified/pack.json"))
    unchanged(after, changed, {key})
    assert changed[key]["params"] == {**after[key]["params"], "sides": 16}
    assert changed[key]["material"] == "jade" and changed[key]["mesh"] != after[key]["mesh"]
    assert initial == contents(placed)
    print("OK  shelf-only project, two versions, rotated placement, 32 local meshes and editable jade clasp")


def material_checks(d):
    file, style = ROOT / FILE, d / "bindings.json"
    data = read(ROOT / STYLE)
    # Compare the same query with actual exported rows, including inherited bindings.
    data["paths"]["pair/r0c0"] = {"material": "paint"}
    del data["slots"]["leather"]
    data["sources"] = {"forge/lathe@1.0.0": {"material": "hide"}}
    save(style, data)
    run("pack", file, d / "bound", style)
    actual = rows(read(d / "bound/pack.json"))
    for name in ["paint", "gold", "jade", "hide"]:
        result = json.loads(run("locate", file, "--material", name, "--style", style, "--limit", "100"))
        assert {r["id"] for r in result["hits"]} == {k for k, v in actual.items() if v.get("material") == name}
    pick = d / "single.json"
    query = ["locate", file, "--style", style, "--material", "jade"]
    run(*query, "--save", pick)
    run(*query, "--save-set", d / "single-set.json")
    data["materials"]["jade"]["roughness"] = .95
    save(style, data)
    reject(ROOT, "try-edit", pick, '{"sides":16}', d / "stale")
    reject(ROOT, "locate", file, "--check-set", d / "single-set.json")
    blocked = d / "blocked.json"
    data["paths"]["pair/r0c0/boss"] = {"material": "jade"}
    save(style, data)
    multiple = json.loads(run(*query, "--limit", "1", "--save", blocked))
    assert multiple["total"] == 2 and not blocked.exists()
    assert json.loads(run(*query, "--under", SOURCE))["total"] == 1
    data["paths"]["pair/r0c0"] = {"external": "host/model", "version": "1"}
    data["paths"][SOURCE + "/boss"].update(external="host/part", version="1")
    save(style, data)
    external = json.loads(run(*query, "--save", blocked))
    assert external["status"] == "external" and external["total"] == 1 and not blocked.exists()
    del data["materials"]["jade"]
    save(style, data)
    reject(ROOT, *query)
    reject(ROOT, "locate", file, "--material", "jade")
    print("OK  actual material precedence, inherited values, stale style, multiple matches and hidden children")


def borrow(d, doc):
    new = d / "new"
    target = "row/r0c0"
    doc.update(seed=902, edits=[])
    doc["scene"][0].update(id="row", position=[0, .4, 4], yaw=60)
    save(new / "shop.json", doc)
    style = read(ROOT / STYLE)
    style.pop("paths")
    save(new / "shop-style.json", style)
    run("pack", "shop.json", "before", "shop-style.json", cwd=new)
    before = rows(read(new / "before/pack.json"))

    def trial(name, *flags):
        return json.loads(run("borrow", KEY, "shop.json", name, "--style", "shop-style.json",
                              *flags, "--ids", target, cwd=new))

    run("place", KEY, "shop.json", "plus", '{"id":"third","position":[-2,0,-2]}',
        "--style", "shop-style.json", cwd=new)
    plus = compare(d / "original", new / "plus", "third")
    assert len(plus) == len(before) + 33 and all(plus[k] == v for k, v in before.items())
    assert trial("look")["applied"] == 1
    after = compare(d / "original", new / "look", target)
    unchanged(before, after, {target + suffix for suffix in ("", "/boss", "/body", "/lid")})
    run("pack", "look/result.json", "rebuilt", "look/style.json", cwd=new)
    assert compare(d / "original", new / "rebuilt", target) == after
    assert trial("patch", "--edit")["applied"] == 1
    patch = rows(read(new / "patch/pack.json"))
    assert patch[target + "/boss"]["material"] == "gold"
    assert patch[target + "/boss"]["params"] == after[target + "/boss"]["params"]
    # An existing material with the same name must never be silently replaced.
    style["materials"]["jade"]["roughness"] = .45
    save(new / "shop-style.json", style)
    conflict = trial("palette")
    assert conflict["conflicts"] == 1 and "jade" in conflict["targets"][0]["reason"]
    assert not (new / "palette/result.json").exists()
    style["materials"]["jade"]["roughness"] = .15
    style["paths"] = {target + "/boss": {"material": "hide"}}
    save(new / "shop-style.json", style)
    assert trial("conflict")["conflicts"] == 1 and not (new / "conflict/result.json").exists()
    assert read(new / "shop.json") == doc and read(new / "shop-style.json") == style
    style.pop("paths")
    save(new / "shop-style.json", style)
    doc["edits"].append(dict(id=target, asset="box", params={"color": [61, 9, 142]}))
    save(new / "shop.json", doc)
    assert trial("protected")["conflicts"] == 1 and not (new / "protected/result.json").exists()
    assert read(new / "shop.json") == doc and read(new / "shop-style.json") == style
    print("OK  borrowed into independent rotated pair, seed and neighbour retained, protected material conflict")


def dependency_checks(d):
    # Reject a removed generator version or code drift even if metadata remains.
    broken = d / "broken"
    broken.mkdir()
    path = broken / "shelf" / (KEY + ".json")
    path.parent.mkdir()
    record = read(d / "new/shelf" / path.name)
    model = next(x for x in record["recipe"]["assets"] if x.get("source") == "studio/case@1")
    model["source"] = "studio/case@999"
    save(path, record)
    reject(broken, "place", KEY, "-", "missing", '{"id":"item"}')
    model["source"] = "studio/case@1"
    model["params"]["segments"] = 3
    save(path, record)
    reject(broken, "place", KEY, "-", "drift", '{"id":"item"}')
    assert not (broken / "missing").exists() and not (broken / "drift").exists()
    print("OK  missing generator and changed geometry fail before writing a candidate")


def portable_chair(d):
    # Exercise the fallback even on the machine that wrote the bundled file.
    # Only the stored key changes here. The SDK test varies the actual mesh.
    work = d / "portable"
    path = work / "shelf/sea-seat@1.json"
    path.parent.mkdir(parents=True)
    record = read(ROOT / "shelf" / path.name)
    proof = record["proof"]
    legs = [r for r in proof["instances"] if "/leg" in r["id"]]
    assert len(legs) == 4 and len({r["mesh"] for r in legs}) == 1
    old, other = legs[0]["mesh"], "m0000000000000000"
    proof["meshes"].pop(old)
    proof["meshes"][other] = f"meshes/{other}.json"
    for leg in legs:
        leg["mesh"] = other
    checks = record["meshChecksV1"]
    checks[other] = checks.pop(old)
    save(path, record)
    original = path.read_bytes()
    args = ("place", "sea-seat@1", "-")
    assert json.loads(run(*args, "local", cwd=work))["exact"]
    local = read(work / "local/pack.json")
    assert other not in local["meshes"] and path.read_bytes() == original
    assert all((work / "local" / p).is_file() for p in local["meshes"].values())

    for case in ("missing", "wrong", "material", "pose", "alias", "path"):
        bad = deepcopy(record)
        manifest = bad["proof"]
        leg = next(r for r in manifest["instances"] if "/leg" in r["id"])
        if case == "missing":
            del bad["meshChecksV1"]
        elif case == "wrong":
            bad["meshChecksV1"][other] = "mwrong"
        elif case == "material":
            bad["style"]["materials"]["default"]["roughness"] = .1
        elif case == "pose":
            leg["position"][0] += .001
        elif case == "alias":
            leg["mesh"] = next(k for k in checks if k != other)
        else:
            manifest["meshes"][other] = "meshes/not-the-recorded-file.json"
        save(path, bad)
        run(*args, case, cwd=work, error="kept output changed")
        assert not (work / case).exists()
    print("OK  shared mesh replay, local keys, strict fallback and six rejected changes")


def chair(d):
    # New author starts with the project shelf alone, never the old town.
    new = d / "chair"
    shutil.copytree(ROOT / "shelf", new / "shelf")
    steps = []

    def call(*args):
        raw = run(*args, cwd=new)
        result = json.loads(raw)
        steps.append(dict(args=args, bytes=len(raw.encode()), result=result))
        return result

    found = call("shelf", "海蓝坐垫")
    key = next(x["id"] for x in found["hits"] if "餐椅" in x["purpose"])
    placed = call("place", key, "-", "shop", '{"id":"reading","position":[1,0,2],"yaw":90}')
    assert placed["exact"] and placed["impact"]["instances"] == 12
    before = rows(read(new / "shop/pack.json"))
    assert before["reading/seat"]["params"]["color"] == [24, 105, 166]
    assert before["reading/pad"]["params"]["color"] == [223, 74, 48]
    assert all("seaTable" not in k for k in before)
    selected = call("locate", "shop/result.json", "坐垫", "--in", "海蓝", "--save", "pick.json")
    assert selected["hits"][0]["id"] == "reading/seat"
    call("try-edit", "pick.json", '{"segments":3}', "change")
    call("focus-apply", "change")
    call("check-edit", "change", "shop/pack.json")
    after = rows(read(new / "change/verified/pack.json"))
    unchanged(before, after, {"reading/seat"})
    assert after["reading/seat"]["params"] == {**before["reading/seat"]["params"], "segments": 3}
    save(d / "chair-steps.json", steps)
    print("OK  new author: discovery and placement bytes", sum(s["bytes"] for s in steps[:2]),
          "with subsequent single-seat change", sum(s["bytes"] for s in steps))

    # A different project recipe already has standard chairs and a protected exception.
    cafe = "examples/cafe.json"
    run("pack", cafe, d / "cafe")
    old = rows(read(d / "cafe/pack.json"))
    left, window = "tables/r0c0/left", "tables/r1c0/left"
    for mode, flags, fields in [("look", [], ["/seat", "/pad"]), ("patch", ["--edit"], ["/seat"])]:
        out = d / ("chair-" + mode)
        result = json.loads(run("borrow", key, cafe, out, *flags, "--ids", left, window))
        assert result["conflicts"] == 1 and result["applied"] == 1
        current = rows(read(out / "pack.json"))
        unchanged(old, current, {left + k for k in fields})
        assert current[left + "/seat"]["params"]["color"] == [24, 105, 166]
        if mode == "look":
            for src, row in before.items():
                dest = current[left + src[len("reading"):]]
                if src != "reading":
                    assert all(dest[k] == row[k] for k in ("position", "rotation", "scale"))
                if "mesh" in row:
                    assert (new / "shop/meshes" / (row["mesh"] + ".json")).read_bytes() == (
                        out / "meshes" / (dest["mesh"] + ".json")).read_bytes()
    # A saved query can target a separate project recipe, without a donor in the file.
    selection = d / "left-set.json"
    query = json.loads(run("locate", cafe, "左椅", "--limit", "1", "--save-set", selection))
    assert query["total"] == 4 and read(selection)["format"] == 2
    batch = d / "all-left"
    result = json.loads(run("borrow", key, cafe, batch, "--set", selection))
    assert not result["sourceSkipped"] and result["applied"] == 3 and result["conflicts"] == 1
    changed = {k + suffix for k in read(selection)["ids"] if k != window for suffix in ("/seat", "/pad")}
    unchanged(old, rows(read(batch / "pack.json")), changed)
    assert json.loads(run("shelf", "餐椅"))["standard"] > 0
    print("OK  independent cafe: one patch vs two appearance changes, protected window seat")


def verify(d):
    chair(d)
    portable_chair(d)
    material_checks(d)
    doc = author(d)
    saved = contents(d / "new/shelf")
    place(d)
    borrow(d, doc)
    dependency_checks(d)
    assert contents(d / "new/shelf") == saved


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("--keep", type=Path)
    options = cli.parse_args()
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    if options.keep:
        options.keep.mkdir()
        verify(options.keep.resolve())
    else:
        with TemporaryDirectory() as tmp:
            verify(Path(tmp))
