"""Exercise discovery through the native CLI, with only Python's standard library."""
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/native/debug/build/cmd/forge/forge.exe"


def run(*args, cwd=ROOT, error=None):
    result = subprocess.run([CLI, *args], cwd=cwd, text=True, capture_output=True, timeout=30)
    if error is None:
        assert result.returncode == 0, (args, result.stdout, result.stderr)
    else:
        assert result.returncode == 1 and error in result.stdout, (args, error, result)
    return result.stdout


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")


def search(query):
    return [json.loads(line) for line in run("list", query).splitlines()]


def build(path, out, cwd=ROOT):
    info = json.loads(run("build", path, out, cwd=cwd))
    assert info["vertices"] and info["triangles"] and not info["warnings"]
    return (out / "layout.json").read_bytes(), (out / "scene.obj").read_bytes()


def street(tmp):
    shops = [r for r in search("商铺") if r["kind"] == "group" and r["id"].startswith("harbor:")]
    assert {"harbor:ochre@1", "harbor:mint@1", "harbor:ivory@1"} <= {r["id"] for r in shops}
    sample = tmp / "sample.json"
    for row in shops:
        info = json.loads(run("show", row["id"]))
        assert all(info[k] == v for k, v in row.items())
        assert info["version"] == "1"
        write(sample, info["example"])
        layout, _ = build(sample, tmp / "sample")
        unit = json.loads(layout)["assets"][0]
        assert info["footprint"] == dict(unit="m", size=unit["size"],
                                         radius=unit["radius"], anchor=unit["anchor"])

    key = next(r["id"] for r in shops if "两层" in r["purpose"])
    spec = json.loads(run("show", key))
    assert spec["footprint"] == dict(unit="m", size=[4, 6.5, 3.4], radius=None, anchor=[0, 0, 0])
    # A separate recipe uses only a reference. Give two shops the same definition.
    recipe = spec["example"]
    recipe["scene"].append(dict(id="east", asset="unit", position=[5, 0, 0]))
    live = tmp / "street.json"
    write(live, recipe)
    before, original = build(live, tmp / "before")
    sign = next(r for r in search("招牌") if r["id"].startswith("harbor:"))
    hits = [json.loads(line) for line in run("find", live, sign["id"]).splitlines()]
    assert len(hits) == 2
    edit = next(h["edit"] for h in hits if h["id"].startswith("east/"))
    color = [183, 35, 92]
    edit["params"]["color"] = color
    recipe["edits"] = [edit]
    write(live, recipe)
    after, painted = build(live, tmp / "after")
    expected = json.loads(before)
    target = next(n for n in expected["instances"] if n["id"] == edit["id"])
    assert target["params"]["color"] != color
    target["params"]["color"] = color
    assert expected == json.loads(after)
    # Actual OBJ: changed RGB only, on the east shop. All triangles and XYZ stay put.
    left, right = original.splitlines(), painted.splitlines()
    assert len(left) == len(right) and original != painted
    for a, b in zip(left, right):
        if a == b:
            continue
        fields = b.split()
        assert a.startswith(b"v ") and a.split()[:4] == fields[:4]
        assert float(fields[1]) > 4 and [round(float(c) * 255) for c in fields[4:]] == color
    frozen = tmp / "locked.json"
    frozen.write_text(run("freeze", live), encoding="utf-8")
    data = json.loads(frozen.read_bytes())
    assert all("ref" not in a and a["id"] != "harbor:boat@1" for a in data["assets"])
    assert data["edits"] == [edit]
    assert (after, painted) == build(frozen, tmp / "replay", cwd=tmp)
    run("show", "harbor:mint@2", error="forge list harbor:mint")
    assert json.loads(run("show", "paths:panel@1"))["footprint"]["anchor"] == [0.36, 0, 0.24]
    pole = json.loads(run("show", "harbor:mooringPost@1"))["footprint"]
    assert pole["size"] is None and pole["radius"] == 0.118 and pole["cylinderHeight"] == 0.82
    print("OK  商铺", key, len(expected["instances"]), "nodes,", edit["id"], "RGB only, standalone replay")


