"""Time the real CLI and count every saved file. See docs/sets.md for the optional 41a1175 binary."""
import argparse
import json
from pathlib import Path
from shutil import copyfile, copytree
from statistics import median
import subprocess
from tempfile import TemporaryDirectory
from time import perf_counter

from focus import CLI, ROOT, read, run, save


def timed(binary, *args, cwd=ROOT):
    start = perf_counter()
    text = subprocess.check_output([binary, *args], cwd=cwd, timeout=60)
    return (perf_counter() - start) * 1000, json.loads(text)


def exercise(folder, old):
    # Work in disposable project roots; never alter the user's catalog.
    d = folder / "original"
    (d / "project").mkdir(parents=True)
    for src, dst in [("examples/cafe.json", "tables.json"), ("project/cafe.json", "project/cafe.json"),
                     ("forge.labels.json", "forge.labels.json")]:
        copyfile(ROOT / src, d / dst)
    save(d / "story.json", {"labels": {"tables/r1c1/right/seat": "末座"}})
    query = ["locate", "tables.json", "坐垫", "--limit", "1", "--labels", "story.json", "--save-set"]
    check = ["locate", "tables.json", "--check-set"]
    sets = ["v2.json"]
    run(*query, "v2.json", cwd=d)
    current = read(d / "v2.json")
    assert len(current["ids"]) == 8 and current["format"] == 2
    if old:
        timed(old, *query, "v1.json", cwd=d)
        sets.append("v1.json")
        assert read(d / "v1.json")["ids"] == current["ids"]
    copy = copytree(d, folder / "moved")
    # A relative project move and nested object reordering are harmless.
    for path in ("tables.json", "forge.labels.json", "story.json", "project/cafe.json"):
        p = copy / path
        p.write_text(json.dumps(read(p), sort_keys=True), encoding="utf-8")
    run(*query, "again.json", cwd=copy)
    assert read(copy / "again.json") == current
    run("locate", "tables.json", "--id", "tables/r1c0/left/seat", "--save", "seat.json", cwd=copy)
    run("take", "seat.json", "paint.json", cwd=copy)
    for name in sets:
        report = json.loads(run(*check, name, cwd=copy))
        assert report == {"checked": name, "total": 8, "geometry": False}
        applied = json.loads(run("reuse", "paint.json", name[:2], "--set", name, cwd=copy))
        assert applied["sourceSkipped"] and applied["applied"] == 7
    if old:
        broken = read(copy / "v1.json")
        broken["layout"]["instances"][-1]["seed"] += 1
        save(copy / "bad.json", broken)
        run(*check, "bad.json", cwd=copy, error="stale")
        run("reuse", "paint.json", "blocked", "--set", "bad.json", cwd=copy, error="stale")
        assert not (copy / "blocked").exists()
        for file in ("result.json", "pack.json"):
            assert (copy / "v1" / file).read_bytes() == (copy / "v2" / file).read_bytes()
    run(*check, "v2.json", "--limit", "1", cwd=copy, error="error:")
    for change in [dict(ids=current["ids"][:-1]), dict(sha256="0" * 64), dict(format=1),
                   dict(query=dict(current["query"], limit=2)), dict(extra=True)]:
        save(copy / "bad.json", dict(current, **change))
        run(*check, "bad.json", cwd=copy, error="stale")
        run("reuse", "paint.json", "blocked", "--set", "bad.json", cwd=copy, error="stale")
        assert not (copy / "blocked").exists()
    # Preserve the set of IDs, counts and first-page positions in each mutation.
    for path in ("tables.json", "project/cafe.json", "story.json", "forge.labels.json"):
        p = copy / path
        saved = p.read_bytes()
        doc = read(p)
        if path == "tables.json":
            doc["edits"].append({"id": current["ids"][-1], "asset": "cafe:cushion@1",
                                 "params": {"color": [123, 45, 67]}})
        elif path == "project/cafe.json":
            next(a for a in doc["assets"] if a["id"] == "pad")["params"]["color"][0] += 1
        elif path == "story.json":
            doc["labels"][current["ids"][-1]] = "末位"
        else:
            doc["roles"]["cafe:table@1"]["right"] = "右侧"
        save(p, doc)
        for name in sets:
            run(*check, name, cwd=copy, error="stale")
            run("reuse", "paint.json", "blocked", "--set", name, cwd=copy, error="stale")
        assert not (copy / "blocked").exists()
        p.write_bytes(saved)
    print("OK  project move, key ordering, hidden member, dependency, labels, roles and invalid sets", sets)


def measure(binary, version, dest, source, selectors, total, repeat):
    dest.mkdir()
    paths = []
    saves, checks, reads = [], [], []
    for i in range(repeat):
        path = dest / f"set-{i}.json"
        elapsed, report = timed(binary, "locate", source, *selectors, "--limit", "1", "--save-set", path)
        saves.append(elapsed)
        assert report["total"] == total and len(report["hits"]) == 1
        paths.append(path)
    assert sorted(dest.rglob("*")) == sorted(paths)
    first = paths[0].read_bytes()
    for path in paths:
        start = perf_counter()
        content = path.read_bytes()
        reads.append((perf_counter() - start) * 1000)
        assert content == first
        before = path.stat().st_mtime_ns
        elapsed, report = timed(CLI, "locate", source, "--check-set", path)
        assert report["total"] == total and path.stat().st_mtime_ns == before
        checks.append(elapsed)
    record = json.loads(first)
    assert record["format"] == version and len(record["ids"]) == total
    metrics = dict(singleBytes=len(first), allBytes=sum(p.stat().st_size for p in paths),
                   saveMs=round(median(saves), 3), readMs=round(median(reads), 3),
                   checkMs=round(median(checks), 3))
    if hasattr(paths[0].stat(), "st_blocks"):
        metrics["allAllocatedBytes"] = sum(p.stat().st_blocks * 512 for p in paths)
    return record["ids"], metrics


def verify(folder, old, repeat):
    exercise(folder, old)
    # Scale the existing scatter input, without introducing new assets or rules.
    big = read(ROOT / "examples/vegetation.json")
    big["scene"][1].update(width=18, depth=18, params={"count": 1000})
    save(folder / "large.json", big)
    result = {"repeat": repeat}
    for source, selectors, total in [
        ("out/tide/s4/recipe.json", ["坐垫", "--labels", "out/tide/story.json"], 4),
        ("examples/vegetation.json", ["草"], 155),
        (folder / "large.json", ["草"], 1000),
    ]:
        data = {}
        if old:
            ids, data["v1"] = measure(old, 1, folder / f"{total}-old", source, selectors, total, repeat)
        fresh, data["v2"] = measure(CLI, 2, folder / f"{total}-new", source, selectors, total, repeat)
        if old:
            assert fresh == ids and data["v2"]["allBytes"] < data["v1"]["allBytes"] // 10
        result[str(total)] = data
        print("OK ", total, data)
    save(folder / "scores.json", result)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--old", type=Path, help="native forge from 41a1175, for real v1 comparison")
    parser.add_argument("--keep", type=Path, help="new directory for evidence")
    parser.add_argument("--repeat", type=int, default=5)
    args = parser.parse_args()
    if args.repeat < 1:
        parser.error("expected a positive --repeat")
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    old = args.old.resolve() if args.old else None
    if args.keep:
        args.keep.mkdir()
        verify(args.keep, old, args.repeat)
    else:
        with TemporaryDirectory() as tmp:
            verify(Path(tmp), old, args.repeat)
