"""One assembly from a new directory through edits, zones and handoff."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
from shutil import copyfile
from statistics import median
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import perf_counter

from focus import ROOT, read, rows, run, save


def compact(doc):
    return json.dumps(doc, ensure_ascii=False, separators=(",", ":"))


def fixture():
    doc = json.loads(run("mount", "--example"))
    guide, rib, spare = doc["scene"]
    guide.update(position=[0, 1.3, -1.8], align="start", yaw=7, pitch=8, scale=1.1)
    doc["assets"].append(dict(id="unit", size=[.2, .4, .2], children=[
        dict(id="cap", asset="tip", position=[0, .08, 0])]))
    rib.update(id="ribs", asset="unit", pin="top", stations=dict(count=12),
               scale=.8, yaw=23, pitch=14, lift=.04)
    del rib["at"]
    doc["assets"].append(dict(id="assembly", size=[8, 5, 8], children=[rib, guide]))
    doc["scene"] = [dict(id="rig", asset="assembly", yaw=25, pitch=9, scale=1.12),
                    dict(id="fixed", asset="tip", position=[4, 0, 4])]
    return doc


def cli(d, *args):
    return json.loads(run(*args, cwd=d))


def bytefiles(path):
    return {p.relative_to(path): p.read_bytes() for p in path.rglob("*") if p.is_file()}


def batch(d, stats):
    def call(*args):
        return cli(d, *args)

    uniform = fixture()
    rib, guide = uniform["assets"][-1]["children"]
    singles = []
    for i in range(12):
        row = dict(rib, id="item"+str(i), at=i/11)
        del row["stations"]
        singles.append(row)
    expanded = deepcopy(uniform)
    expanded["assets"][-1]["children"] = singles+[guide]
    def build(doc, name):
        save(d/(name+".json"), doc)
        reply = call("build", name+".json", name)
        assert not reply["warnings"], reply
        call("pack", name+".json", name)
        return rows(read(d/name/"pack.json"))
    multi = build(uniform, "many")
    single = build(expanded, "single")
    assert (d/"single/scene.obj").read_bytes() == (d/"many/scene.obj").read_bytes()
    for i in range(12):
        suffix = str(i/11) if i not in (0, 11) else str(int(i==11))
        for leaf in ("", "/cap"):
            a = multi["rig/ribs/s"+suffix+leaf]
            b = single["rig/item"+str(i)+leaf]
            for k in ("rotation", "scale", "position", "mesh", "material", "params"):
                assert a.get(k) == b.get(k), (i, k)
    stats["declarationBytes"] = dict(single=len(compact(singles)), batch=len(compact(rib)))
    assert call("locate","many.json","--batch","rig/ribs")["total"] == 12
    assert call("find","many.json","--id","rig/ribs/s1")["mount"]["at"] == 1
    named = deepcopy(uniform)
    spec = named["assets"][-1]["children"][0]
    spec["stations"] = [dict(key="left", at=.12), dict(key="main", at=.51)]
    base = build(named, "named")
    assert base["fixed"] == multi["fixed"]
    changed = deepcopy(named)
    children = changed["assets"][-1]["children"]
    children[0]["stations"].reverse()
    children[0]["stations"].insert(1, dict(key="inserted", at=.7))
    children.reverse()
    new = build(changed, "inserted")
    assert all(new[k] == v for k,v in base.items())
    assert len(new) == len(base)+2
    # One point, custom range and old edits without an adoption record.
    thin = deepcopy(uniform)
    args = thin["assets"][-1]["children"][0]
    args["stations"] = {"count":1, "from":.25, "to":.5}
    assert "rig/ribs/s0.375" in build(thin, "one")
    args["stations"]["count"] = 3
    assert "rig/ribs/s0.375" in build(thin, "three")
    thin["edits"]=[dict(id="rig/ribs/s0.375/cap",asset="tip",params=dict(color=[11,22,33]))]
    args["stations"]["count"] = 4
    save(d/"bad.json", thin)
    run("check","bad.json",cwd=d,error="stale target")
    bad = [[], {}, {"count": 0}, {"count": 1.5}, {"count": 20001},
           {"count":3,"from":.6,"to":.2}, {"count":3,"to":1.1},
           [dict(key="a",at=.1)]*2, [dict(key="a",at=1.5)], [dict(key="b")],
           *[[dict(key=k,at=.1)] for k in ("",".","..","a/b"," ","\\","\0")]]
    for v in bad:
        args["stations"] = v
        save(d/"bad.json",thin)
        run("check","bad.json",cwd=d,error="stations")
    for v,error in [(dict(stations=dict(count=20000)),"budget"),
                    (dict(stations=dict(count=1), at=.1),"either at"),
                    (dict(stations=dict(count=1),lift=10),"exceeds group size")]:
        copy = deepcopy(uniform)
        copy["assets"][-1]["children"][0].update(v)
        save(d/"bad.json",copy)
        run("check","bad.json",cwd=d,error=error)
    text = compact(uniform).replace('"count":12','"count":1e999')
    (d/"bad.json").write_text(text)
    run("check","bad.json",cwd=d,error="stations")
    top = json.loads(run("mount","--example",cwd=d))
    top["scene"][1].pop("at")
    top["scene"][1]["stations"] = {"count":3}
    build(top,"plain")
    assert call("locate","plain.json","--batch","fin")["total"]==3
    call("locate","plain.json","--id","fin/s0.5","--save","mid")
    call("try-edit","mid",'{"color":[210,43,51]}',"mid-work")
    record=call("accept","mid-work","plain/pack.json","mid-final")["record"]
    for count in (4,5):
        top["scene"][1]["stations"]["count"]=count
        save(d/"resampled.json",top)
        check=call("rebuild",record,"resampled.json","n"+str(count),"--follow-mount")
        assert check["complete"] == (count==5)
        if count==4:
            assert not check["ok"] and check["issues"][0]["id"]=="fin/s0.5"
    print("OK  scalar and batch OBJ identical, named insertion stable, bad keys, count and bounds")
    return named, changed


def revise(d, named, changed):
    def call(*args):
        return cli(d, *args)
    key = "rig/ribs/main/cap"
    assert call("locate","named.json","--id",key,"--save","pick")["total"] == 1
    change = '{"color":[170,50,20]}'
    assert call("try-edit","pick",change,"trial")["changed"] == 1
    adopted = call("accept","trial","named/pack.json","final")
    assert adopted["ok"] and adopted["complete"] and adopted["changed"] == 1
    old = rows(read(d/"named/pack.json"))
    detailed = rows(read(d/adopted["pack"]))
    assert {k for k,v in old.items() if v != detailed[k]} == {key}
    assert old[key]["mesh"] != detailed[key]["mesh"]
    call("keep",adopted["pick"],"trim@1")
    assert call("rebuild",adopted["record"],"inserted.json","reorder")["complete"]
    changed["assets"][0]["params"].update(steps=21,path=[
        [0,0,0],[.3,.8,1],[1,.7,2],[1.2,.3,3]])
    save(d/"regen.json", changed)
    assert not call("rebuild",adopted["record"],"regen.json","strict")["ok"]
    follow = call("rebuild",adopted["record"],"regen.json","live","--follow-mount")
    assert follow["ok"] and follow["complete"] and follow["verifiedFields"] == 1
    live = rows(read(d/follow["pack"]))
    assert live["fixed"] == old["fixed"] and live[key] == detailed[key]
    assert live["rig/ribs/main"]["position"] != detailed["rig/ribs/main"]["position"]
    assert live["rig/ribs/left/cap"] == old["rig/ribs/left/cap"]
    original = bytefiles(d/"final")
    for case in ("host","missing","fraction","conflict"):
        doc = deepcopy(named)
        children = doc["assets"][-1]["children"]
        row = children[0]
        if case == "host":
            children.append(dict(children[1],id="copy"))
            row["mount"] = "copy"
        elif case == "missing":
            row["stations"].pop()
        elif case == "fraction":
            row["stations"][-1]["at"] = .52
        else:
            doc["edits"]=[dict(id=key,asset="tip",params=dict(color=[1,2,3]))]
        save(d/"bad.json",doc)
        report = call("rebuild",adopted["record"],"bad.json",case,"--follow-mount")
        assert not report["ok"] and report["issues"][0]["id"] == key, report
    assert bytefiles(d/"final") == original and read(d/"named.json") == named
    print("OK  local edit, keep, replay, follow and four protected conflicts")
    return follow


def atlas(d, *args):
    p = subprocess.run([sys.executable, ROOT/"scripts/atlas.py", *args], cwd=d,
                       capture_output=True, timeout=60)
    assert not p.returncode, (args, p.stdout, p.stderr)
    return json.loads(p.stdout), len(p.stdout)


def world(d, source, stats, repeat):
    target = "stands/p1/ribs/main/cap"
    plan = dict(source, zones=dict(width=48, depth=16, columns=3, rows=1), scene=[
        dict(id="stands", asset="assembly", slots=[
            dict(key="p"+str(i), position=[8+16*i, 0, 8]) for i in range(3)])])
    save(d/"plan.json", plan)
    commands = []

    def call(*args):
        start = perf_counter()
        report, size = atlas(d, *args)
        commands.append(dict(args=args, ms=round((perf_counter()-start)*1000,2),
                             bytes=size, zonesRead=report.get("read",{}).get("zonesRead"),
                             packCalls=report.get("work",{}).get("worldPackCalls")))
        return report

    assert call("index","plan.json","base")["zones"] == 3
    found = call("query","base","--id",target)
    assert found["total"] == 1 and found["read"]["zonesRead"] == 1
    color = '{"color":[130,30,60]}'
    edit = call("edit","base","draft","--id",target,"--params",color)
    assert edit["impact"]["changed"]["examples"] == [target]
    local = call("diff","base","draft","--local")
    assert local["edits"]["touched"]["examples"] == [target] and not local["issues"]
    assert call("pack","base","first")["work"]["worldPackCalls"] == 3
    preview = call("pack","draft","preview","--reuse","first")
    assert preview["draft"] and preview["work"]["worldPackCalls"] == 1
    approved = call("verify","draft","approved")
    assert approved["ok"] and approved["complete"] and approved["fullZones"] == 3
    assert (d/approved["record"]).is_file() and approved["target"] == target
    assert call("index",approved["plan"],"final-index")["zones"] == 3

    def files(name):
        return {k:v for k,v in bytefiles(d/name).items()
                if k.name.startswith("pack-") or k.parts[0]=="meshes"}

    times = {}
    for label, index, flags, n in [("same","base",["--reuse","first"],0),
                                   ("full","final-index",[],3),
                                   ("incremental","final-index",["--reuse","first"],1)]:
        durations = []
        for i in range(repeat):
            name = label+str(i)
            report = call("pack",index,name,*flags)
            assert report["ok"] and not report["draft"]
            assert report["work"]["worldPackCalls"] == n
            assert report["work"]["packsReused"] == 3-n
            if n == 1:
                assert report["rebuilt"]["examples"] == [found["hits"][0]["zone"]]
            durations.append(commands[-1]["ms"])
            assert files(name) == files("first" if n==0 else "preview")
        times[label] = median(durations)
    ref = read(d/"first/pack-r0c1.json")
    revised = read(d/"incremental0/pack-r0c1.json")
    assert {k for k,v in rows(ref).items() if rows(revised)[k]!=v} == {target}
    assert (d/approved["pack"]).read_bytes() == (d/"incremental0/pack-r0c1.json").read_bytes()
    for z in ("r0c0","r0c2"):
        path = "pack-"+z+".json"
        assert (d/"first"/path).read_bytes() == (d/"full0"/path).read_bytes()
    stats["atlas"] = dict(commands=commands, repeat=repeat, medianMs=times,
                          patchBytes=len(color.encode()), identicalFiles=len(files("full0")))
    print("OK  three zones, preview and reindexed approval match full, calls 3/0/1, median wall ms", times)


def handoff(d, follow, stats, observe):
    saved = cli(d,"method-save",follow["copy"],"arc@1","--about",'{"tags":["沿程支件"]}')
    other = d/"recipient"
    (other/"methods").mkdir(parents=True)
    source = d/saved["file"]
    copyfile(source, other/saved["file"])
    baseline = bytefiles(d/"live")
    commands = []

    def call(*args):
        out = run(*args, cwd=other)
        commands.append(dict(op=args[0],bytes=len(out.encode())))
        return json.loads(out)

    hit = call("search","沿程支件")["hits"][0]
    card = call(*hit["next"])
    assert not card["missingCode"]
    patch = compact(dict(assets={card["sweeps"][0]:dict(params=dict(
        steps=13,path=[[0,0,0],[.3,1,1],[1,0,2],[.8,1,3]]))}))
    local = call(*card["next"],patch)
    call(*local["build"][:-1],"obj")
    assert (other/"obj/scene.obj").is_file()
    # Discover the edited child in this small result without a source ID.
    found = call(*local["next"],"--limit",str(local["instances"]))
    assert found["total"] == local["instances"]
    target, = [row["id"] for row in found["hits"] if row["edited"]]
    selected = call("locate",local["copy"],"--id",target,"--save","pick")
    assert selected["hits"][0]["params"]["color"] == [170,50,20]
    color = '{"color":[13,93,125]}'
    assert call("try-edit","pick",color,"trial")["changed"] == 1
    adopted = call("accept","trial",local["pack"],"retouched")
    assert adopted["ok"] and adopted["complete"] and adopted["record"]
    a = rows(read(other/local["pack"]))
    b = rows(read(other/adopted["pack"]))
    assert {k for k,v in a.items() if v!=b[k]} == {target}
    assert bytefiles(d/"live") == baseline and source.read_bytes() == (other/saved["file"]).read_bytes()
    stats["recipient"] = dict(commands=commands, patchBytes=len(patch.encode())+len(color.encode()),
                              outputBytes=sum(row["bytes"] for row in commands))
    print("OK  one-file method transfer, independent rebuild and re-edit")
    if observe:
        camera = dict(eye=[3,2.7,2.5],target=[.85,1.8,-.4],fov=42,width=384,height=240,near=.05)
        save(d/"camera.json", camera)
        pixels = []
        for label, path in [("original",d/follow["pack"]),("reshaped",other/local["pack"]),
                            ("recolored",other/adopted["pack"])]:
            out = subprocess.check_output([sys.executable, ROOT/"scripts/observe.py",path,
                "--watch",target,"--camera","camera.json","--brief","-o",label],cwd=d)
            view = json.loads(out)
            row = view["targets"][0]
            assert view["complete"] and row["visiblePixels"] > 0
            pixels.append([row["visiblePixels"],row["projectedPixels"]])
        assert pixels[1]==pixels[2] and (d/"reshaped/view.png").read_bytes() != (d/"recolored/view.png").read_bytes()
        stats["sameCamera"] = pixels
        print("OK  same camera visible/projected pixels", pixels)


def test(d,repeat,observe):
    stats = {}
    intro = run("guide","--short",cwd=d)
    assert json.loads(intro)["next"] == ["search","--short","关键词"]
    stats["shortBytes"] = {"project":len(intro.encode())}
    named, changed = batch(d, stats)
    follow = revise(d, named, changed)
    handoff(d, follow, stats, observe)
    world(d, named, stats, repeat)
    for path,kind in [("named.json","recipe"),("plan.json","plan"),("trial","trial"),
                      ("final","record"),("base","atlas"),("draft","atlas"),("approved","record")]:
        out = run("guide","--short",path,cwd=d)
        stats["shortBytes"][path] = len(out.encode())
        card = json.loads(out)
        assert card["kind"] == kind and card["unchecked"] and card["next"]
        if path == "draft":
            assert card["status"] == "draft" and "verify" in card["next"]
        if path == "approved":
            assert card["currentInput"] == "approved/plan.json"
    assert max(stats["shortBytes"].values()) <= 1024
    save(d/"cost.json",stats)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", type=Path)
    parser.add_argument("--repeat",type=int,default=1,choices=range(1,21))
    parser.add_argument("--observe",action="store_true")
    args = parser.parse_args()
    subprocess.run(["moon","build","--target","native","--debug"],cwd=ROOT,check=True)
    with TemporaryDirectory() as temp:
        folder = args.keep.resolve() if args.keep else Path(temp)
        if args.keep:
            folder.mkdir()
        test(folder, args.repeat, args.observe)
