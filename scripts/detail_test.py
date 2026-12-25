"""Verify a detail policy against real SDK output, including repeated prototypes."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
from statistics import median
import subprocess
from tempfile import TemporaryDirectory
from time import perf_counter_ns

from acceptance import EXE, ROOT, transform


SOURCE = ROOT / "examples/luggage.json"
STYLE = ROOT / "worlds/lacquer.json"
BOSS = "pair/r0c1/boss"


def read(file):
    return json.loads(file.read_bytes())


def save(file, data):
    file.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return file


def run(*args, cwd=ROOT, error=None):
    result = subprocess.run([EXE, *args], cwd=cwd, capture_output=True, text=True, timeout=90)
    if error:
        assert result.returncode == 1 and error in result.stdout, (error, result)
        return result.stdout.strip()
    assert result.returncode == 0, result
    return json.loads(result.stdout)


def files(directory):
    paths = [directory / "pack.json", *(directory / "meshes").glob("*.json")]
    return {p.relative_to(directory): p.read_bytes() for p in paths}


def measure(directory, result):
    """Recompute size and face counts from every emitted mesh and manifest reference."""
    doc = read(directory / "pack.json")
    report = read(directory / "report.json")
    meshes = {k: read(directory / rel) for k, rel in doc["meshes"].items()}
    refs = Counter(node["mesh"] for node in doc["instances"] if "mesh" in node)
    assert refs.keys() == meshes.keys()
    assert all(len(m["indices"]) % 3 == 0 and min(m["indices"]) >= 0
               and max(m["indices"]) < len(m["positions"]) // 3 for m in meshes.values())
    assert all(report["cost"][key] == result[key] for key in report["cost"])
    assert result["triangles"] == sum(n * (len(meshes[k]["indices"]) // 3) for k, n in refs.items())
    assert result["bytes"] == sum(map(len, files(directory).values()))
    assert result["prototypes"] == len(meshes)
    assert result["encoded"] + result["reused"] == sum(refs.values())
    assert result["instances"] == len(doc["instances"])
    assert result["hidden"] == len(report["hidden"])
    return {**report["cost"], "hidden": result["hidden"], "draws": sum(refs.values()),
            "maxShared": max(refs.values(), default=0)}


def rows(directory):
    return {row["id"]: row for row in read(directory / "pack.json")["instances"]}


def extent(directory):
    doc = read(directory / "pack.json")
    points = {k: read(directory / v)["positions"] for k, v in doc["meshes"].items()}
    instances = rows(directory)
    lo, hi = [math.inf] * 3, [-math.inf] * 3
    for row in instances.values():
        if "mesh" not in row:
            continue
        coords = points[row["mesh"]]
        for i in range(0, len(coords), 3):
            p = coords[i:i+3]
            current = row
            while current:
                p = transform(current, p)
                current = instances.get(current["parent"])
            for j in range(3):
                lo[j] = min(lo[j], p[j])
                hi[j] = max(hi[j], p[j])
    return [lo, hi]


def stable(before, after, cases):
    a, b = rows(before), rows(after)
    assert list(a) == list(b) and len(b) == cases * 33
    assert read(before / "pack.json")["materials"] == read(after / "pack.json")["materials"]
    hidden = set(read(after / "report.json")["hidden"])
    assert hidden == {key for key in b if key.endswith("Stud")}
    assert b[BOSS] == a[BOSS] and b[BOSS]["material"] == "jade"
    assert b[BOSS]["params"]["color"] == [65, 224, 198]
    assert b["pair/r0c1/body"]["params"]["color"] == [171, 57, 40]
    for key, old in a.items():
        expected = old.copy()
        if key in hidden:
            del expected["mesh"]
        elif old["asset"] == "forge/rounded-box@1":
            assert old["mesh"] != b[key]["mesh"]
            expected.update(params={**old["params"], "segments": 1}, mesh=b[key]["mesh"])
        assert expected == b[key], key
    # All instances of one unchanged shape still hit one actual prototype.
    assert len({b[key]["mesh"] for key in b if key.endswith("/grip")}) == 1


def batch(root, cases, repeat, observe):
    directory = root / str(cases)
    directory.mkdir()
    data = read(SOURCE)
    definition = run("detail", "--example")
    if cases > 2:
        # Repeat the existing part with the existing spacing. No new assets or scene design.
        row = data["scene"][0]
        w = run("show", data["assets"][0]["ref"], "--brief")["footprint"]["size"][0]
        row["width"] = w * cases + row["params"]["gap"] * (cases - 1) + .000001
        definition["paths"] = {f"pair/r0c{i}/boss": {"keep": True} for i in range(cases)}
        definition["budget"]["triangles"] *= cases // 2
        definition["budget"]["bytes"] *= cases // 2
    source = save(directory / "input.json", data)
    policy = save(directory / "policy.json", definition)
    original = source.read_bytes(), policy.read_bytes(), STYLE.read_bytes()
    normal = directory / "ordinary"
    run("pack", source, normal, STYLE)
    reference = files(normal)
    stats, times = {}, {"near": [], "far": []}

    def build(level, out):
        return run("detail", source, out, "--level", level, "--policy", "@" + str(policy),
                   "--style", STYLE)

    for level in times:
        target = directory / level
        summary = build(level, target)
        stats[level] = measure(target, summary)
    assert files(directory / "near") == reference
    far = files(directory / "far")
    assert stats["near"]["reused"] > 0 and stats["far"]["reused"] > 0
    assert all(stats["near"][k] > stats["far"][k] for k in ("triangles", "bytes", "prototypes"))
    stable(directory / "near", directory / "far", cases)
    restored = directory / "restored"
    build("near", restored)
    assert files(restored) == reference
    assert original == (source.read_bytes(), policy.read_bytes(), STYLE.read_bytes())
    for i in range(repeat):
        for level in (("near", "far") if i % 2 == 0 else ("far", "near")):
            with TemporaryDirectory(dir=directory) as temp:
                target = Path(temp) / "fresh"
                start = perf_counter_ns()
                build(level, target)
                times[level].append((perf_counter_ns() - start) / 1e6)
                assert files(target) == (reference if level == "near" else far)
    for level, values in times.items():
        stats[level].update(ms=[round(t, 3) for t in values], medianMs=round(median(values), 3))
    if cases == 2:
        built = directory / "obj"
        raw = run("build", source, built)
        faces = sum(line.startswith("f ") for line in (built / "scene.obj").read_text().splitlines())
        assert raw["triangles"] == faces == stats["near"]["triangles"]
        for level in ("near", "far"):
            actual = extent(directory / level)
            assert all(math.isclose(x, y, abs_tol=1e-9)
                       for a, b in zip(raw["bounds"], actual) for x, y in zip(a, b))
        stats["bounds"] = raw["bounds"]
    if observe:
        from inspect_detail import inspect_detail
        sample = inspect_detail([directory / "near/pack.json"], [directory / "far/pack.json"],
                                BOSS, directory / "views", distance=4, image=False)
        assert sample["complete"]
        assert all(a == b and a > 0 for a, b in (view["visible"] for view in sample["views"]))
        assert sample["materialChanges"] == stats["far"]["hidden"]
        stats["cameras"] = sample["views"]
    return stats


def budgets(root, stats):
    size = stats["far"]["bytes"]
    p = run("detail", "--example")
    p["budget"] = {k: stats["far"][k] for k in ("triangles", "vertices", "prototypes", "bytes")}
    target = root / "retry"
    args = ["detail", SOURCE, target, "--style", STYLE, "--policy"]
    message = run(*args, json.dumps(p), error="near budget exceeded")
    assert all(k in message for k in p["budget"]) and not target.exists()
    p["onExceed"] = "far"
    p["budget"]["bytes"] = size - 1
    run(*args, json.dumps(p), error=f"far budget exceeded: bytes {size} > {size - 1}")
    assert not target.exists()
    p["budget"]["bytes"] = size
    result = run(*args, json.dumps(p))
    assert result["requested"] == "near" and result["level"] == "far"
    assert result["downgraded"] and "triangles 14184 > 4680" in result["reason"]
    expected = files(root / "2/far")
    assert files(target) == expected
    run(*args, json.dumps(p), error="already exists")
    assert files(target) == expected

    # A kept SDK child must retain its own segments even when the coarse
    # value reaches it indirectly through a parent argument.
    held = root / "held"
    body = "pair/r0c1/body"
    policy = dict(id="held@1", assets=dict(box=dict(params=dict(segments=1))),
                  paths={body: dict(keep=True)})
    run("detail", SOURCE, held, "--level", "far", "--policy", json.dumps(policy), "--style", STYLE)
    assert rows(held)[body] == rows(root / "2/near")[body]
    assert rows(held)["pair/r0c0/body"] == rows(root / "2/far")["pair/r0c0/body"]


def handoff(root):
    recipient = root / "recipient"
    policies = recipient / "policies"
    recipient.mkdir()
    policies.write_text("project file")
    assert run("detail", "--help", cwd=recipient)["installed"] == []
    policies.unlink()
    policies.mkdir()
    save(policies / "settings.json", {"unrelated": True})
    p = run("detail", "--example")
    save(policies / "luggage@1.json", p)
    save(policies / "wrong@1.json", p)
    info = run("detail", "luggage@1", cwd=recipient)
    assert info["kind"] == "detail" and info["missingCode"] == [] and info["policy"] == p
    card = run("detail", "--help", cwd=recipient)
    assert card["installed"] == ["luggage@1"] and card["invalidPolicies"] == ["policies/wrong@1.json"]
    run("detail", "luggage@2", cwd=recipient, error="copy the exact version")
    run("detail", "wrong@1", cwd=recipient, error="must match")
    frozen = save(recipient / "input.json", run("freeze", SOURCE))
    run("detail", frozen, "far", "--level", "far", "--policy", "luggage@1", "--style", STYLE,
        cwd=recipient)
    assert files(recipient / "far") == files(root / "2/far")


def fluted_parts(root):
    # Flutes need at least two samples per rib. Keep validating the real
    # generator even if the reduced field has a valid scalar range.
    lathe = "forge/lathe@1.0.0"
    policy32 = dict(id="spun@1", sources={lathe: dict(params=dict(sides=32)),
                                        "forge/rounded-box@1": dict(params=dict(segments=1))})
    for name in ("orrery-edited", "cafe"):
        source = ROOT / "examples" / (name + ".json")
        near = run("detail", source, root / (name + "-near"))
        far = run("detail", source, root / (name + "-far"), "--level", "far",
                  "--policy", json.dumps(policy32))
        assert near["instances"] == far["instances"] and near["triangles"] > far["triangles"]
    dense = save(root / "column.json", dict(
        format=1, seed=1, scene=[dict(id="post", asset="column")],
        assets=[dict(id="column", source=lathe, params=dict(sides=64, ribs=24, cut=.15))]))
    run("detail", dense, root / "dense", "--level", "far")
    assert rows(root / "dense")["post"]["params"]["sides"] == 64
    run("detail", dense, root / "invalid", "--level", "far",
        "--policy", json.dumps(policy32), error="ribs")
    lamp = ROOT / "examples/lamp-row.json"
    policy = dict(id="flutes@1", sources={"forge/lathe@1.0.0": dict(params=dict(sides=12))})
    out = root / "lamps"
    run("detail", lamp, out, "--level", "far", "--policy", json.dumps(policy), error="ribs")
    assert not out.exists()
    policy["sources"]["forge/lathe@1.0.0"]["params"]["sides"] = 16
    result = run("detail", lamp, out, "--level", "far", "--policy", json.dumps(policy))
    assert result["triangles"] == 1920
    near = run("detail", lamp, root / "lamps-near")
    assert near["triangles"] == 3840


def edits_and_failures(root):
    folder = root / "style"
    folder.mkdir()
    data = dict(format=1, seed=8,
                assets=[dict(id="proxy", source="forge/block@1", params=dict(size=[2, 2, 2])),
                        dict(id="skin", source="forge/rounded-box@1", params=dict(segments=4))],
                scene=[dict(id="roof", asset="proxy"), dict(id="屋📦", asset="skin", position=[3, 0, 0])],
                refine=[dict(id="roof", asset="proxy", use="skin")],
                edits=[dict(id="roof", asset="skin", params=dict(color=[1, 2, 3]))])
    source = save(folder / "result.json", data)
    style = save(folder / "style.json", dict(materials=dict(paint=dict(roughness=.3)),
                                            paths=dict(roof=dict(material="paint"))))
    inputs = source.read_bytes(), style.read_bytes()
    args = ["--level", "far", "--style", style]
    normal = folder / "pack"
    run("pack", source, normal, style)
    run("pack", source, folder / "draft", style, "--draft")
    assert rows(folder / "draft")["roof"]["asset"] == "proxy"
    default = folder / "default"
    summary = run("detail", source, default, *args)
    measure(default, summary)
    roof = rows(default)["roof"]
    assert roof["asset"] == "skin" and roof["draftAsset"] == "proxy" and roof["material"] == "paint"
    assert roof["params"]["color"] == [1, 2, 3] and roof["params"]["segments"] == 1
    policy = dict(id="custom@1", assets=dict(skin=dict(hide=True)))
    guarded = folder / "guarded"
    result = run("detail", source, guarded, *args, "--policy", json.dumps(policy))
    assert result["protected"] == 1 and result["hidden"] == 1
    assert rows(guarded)["roof"] == rows(normal)["roof"]
    policy["paths"] = dict(roof=dict(hide=True))
    explicit = folder / "explicit"
    report = run("detail", source, explicit, *args, "--policy", json.dumps(policy))
    assert report["hiddenEdits"] == 1 and read(explicit / "report.json")["hiddenEdits"] == ["roof"]
    assert "mesh" not in rows(explicit)["roof"] and rows(explicit)["roof"]["material"] == "paint"
    assert rows(explicit)["roof"]["params"] == rows(normal)["roof"]["params"]
    run("detail", source, folder / "restored", "--style", style)
    assert files(normal) == files(folder / "restored")
    failed = folder / "failed"
    for patch, message in [
        (dict(id="a"), "policy.id"),
        (dict(format="forge-detail@2"), "policy.format"),
        (dict(tags=[1]), "policy.tags"),
        (dict(purpose=False), "policy.purpose"),
        (dict(budget=dict(triangle=1)), "unknown budget"),
        (dict(budget=dict(bytes=1.5)), "integer"),
        (dict(onExceed="skip"), "onExceed"),
        (dict(sources={"custom/missing@3": dict(hide=True)}), "register the exact version"),
        (dict(assets=dict(missing=dict(hide=True))), "no matching instance"),
        (dict(paths=dict(missing=dict(keep=True))), "stale target"),
        (dict(paths=dict(roof=dict(hide=1))), "expected boolean"),
        (dict(assets=dict(skin=dict(params=dict(width=1)))), "registered Count"),
        (dict(assets=dict(skin=dict(params=dict(segments=100)))), "segments"),
    ]:
        run("detail", source, failed, *args, "--policy", json.dumps({"id": "checked@1", **patch}),
            error=message)
        assert not failed.exists()
    assert inputs == (source.read_bytes(), style.read_bytes())


def main(directory, repeat, observe):
    directory.mkdir()
    assert run("detail", "--help")["defaultLevel"] == "near"
    source_bytes = SOURCE.read_bytes()
    stats = {str(n): batch(directory, n, repeat, observe) for n in (2, 64)}
    budgets(directory, stats["2"])
    handoff(directory)
    fluted_parts(directory)
    edits_and_failures(directory)
    assert source_bytes == SOURCE.read_bytes()
    save(directory / "cost.json", stats)
    print(json.dumps(stats, ensure_ascii=False))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--keep", type=Path)
    parser.add_argument("--observe", action="store_true")
    parser.add_argument("--repeat", type=int, default=2)
    args = parser.parse_args()
    if args.repeat < 1:
        parser.error("--repeat must be positive")
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    if args.keep is not None:
        main(args.keep.resolve(), args.repeat, args.observe)
    else:
        with TemporaryDirectory() as temp:
            main(Path(temp) / "cost", args.repeat, args.observe)
