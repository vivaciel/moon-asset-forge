"""Check both shipped scenes. With --three, also bundle offline comparison pages."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/native/debug/build/cmd/forge/forge.exe"
CAFE = "examples/cafe.json"
WORLD = "worlds/district/world.json"


def forge(*args):
    cmd = subprocess.run([CLI, *args], cwd=ROOT, text=True, capture_output=True, timeout=60)
    assert cmd.returncode == 0, (args, cmd.stdout, cmd.stderr)
    report = json.loads(cmd.stdout)
    assert not report.get("warnings"), (args, report["warnings"])
    return report


def read(path):
    return json.loads(path.read_bytes())


def nodes(folder):
    return {n["id"]: n for n in read(folder / "layout.json")["instances"]}


def compare(draft, final):
    def roots(rows):
        return {k: v for k, v in rows.items() if v["parent"] is None}
    first, last = roots(draft), roots(final)
    assert first.keys() == last.keys()
    changed = set()
    for key, new in last.items():
        old = first[key]
        if "draftAsset" in new:
            changed.add(key)
            assert new["draftAsset"] == old["asset"]
            for field in ("position", "rotation", "scale", "seed"):
                assert new[field] == old[field], (key, field)
    def unchanged(rows):
        ignored = changed.copy()
        keep = {}
        for key, row in rows.items():
            if row["parent"] in ignored:
                ignored.add(key)
            elif key not in ignored:
                keep[key] = row
        return keep
    assert unchanged(draft) == unchanged(final)
    return len(first)


def check(tmp):
    before, after = tmp / "plain", tmp / "finished"
    forge("build", CAFE, before, "--draft")
    forge("build", CAFE, after)
    base, room = nodes(before), nodes(after)
    placements = compare(base, room)
    assert (before / "scene.obj").read_bytes() != (after / "scene.obj").read_bytes()
    locked = tmp / "locked.json"
    locked.write_text(json.dumps(forge("freeze", CAFE)), encoding="utf-8")
    forge("build", locked, tmp / "replay")
    for name in ("layout.json", "scene.obj"):
        assert (after / name).read_bytes() == (tmp / "replay" / name).read_bytes()
    tables = [n for n in room.values() if n.get("draftAsset") == "plot"]
    assert sorted(n["asset"] for n in tables) == ["table"] * 3 + ["window"]
    seat = forge("find", CAFE, "--id", "tables/r1c0/left/seat")
    assert seat["params"] == room[seat["id"]]["params"]
    assert seat["edit"]["params"] == {"color": [254, 177, 49]}
    # The two columns leave at least 1.2 m between the reserved table footprints.
    for n in tables:
        proxy = base[n["id"]]
        assert abs(proxy["position"][0]) - proxy["size"][0] / 2 >= .6 - 1e-8
    print("OK  cafe", placements, "placements,", len(base), "->", len(room), "nodes")

    overview = forge("overview", WORLD)
    assert overview["zones"] == 24 and overview["overrideZones"] == ["east0", "west0"]
    draft, final = tmp / "map-base", tmp / "map-final"
    a = forge("world", WORLD, draft, "--draft")
    b = forge("world", WORLD, final)
    total = 0
    for zone in read(final / "index.json")["zones"]:
        key = zone["id"]
        assert not zone["warnings"], zone
        total += compare(nodes(draft / key), nodes(final / key))
        if key not in overview["overrideZones"]:
            assert (draft / key / "layout.json").read_bytes() == (final / key / "layout.json").read_bytes()
    east = nodes(final / "east0")
    sign = forge("world-find", WORLD, "east0", "--id", "shops/r0c1/front/shopSign")["instance"]
    assert sign["params"] == east[sign["id"]]["params"]
    assert sign["edit"]["params"] == {"color": [31, 88, 80]}
    assert east["tables/r0c1/left/seat"]["asset"] == room["tables/r0c0/left/seat"]["asset"]
    forge("world-build", WORLD, tmp / "one", "east0")
    assert nodes(tmp / "one/east0") == east
    assert (tmp / "one/east0/scene.obj").stat().st_size > 0
    print("OK  district", total, "placements,", a["instances"], "->", b["instances"], "nodes")


def preview(tmp, archive):
    # Only four zones enter the viewer. Keep the local HTML self-contained.
    for title in ("cafe", "district"):
        config = ROOT / "worlds" / title
        style = config / "style.json"
        for suffix, flags in [("-draft", ["--draft"]), ("", [])]:
            out = tmp / (title + suffix)
            if title == "cafe":
                packs = [forge("pack", CAFE, out, style, *flags)["pack"]]
            else:
                packs = [forge("world-pack", WORLD, out, key, style, *flags)["pack"]
                         for key in ("east0", "west0", "east1", "west1")]
            page = ROOT / "out/scenes" / (title + suffix + ".html")
            subprocess.run([sys.executable, ROOT / "scripts/inspector/preview_pack.py",
                            "--three", archive, "--views", config / "views.json",
                            "-o", page, *packs], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--three", type=Path, help="local three-0.174.0.tgz for optional inspection")
    args = parser.parse_args()
    subprocess.run(["moon", "build", "--target", "native", "--debug"], cwd=ROOT, check=True)
    with TemporaryDirectory() as folder:
        check(Path(folder))
        if args.three:
            preview(Path(folder), args.three)
