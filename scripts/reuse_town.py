"""Replay the labelled fourth draft, log CLI bytes and independently check the styled copies."""
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

from focus import read, rows, run, save, unchanged
from scope_test import snapshot


def verify(d):
    d.mkdir()
    source, story = Path("out/tide/s4"), Path("out/tide/story.json")
    style = source / "style.json"
    original = snapshot(source)
    steps = []

    def call(*args):
        raw = run(*args)
        steps.append(dict(argv=list(map(str, args)), bytes=len(raw.encode()), result=json.loads(raw)))
        return steps[-1]["result"]

    work, seat = d / "work", d / "seat.json"
    blue = [24, 105, 166]
    call("locate", source / "recipe.json", "坐垫", "--labels", story, "--in", "看海的双人桌",
         "--in", "左椅", "--save", seat)
    call("try-edit", seat, json.dumps({"color": blue}), work)
    call("focus-apply", work)
    assert call("check-edit", work, source / "pack.json", style)["changed"] == 1
    pristine = snapshot(work)
    before = rows(read(work / "verified/pack.json"))
    picks = [d / "sea.json", d / "sun.json"]
    roots = []
    for label, pick in zip(["看海的双人桌", "向阳的双人桌"], picks):
        hit = call("locate", work / "result.json", "左椅", "--in", label,
                   "--labels", story, "--save", pick)
        assert not hit["hits"][0]["edited"] and hit["descendantEdits"] == int(not roots)
        roots.append(hit["hits"][0]["id"])
    assert before[roots[0]]["asset"] != before[roots[1]]["asset"]

    def check(name, options, fields):
        intent, output = d / (name + ".json"), d / name
        call("take", picks[0], intent, *options)
        result = call("reuse", intent, output, "--style", style, "--to", picks[1])
        assert result["applied"] == 1 and not result["conflicts"]
        if name == "both":
            target = result["targets"][0]
            assert target["exact"] and target["before"]["seed"] == 12 and "style" not in result
        manifest = read(output / "pack.json")
        after = rows(manifest)
        changed = {roots[1] + "/" + key for key in fields}
        assert len(after) == 3533 and result["impact"]["unchanged"] == 3533 - len(changed)
        unchanged(before, after, changed)
        for key in fields:
            dest = roots[1] + "/" + key
            src = roots[0] + "/" + key
            assert after[dest]["params"]["color"] == before[src]["params"]["color"]
            assert after[dest] == {**before[dest], "params": before[src]["params"], "mesh": before[src]["mesh"]}
        assert after[roots[1] + "/seat"]["params"]["color"] == blue
        # This extra pack is independent test work, outside the measured CLI steps.
        rebuilt = d / (name + "-rebuilt")
        run("pack", output / "result.json", rebuilt, style)
        assert snapshot(source) == original and snapshot(work) == pristine
        for path in ["pack.json", *manifest["meshes"].values()]:
            assert (output / path).read_bytes() == (rebuilt / path).read_bytes()
        print("OK", name, len(changed), "changed, 4 calls, UTF-8 bytes",
              sum(x["bytes"] for x in steps[4:6] + steps[-2:]))
        save(d / "steps.json", steps)

    check("one", ["--work", work], ["seat"])
    check("both", ["--look"], ["seat", "pad"])


if __name__ == "__main__":
    if len(sys.argv) > 1:
        verify(Path(sys.argv[1]))
    else:
        with TemporaryDirectory() as tmp:
            verify(Path(tmp) / "reuse")
