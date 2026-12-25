"""Check author-supplied choices against actual world planning and exports."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save
from field_test import large_source


def cli(*args):
    return json.loads(run(*args))


def gate():
    data = cli("land","--example")
    data["land"] = dict(roads=data["land"]["roads"])
    data["scene"] = data["scene"][-1:]
    data["scene"][0]["slots"][0]["position"] = [15,0,7]
    return data


def space(d):
    src = d/"gate.json"
    data = gate()
    save(src,data)
    before = src.read_bytes()
    ask = dict(size=[2,3],points=[[15,7],[15,12],[0,0],[15,12]])
    save(d/"ask.json",ask)
    info = cli("land",src,"--space","@"+str(d/"ask.json"))
    assert info==cli("land",src,"--space",json.dumps(ask))
    road,free,edge,same = info["results"]
    assert road["blockedBy"]=="road/link" and road["blockingBounds"]==[14,6,16,8]
    assert edge["blockedBy"]=="boundary" and free==same and free["fits"]
    assert free["position"]==[15,0,12] and info["freeTested"]==2
    search = dict(size=[2,3],rect=[0,0,32,16],step=1,limit=4)
    page = cli("land",src,"--space",json.dumps(search))
    assert page["samples"]==434 and page["tested"]==4
    assert [r["point"] for r in page["results"]]==[[x,1.5] for x in range(1,5)]
    assert cli("land",src,"--space",json.dumps(dict(search,rect=[0,0,1,1])))["samples"]==0
    assert cli("land",src,"--space",json.dumps(dict(search,rect=[0,6,18,9])))["results"]==[]
    for separate in (False,True):
        request=dict(search,size=[4,3],gap=.25,separate=separate)
        lots=cli("land",src,"--space",json.dumps(request))["results"]
        assert [r["point"][0] for r in lots]==([2,7,12,17] if separate else [2,3,4,5])
        trial=deepcopy(data)
        trial["zones"].update(rows=1,columns=1)
        trial["land"]["gap"]=.25
        trial["assets"].append(dict(id="lot",source="forge/block@1",params=dict(size=[4,3,3])))
        trial["scene"].append(dict(id="row",asset="lot",slots=[
            dict(key=f"p{i}",position=r["slotPosition"]) for i,r in enumerate(lots)]))
        save(d/"lots.json",trial)
        dst=d/str(separate)
        cli("world-plan",d/"lots.json",dst)
        pack=cli("world-pack",dst/"world.json",d/("pack"+str(separate)),"r0c0")
        assert [r["position"] for r in read(Path(pack["pack"]))["instances"]
                if r["id"].startswith("row/")]==[r["position"] for r in lots[:4 if separate else 1]]
    for bad,reason in [
        (dict(search,separate=1),"boolean"),(dict(ask,separate=True),"rect"),
        (dict(search,step=.0001),"65536"),(dict(search,step=0),"step"),
        (dict(search,limit=33),"limit"),(dict(ask,size=[0,1]),"width"),
        (dict(ask,points=[[0,1]]*65),"64"),(dict(ask,points=[[1,2,3]]),"[x,z]"),
        (dict(search,points=[[1,1]]),"points")]:
        run("land",src,"--space",json.dumps(bad),error=reason)
    assert src.read_bytes()==before
    # Omitted objects leave no invisible footprint. Touching clearance is valid.
    data["land"]=dict(terrain="hills",step=1,gap=.25,blocks=[[2,2,4,4]])
    leader=data["scene"][0]
    leader["reserve"]=1
    leader["slots"].append(dict(key="other",position=[16.6,0,7]))
    save(d/"pair.json",data)
    req=dict(size=[1,1],points=[[16.75,7],[16.749,7],[17.5,7],[2,3]])
    hit,blocked,far,block=cli("land",d/"pair.json","--space",json.dumps(req))["results"]
    assert hit["fits"] and far["fits"] and blocked["blockedBy"]=="avenue/gate"
    assert hit["height"]==cli("land",d/"pair.json","--point","16.75","7")["height"]
    assert far["position"][1]>0 and far["slotPosition"]==[17.5,0,7]
    data["scene"].append(dict(id="fresh",asset="pine",slots=[dict(key="hand",position=far["slotPosition"])]))
    save(d/"insert.json",data)
    cli("world-plan",d/"insert.json",d/"insert")
    actual=next(s for s in read(d/"insert/slots.json")["slots"] if s["id"]=="fresh/hand")
    assert actual["world"]["position"]==far["position"]
    assert blocked["blockingBounds"]==[14,6,16,8] and block["blockedBy"]=="block/0"
    run("land",d/"pair.json","--space",json.dumps(dict(req,gap=.1)),error="gap")
    for flag in ("--example","--grid-example"):
        line=cli("world-plan",flag)
        save(d/"raw.json",line)
        hits=cli("land",d/"raw.json","--space",'{"size":[1,1],"points":[[1,2],[6,1]]}')["results"]
        assert hits[0]["blockedBy"]=="lights/mark0" and hits[0]["height"] is None
        if flag=="--example":
            assert hits[1]["blockedBy"]=="boundary"
    print("OK  road, block, boundary, gaps, skipped reserve, file input, points, search limits and both plain plans")


def policy(d):
    data=gate()
    src=d/"gate.json"
    check=lambda: cli("land",src,"--preflight")
    original=check()
    assert original["ok"] and original["implicitSlotSkips"]==1 and original["placed"]==0
    assert "avenue/gate" in cli("world-plan",src,d/"old")["warnings"][0]
    assert read(d/"old/land.json")["kept"]==0
    data["scene"][0]["slots"] += [dict(key=f"s{i}",position=[i+2,0,7]) for i in range(5)]
    data["scene"].append(cli("land","--example")["scene"][0])
    must=dict(onFail="error")
    optional=dict(onFail="skip")
    data["land"]["intent"]={"avenue":must,"avenue/gate":optional}
    src=d/"mixed.json"
    save(src,data)
    report=check()
    assert not report["ok"] and report["blocked"]==5 and report["placed"]>0
    assert len(report["blockedExamples"])==3 and report["explicitSkips"]==1
    assert report["skippedExamples"][0]==dict(id="avenue/gate",blockedBy="road/link")
    query='{"size":[1.1,1.1],"points":[[15,7],[15,9],[15,12]]}'
    ask=cli("land",src,"--space",query)
    assert ask["blocked"]==5 and "original plan blocked" in ask["warning"]
    assert ask["results"][0]["blockedBy"]=="road/link" and check()==report
    run("world-plan",src,d/"never",error="avenue/s0 conflicts with road/link")
    assert not (d/"never").exists()
    page=cli("land",src,"--batch","avenue","--skipped","--limit","2")["candidates"]
    assert [r["status"] for r in page]==["skipped","blocked"]
    src=d/"check.json"
    for change,reason in [
        (dict(intent={"avenue/bad":must}),"missing leader"),
        (dict(intent={"avenue":dict(onFail="silent")}),"onFail"),
        (dict(avoid="off"),"incompatible"),
        (dict(intent={"avenue":optional},omit=["avenue/absent"]),"missing leader")]:
        bad=deepcopy(data)
        bad["land"].update(change)
        save(src,bad)
        assert not check()["ok"] and reason in check()["error"]
        run("world-plan",src,d/"never",error=reason)
    data=gate()
    data["land"].update(intent={"avenue":optional},avoid="error")
    save(src,data)
    assert check()["ok"] and check()["explicitSkips"]==1
    data["edits"]=[dict(id="avenue/gate",asset="pine",params=dict(height=2))]
    save(src,data)
    assert check()["blocked"]==1 and "stale target" in check()["error"]
    data=gate()
    data["land"].update(protect=["avenue/gate"],intent={"avenue":must})
    save(src,data)
    assert check()["ok"] and check()["placed"]==1
    data["land"]["roads"][0]["mode"]="line"
    save(src,data)
    assert not check()["ok"] and "blocked cell" in check()["error"]
    run("land",src,"--space",query,error="blocked cell")
    run("world-plan",src,d/"never",error="blocked cell")
    off=gate()
    off["land"]["avoid"]="off"
    save(src,off)
    assert check()["ok"] and check()["placed"]==1 and check()["avoid"]=="off"
    for flag in ("--example","--grid-example"):
        plain=cli("world-plan",flag)
        save(src,plain)
        assert check()["ok"] and not check()["terrain"] and check()["avoid"]=="off"
        assert check()["placed"]==4
        plain["edits"][0]["id"]="lights/lost"
        save(src,plain)
        assert not check()["ok"] and check()["stage"]=="replay"
    print("OK  default warning, mixed policies, many conflicts, fixed road, detour, edit, off and plain replay")


def large(d):
    data = large_source()
    data["land"] = dict(terrain="hills",step=4,gap=.4)
    save(d/"large.json",data)
    packet = run("land",d/"large.json","--space",'{"size":[1,1],"rect":[400,100,500,200],"step":1,"limit":4}')
    reply = json.loads(packet)
    assert len(packet.encode())<1300 and len(reply["results"])==4
    print("OK  128 zones, 4 independent openings",len(packet.encode()),"bytes")


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--keep",type=Path)
    keep=parser.parse_args().keep
    subprocess.run(["moon","build","--target","native","--debug"],cwd=ROOT,check=True)
    with TemporaryDirectory() as t:
        dest=keep.resolve() if keep else Path(t)
        if keep:
            dest.mkdir()
        space(dest)
        policy(dest)
        large(dest)