def collect(root):
    # A portable instrument panel shares a finish with another library.
    # Moving the panel must not carry over a one-off calibration or the bench.
    source = root / "bench.json"
    finish = root / "project/finish.json"
    write(finish, {"assets":[{"id":"face","source":"forge/block@1"}]})
    case = dict(id="case", ref="finish:face@1", params={"size":[1,1,1]})
    unit = dict(id="meter", size=[1,1,1], children=[dict(id="body", asset="case")])
    write(source, dict(format=1, seed=7, version="2", assets=[unit, case, dict(id="bench",source="forge/block@1")],
                       about={"meter":{"tags":["读数表"]},"bench":{"tags":["实验台"]}},
                       scene=[dict(id="trial", asset="meter", position=[12,0,0])],
                       edits=[dict(id="trial/body",asset="case",params={"color":[17,42,9]})]))
    original = source.read_bytes()
    run("collect", source, "kits", cwd=root, error="collect FILE")
    run("collect", source, "bad/name", "meter", cwd=root, error="invalid project name")
    run("collect", source, "kits", "trial/body", cwd=root, error="missing local asset")
    raw = run("collect", source, "kits", "case", "meter", cwd=root)
    assert raw == run("collect", source, "kits", "meter", cwd=root)
    data = json.loads(raw)
    assert data["assets"] == [unit, case] and data["about"] == {"meter":{"tags":["读数表"]}}
    assert not data["scene"] and "edits" not in data
    assert source.read_bytes() == original and not run("list", "kits:", cwd=root)
    library = root / "project/modules.json"
    write(library, data)
    run("collect", source, "kits", "meter", cwd=root, error="duplicate kits:")
    assert json.loads(run("list", "读数表", cwd=root))["id"] == "kits:meter@2"
    example = json.loads(run("show", "kits:meter@2", "--brief", cwd=root))["example"]
    write(root / "rack.json", example)
    live = build("rack.json", root / "live", cwd=root)
    child = json.loads(live[0])["instances"][1]
    assert child["id"] == "sample/body" and child["params"]["color"] != [17,42,9]
    frozen = root / "frozen.json"
    frozen.write_text(run("freeze", "rack.json", cwd=root))
    write(finish, {"assets":[{"id":"face","source":"forge/block@1","params":{"color":[17,42,9]}}]})
    assert build("rack.json", root / "updated", cwd=root)[1] != live[1]
    assert build(frozen, root / "replay", cwd=root) == live
    assert source.read_bytes() == original
    print("OK  collect, live nested ref, no scene edits, explicit registration and frozen replay")


def custom(root):
    index = root / "forge.index.json"
    source = "models/lab/plate.json"
    other = "zones/second.json"
    write(root / "project/base.json", {"assets": [{"id": "tile", "source": "forge/brick@1.0.0"}]})
    write(root / source, {"version": "7", "about": {"top": {"tags": ["实验台面"]}},
                          "assets": [{"id": "top", "ref": "base:tile@1", "params": {"width": 1.5}}]})
    # Adjacent files, world manifests and generated outputs must stay out of discovery.
    for name in ["models/lab/style.json", "worlds/broken.json", "out/layout.json"]:
        write(root / name, {})
    assert not run("list", "实验台面", cwd=root)
    assert json.loads(run("show", "base:tile@1", cwd=root))["version"] == "1"
    write(index, {"recipes": [source]})
    found = json.loads(run("list", "实验台面", cwd=root))
    assert found["id"] == "plate:top@7" and found["file"] == source
    spec = json.loads(run("show", found["id"], cwd=root))
    assert spec["tags"] == found["tags"] and spec["footprint"]["size"][0] == 1.5
    recipe = spec["example"]
    recipe["scene"][0]["position"] = [1, 0, 1]
    write(root / "zones/first.json", recipe)
    write(root / "world.json", dict(format=1, seed=8, zones=[
        dict(id="a", recipe="zones/first.json", width=2, depth=2),
        dict(id="b", recipe=other, position=[2, 0, 0], width=2, depth=2)]))
    write(index, {"recipes": [source, other]})
    run("list", cwd=root, error="missing recipe " + other)
    run("world-build", "world.json", "out", "a", cwd=root)
    run("world-build", "world.json", "out", "b", cwd=root, error=other)
    (root / source).unlink()
    msg = run("freeze", "zones/first.json", cwd=root, error="assets[0].ref")
    assert source in msg and found["id"] in msg
    print("OK  no index, nested library, versioned alias, skipped unselected zone and required dependency")


def failures(root):
    index = root / "forge.index.json"
    write(index, {"recipe": []})
    run("list", cwd=root, error="recipes array")
    for bad in ["", 1, "/tmp/bad.json", "z/../bad.json", "./bad.json", "a//b.json",
                "C:/bad.json", "a\\b.json", "bad.json\0.json", "index.txt", index.name]:
        write(index, {"recipes": [bad]})
        run("list", cwd=root, error="forge.index.json.recipes[0]")
    src = "extra/source.json"
    write(root / src, dict(namespace="base", assets=[dict(id="tile", source="forge/brick@1.0.0")]))
    (root / "link").symlink_to(root / "extra", target_is_directory=True)
    for files, error in [(["link/source.json"], "symlink"), (["project/base.json"], "duplicate recipe path"),
                         ([src], "duplicate base:tile@1")]:
        write(index, {"recipes": files})
        run("list", cwd=root, error=error)
    write(root / src, {"assets": []})
    write(index, {"recipes": [src, src]})
    run("list", cwd=root, error="duplicate recipe path")
    write(index, {"recipes": [src]})
    (root / src).write_text('{"assets":[],"assets":[]}')
    run("list", cwd=root, error=src)
    print("OK  malformed index, invalid paths, duplicate recipes, IDs and JSON keys")


if __name__ == "__main__":
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    with TemporaryDirectory() as temp:
        street(Path(temp))
        collect(Path(temp) / "isolated")
        custom(Path(temp))
        failures(Path(temp))
