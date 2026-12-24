"""Native multi-round acceptance. --images also verifies local crops and OBJ boards."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from focus import ROOT, obj, read, rows, run, save
from review import same_layout

COUNTER = "market/row/r0c1/counter"


def trial(work, plan, out, *args):
    file = out.with_suffix(".json")
    save(file, plan)
    index = json.loads(run("focus-options", work, file, out, *args))
    assert index == read(out / "index.json") and read(out / "plan.json") == plan
    return index


def without_images(d):
    source, work = ROOT / "examples/console.json", d / "knob"
    before = source.read_bytes()
    run("focus", source, "knobs/r0c1", work)
    initial = (work / "edit.json").read_bytes()
    swap = {"use": "new", "assets": [{"id": "new", "source": "studio/dial@1"}]}
    plan = [{"id": "smooth", "edit": {".": {"sides": 40}}},
            {"id": "dial", "swap": swap, "edit": {".": {"angle": 50}}},
            {"id": "invalid", "edit": {".": {"sides": -1}}}]
    out = d / "unattended"
    index = trial(work, plan, out)
    assert len(index["candidates"]) == 2 and index["rejected"][0]["id"] == "invalid"
    assert not (work / "intent.json").exists()
    assert (work / "edit.json").read_bytes() == initial and source.read_bytes() == before
    assert not list(out.rglob("result.json"))
    for item in index["candidates"]:
        path = out / item["round"]
        assert read(path / "context.json")["focus"]["selected"]["seed"] == index["seed"]
        assert len(obj(path / "preview")[1]) == item["triangles"]
        same_layout(path / "before", path / "after", "knobs/r0c1")
    best = min(index["candidates"], key=lambda r: r["triangles"])
    assert best["id"] == "smooth"
    run("focus-apply", out / best["round"])
    assert len(list(out.rglob("result.json"))) == 1
    run("focus-options", work, out.with_suffix(".json"), out, error="exists")
    for options, error in [([{"id":"../unsafe"}], ".id"), (plan[:1]*2, "duplicate"),
                           ([{"id":"ok", "edits":{}}], "unknown field")]:
        save(d / "invalid.json", options)
        run("focus-options", work, d / "invalid.json", d / "never", error=error)
        assert not (d / "never").exists()
    save(d / "invalid.json", plan[-1:] + [{"id":"empty"}])
    run("focus-options", work, d / "invalid.json", d / "failed", error="all candidates")
    assert not read(d / "failed/index.json")["candidates"]
    assert "empty candidate" in read(d / "failed/index.json")["rejected"][1]["error"]
    print("OK  no image, parameter and model trials, automatic selection, isolated rejection")


def local_reviews(d, images):
    work = d / "knob"
    local = {"scope": "selection", "eye": [0, 1, 0]}
    context = {"scope": "context", "eye": [1, 1, 1]}
    save(work / "intent.json", {"views": [context, local]})
    plan = [{"id": "blue", "edit": {".": {"color": [30, 130, 190]}}}]
    for name, args in [("full", ()), ("local", ("--layout",))]:
        batch = d / name
        trial(work, plan, batch, *args)
        folder = batch / "rounds/blue"
        # Swapping just the local OBJ changes the displayed colour, not the face count.
        base = (folder / "base/scene.obj").read_bytes()
        preview = (folder / "preview/scene.obj").read_bytes()
        assert base != preview and obj(folder / "base")[1] == obj(folder / "preview")[1]
        for side, original, other in [("base", base, preview), ("preview", preview, base)]:
            file = folder / side / "scene.obj"
            file.write_bytes(other)
            run("focus-apply", folder, error=f"stale review {side}/scene.obj")
            assert not (folder / "result.json").exists()
            file.write_bytes(original)
        run("focus-apply", folder)
    print("OK  full and layout reviews refuse mismatched original and preview OBJs")
    if images:
        from board import build
        build(d / "local", d / "local-board")
        views = read(d / "local-board/views.json")
        assert len(views) == 1 and views[0]["scope"] == "selection" and views[0]["eye"] == local["eye"]
        save(work / "intent.json", {"views": [context]})
        trial(work, plan, d / "context-only", "--layout")
        build(d / "context-only", d / "fallback")
        assert [v["scope"] for v in read(d / "fallback/views.json")] == ["selection"]
        save(d / "views.json", [local, context])
        invalid = d / "bad-views"
        p = subprocess.run([sys.executable, ROOT / "scripts/board.py", d / "local", invalid,
                            "--views", d / "views.json"], text=True, capture_output=True)
        assert p.returncode and "--layout" in p.stderr and "context" in p.stderr and "selection" in p.stderr
        assert not invalid.exists()
        print("OK  layout board keeps local cameras, falls back and rejects explicit context views")


def streets(d, images):
    source, work = ROOT / "examples/market.json", d / "street"
    before = source.read_bytes()
    run("focus", source, "market", work)
    objfile = work / "base/scene.obj"
    old = objfile.read_bytes()
    if images:
        from references import extract
        intent = read(ROOT / "studies/market/intent.json")
        save(work / "intent.json", intent)
        data = extract(intent, d / "refs")
        assert data[0]["crop"] == [144,75,310,160]
        assert data[0]["palette"][0]["rgb"] == [195,64,45]
        assert data[1]["palette"][0]["rgb"] == [35,86,95]
        assert data[2]["silhouette"] == dict(pixels=6, fraction=.6, box=[0,0,5,2], aspect=2.5)
    else:
        data = [{"palette":[{"rgb": [151,85,64]}]}, {"palette":[{"rgb": [36,101,120]}]},
                {"grid":[[255,255,0,255,255],[255,0,0,0,255]]}]
        save(d / "text-only.json", data)
    measurements = d / ("refs/measurements.json" if images else "text-only.json")
    plan = json.loads(subprocess.check_output([sys.executable, ROOT/"studies/market/propose.py", measurements]))
    first = d / "first"
    index = trial(work, plan, first)
    assert [o["id"] for o in index["candidates"]] == ["line","court","air"]
    assert not index["rejected"]
    for opt in index["candidates"]:
        path = first / opt["round"]
        assert opt["preserved"] == [COUNTER] and opt["movedEdits"] == [] and opt["outside"] == 392
        assert len(obj(path / "after")[1]) == opt["sceneTriangles"]
        assert len(obj(path / "preview")[1]) == opt["triangles"]
        assert opt["sceneDelta"] == opt["delta"]
        same_layout(path / "before",path / "after","market")
    # Compare three distinct grid outcomes with one edited counter.
    def layout(grid):
        return {".": {"rules": {"row":{"grid":grid}}}}
    bad = [{"id":"lost","edit":layout([[255,0,255,255,255],[0,0,0,0,0]])},
           {"id":"tight","edit":layout([[255]*6])},
           {"id":"shift","edit":layout([[255]*4])}]
    diagnostic = trial(work,bad,d/"limits","--layout")
    assert "stale target" in diagnostic["rejected"][0]["error"]
    assert "exceeds cell" in diagnostic["rejected"][1]["error"]
    assert diagnostic["candidates"][0]["movedEdits"] == [COUNTER]
    assert diagnostic["candidates"][0]["sceneTriangles"] is None
    court = first/"rounds/court"
    planned = rows(read(court/"after/layout.json"))
    cells = {f"market/row/r{r}c{c}" for r, row in enumerate(data[2]["grid"])
             for c, value in enumerate(row) if value == 255}
    assert {k for k,v in planned.items() if v["parent"] == "market"} == cells
    assert planned["market/row/r0c1"]["params"]["color"] == data[0]["palette"][0]["rgb"]
    assert planned[COUNTER]["params"]["color"] == [247,171,50]
    blue = data[1]["palette"][0]["rgb"]
    edit = [{"id":key, "label":label, "edit":{"row/r0c1":{"stripes":n,"color":blue}}}
            for key,label,n in [("shade","第二档蓝篷",9), ("light","第二档蓝篷减面",3)]]
    second = d / "second"
    candidates = trial(court,edit,second)["candidates"]
    chosen = min(candidates, key=lambda r:r["sceneTriangles"])
    assert chosen["id"] == "light"
    selected = second / chosen["round"]
    run("focus-apply", selected)
    result = selected / "result.json"
    assert read(result)["edits"][0] == read(source)["edits"][0]
    frozen = d / "frozen.json"
    frozen.write_text(run("freeze",result),encoding="utf8")
    run("build", frozen.name, "replay", cwd=d)
    assert (d/"replay/scene.obj").read_bytes() == (selected/"after/scene.obj").read_bytes()
    revised = rows(read(d/"replay/layout.json"))
    assert {k for k in planned if planned[k] != revised[k]} == {"market/row/r0c1"}
    assert revised.keys() == planned.keys() and revised["market/row/r0c1"]["params"]["color"] == blue
    assert source.read_bytes() == before and objfile.read_bytes() == old
    assert len(list(first.rglob("result.json"))) == 0
    print("OK  three street variants, preserved counter, movement warnings, second round and frozen OBJ")
    if images:
        from board import build
        build(first,d/"display",snapshot=d/"refs")
        build(second,d/"detail",views_file=d/"display/views.json",snapshot=d/"refs")
        assert read(d/"display/views.json") == read(d/"detail/views.json")
        for i in (1,2):
            name = f"view-{i}-0.png"
            assert (d/"display"/name).read_bytes() == (d/"detail"/name).read_bytes()
        assert read(d/"display/board.json")["measurements"] == data
        print("OK  measured palettes and plan, three alternatives, identical original frames across rounds")


def image_checks(d):
    from references import measure
    mask = "studies/market/court.pgm"
    ref = {"source":mask,"mask":mask,"region":[1,0,4,1]}
    stats, _ = measure(ref)
    assert stats["silhouette"] == dict(pixels=3, fraction=.75, box=[0,0,4,1], aspect=4)
    assert stats["palette"] == [{"rgb":[255,255,255],"fraction":1.0}]
    assert measure({"source":mask,"role":"plan","cells":[1,1]})[0]["grid"] == [[153]]
    assert measure({"source":mask,"role":"silhouette","region":[2,0,1,2]})[0]["silhouette"]["aspect"] is None
    for spec in [{"region":[0,0,6,2]}, {"cells":[5,2]}, {"role":"plan"}, {"source":"https://invalid.test/no"},
                 {"role":"plan","cells":[0,2]}, {"mask":"docs/dial-pair.png"}]:
        try:
            measure({"source":mask, **spec})
        except ValueError:
            continue
        raise AssertionError(spec)
    print("OK  measured a supplied mask, downsampled gray, refused bad crop, mask, URL and ambiguous mapping")


def verify(root, images):
    if images:
        image_checks(root)
    without_images(root)
    local_reviews(root, images)
    streets(root, images)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--images",action="store_true")
    parser.add_argument("--keep",type=Path)
    args = parser.parse_args()
    subprocess.run(["moon","build","--target","native","--debug"],cwd=ROOT,check=True)
    if args.keep:
        args.keep.mkdir()
        verify(args.keep,args.images)
    else:
        with TemporaryDirectory() as temp:
            verify(Path(temp),args.images)
