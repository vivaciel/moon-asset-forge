"""Replay the table edit after studies/tide/make.py. Requires jq 1.6+ and a fresh output path.
Run from project root. The two old traces replay the recorded choice *after* listing the table.
The literal target path below only checks the result. This is a scripted comparison, not a timed user test.
Turn 0 records a short, separate cold-start guide. Old fluent route assumes familiar commands.
rawBytes measures stdout before shell filters and redirects. returnedBytes counts what is shown.
"""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from focus import CLI, ROOT, obj, read, rows

SOURCE = Path("out/tide/s4")
STORY = SOURCE.parent / "story.json"
RECIPE, PACK, STYLE = (SOURCE / name for name in ("recipe.json", "pack.json", "style.json"))
BLUE = [24, 105, 166]
RED = [223, 74, 48]
COMPARE = ('[.[].instances|INDEX(.id)]|.[0] as $a|.[1] as $b|'
           '{n:($b|length),sameIds:(($a|keys)==($b|keys)),'
           'changed:[$b[]|select(.!=$a[.id])|{id,color:.params.color}]}')


def verify(directory):
    """Independent oracle, outside the operator's command sequence."""
    target = "cafe/seaTable/left/seat"
    recipe = read(RECIPE)
    recipe["edits"].append(dict(id=target, asset="cafe:cushion@1", params=dict(color=BLUE)))
    assert recipe == read(directory / "work/result.json")
    folder = directory / "work/verified"
    before, after = read(PACK), read(folder / "pack.json")
    a, b = rows(before), rows(after)
    assert len(a) == 3533 and a.keys() == b.keys()
    assert [k for k in a if a[k] != b[k]] == [target]
    old, new = a[target], b[target]
    assert old["params"]["color"] == RED and new["params"]["color"] == BLUE
    assert old["mesh"] != new["mesh"]
    assert dict(old, mesh=new["mesh"], params=dict(old["params"], color=BLUE)) == new
    assert dict(before, meshes=after["meshes"], instances=after["instances"]) == after
    assert set(after["meshes"]) == set(before["meshes"]) | {new["mesh"]}
    for path in before["meshes"].values():
        assert (SOURCE / path).read_bytes() == (folder / path).read_bytes()
    mesh = read(folder / after["meshes"][new["mesh"]])
    initial = read(SOURCE / before["meshes"][old["mesh"]])
    assert dict(initial, colors=mesh["colors"]) == mesh
    assert [round(x * 255) for x in mesh["colors"]] == BLUE * (len(mesh["positions"]) // 3)
    for step, color in (("base", RED), ("preview", BLUE)):
        local = directory / "work" / step
        assert list(rows(read(local / "pack.json"))) == [target]
        vertices, faces = obj(local)
        assert vertices and faces and all([round(c * 255) for c in v[3:]] == color for v in vertices)
    return [directory / "work/result.json", folder / "pack.json",
            *(folder / p for p in sorted(after["meshes"].values()))]


def trace(directory, binary, route):
    directory.mkdir()
    steps = []
    work = directory / "work"
    dest = work / "verified"
    pick = directory / "pick.json"

    def call(turn, *args, select=None, write=None):
        cmd = list(map(str, args))
        pretty = shlex.join(cmd)
        if cmd[0] == "forge":
            cmd[0] = str(binary)
        raw = subprocess.check_output(cmd)
        out = raw
        if select:
            pretty += " | " + shlex.join(["jq", "-c", select])
            out = subprocess.check_output(["jq", "-c", select], input=raw)
        if write:
            pretty += " > " + str(write)
            write.write_bytes(out)
            out = b""
        steps.append(dict(turn=turn, command=pretty, rawBytes=len(raw), returnedBytes=len(out),
                          text=out.decode()))
        return out

    if route == "wide":
        call(0, "sed", "-n", r"/^## 单件精修/,/^## 写回前看整场/p;/ pack examples\/luggage.json /p", "docs/agent-reference.md")
    if route == "new":
        call(0, "forge", "help")
        selection = json.loads(call(1, "forge", "locate", RECIPE, "坐垫", "--labels", STORY,
                                 "--in", "看海的双人桌", "--in", "左椅", "--save", pick))
        assert selection["status"] == "unique" and selection["total"] == 1 and not selection["geometry"]
        hit, = selection["hits"]
        assert hit["params"]["color"] == RED and hit["edit"] == {} and pick.is_file()
        trial = json.loads(call(2, "forge", "try-edit", pick, '{"color":[24,105,166]}', work))
        assert trial["complete"] and trial["geometry"] and trial["status"] == "keep"
        assert trial["changed"] == 1 and trial["omitted"] == 0 and trial["target"] == hit["id"]
        assert not (work / "result.json").exists()
        call(3, "forge", "focus-apply", work)
        report = json.loads(call(4, "forge", "check-edit", work, PACK, STYLE))
        change, = report["changes"]
        assert report["unchanged"] == 3532 and report["omitted"] == 0 and report["changed"] == 1
        assert change["id"] == hit["id"] and change["params"] == {"color": [RED, BLUE]}
    else:
        short = route == "short"
        label = '.labels|to_entries[]|select(.value=="看海的双人桌")|.key'
        table, = call(1, "jq", "-r", label, STORY).decode().splitlines()
        trim = f'.id|select(startswith("{table}/"))|ltrimstr("{table}/")'
        listing = call(2, "forge", "find", RECIPE, table, select=trim if short else None)
        found = [json.loads(line) for line in listing.splitlines()]
        options = [table + "/" + item if short else item["id"] for item in found]
        # Recorded decision from the returned list, which also contains left/pad and right/seat.
        seat, = [i for i in options if i == table + "/left/seat"]
        assert table + "/left/pad" in options and table + "/right/seat" in options
        hit = json.loads(call(3, "forge", "find", RECIPE, "--id", seat,
                              select="{id,asset,params,edit}" if short else None))
        assert hit["params"]["color"] == RED and hit["edit"]["params"] == {}
        call(4, "forge", "focus", RECIPE, seat, work)
        call(4, "printf", "%s\\n", '{".":{"color":[24,105,166]}}', write=work / "edit.json")
        scope = json.loads(call(4, "forge", "focus-scope", work))
        assert scope["complete"] and scope["status"] == "keep" and scope["changed"] == 1
        call(4, "forge", "focus-preview", work, ".",
             select="{pack,obj,warnings,color:.instance.params.color}" if short else None)
        call(5, "forge", "focus-apply", work)
        call(6, "forge", "pack", work / "result.json", dest, STYLE)
        checked = json.loads(call(6, "jq", "-sc", COMPARE, PACK, dest / "pack.json"))
        assert checked == dict(n=3533, sameIds=True, changed=[dict(id=seat, color=BLUE)])
    generated = [p for p in directory.rglob("*") if p.is_file()]
    (directory / "steps.json").write_text(json.dumps(steps, ensure_ascii=False, indent=2), encoding="utf-8")
    guide = sum(s["returnedBytes"] for s in steps if s["turn"] == 0)
    steps = [s for s in steps if s["turn"]]
    return dict(route=route, binary=str(binary), commands=len(steps), turns=steps[-1]["turn"],
                guideBytes=guide, filters=sum(" | jq " in s["command"] for s in steps),
                retries=0, rawBytes=sum(s["rawBytes"] for s in steps),
                returnedBytes=sum(s["returnedBytes"] for s in steps),
                commandBytes=sum(len(s["command"].encode()) for s in steps),
                files=len(generated), writtenBytes=sum(p.stat().st_size for p in generated),
                packs=[str(p.relative_to(directory)) for p in sorted(directory.rglob("pack.json"))],
                obj=[str(p.relative_to(directory)) for p in sorted(directory.rglob("*.obj"))])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--old", type=Path, default=CLI)
    parser.add_argument("--baseline-only", action="store_true")
    args = parser.parse_args()
    assert ROOT == Path.cwd() and not args.out.exists()
    inputs = [STORY, RECIPE, STYLE, PACK, *(SOURCE / "meshes").glob("*.json")]
    originals = {p: p.read_bytes() for p in inputs}
    args.out.mkdir()
    baseline, scores = None, []
    for route in (["wide", "short"] if args.baseline_only else ["wide", "short", "new"]):
        directory = args.out / route
        score = trace(directory, CLI if route == "new" else args.old, route)
        files = verify(directory)
        if baseline is None:
            baseline = files
        assert len(files) == len(baseline) == 345
        assert len(score["packs"]) == 3 and len(score["obj"]) == 2
        assert all(a.read_bytes() == b.read_bytes() for a, b in zip(files, baseline))
        assert all(p.read_bytes() == b for p, b in originals.items())
        score.update(unchanged=3532, identicalFiles=len(files))
        scores.append(score)
        print(json.dumps(score))
    (args.out / "scores.json").write_text(json.dumps(scores, indent=2), encoding="utf-8")
