"""Resolved road dependencies, arbitrary path consumers and stable unrelated families."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, run, save
from land_test import get, live, plan


def routing(d):
    source=get("land","--example")
    before=deepcopy(source)
    edge=dict(id="edge",asset="pine",space="link",rule="studio/along@1",
              params=dict(side=3,spacing=3,start=2))
    source["scene"].append(edge)
    plan(d,"edge",source)
    src=d/"edge.json"
    road=get("land",src,"--expand")["land"]["roads"][0]
    assert len(road["points"])==18
    manual=dict(source,spaces=[dict(id="link",points=[[x,0,z] for x,z in road["points"]])])
    plan(d,"manual",manual)
    alias=deepcopy(source)
    alias["spaces"]=[dict(id="bank",road="link")]
    alias["scene"][-1]["space"]="bank"
    plan(d,"alias",alias)
    slots=get("slots",src,"edge")
    assert len(slots["scene"][-1]["slots"])==11
    plan(d,"static",slots)
    actual=live(d/"edge")
    assert live(d/"manual")==live(d/"alias")==actual
    assert {k:dict(v,rule=actual[k]["rule"]) for k,v in live(d/"static").items()}==actual
    plan(d,"before",before)
    assert live(d/"before")=={k:v for k,v in actual.items() if not k.startswith("edge/")}
    assert get("land",src,"--batch","edge")["total"]==11
    for key in ("edge","edge/mark0"):
        bad=deepcopy(source)
        bad["land"]["protect"].append(key)
        save(d/"cycle.json",bad)
        run("world-plan",d/"cycle.json",d/"invalid",error="cycle "+key+" -> road/link")
    alias["spaces"][0]["road"]="lost"
    save(d/"missing.json",alias)
    run("world-plan",d/"missing.json",d/"invalid",error="missing road lost")
    assert not (d/"invalid").exists()
    print("OK  18 routed cells, 11 path samples equal explicit path, alias and slots, unchanged upstream, cycle and missing road")


def defaults(d):
    for i,(asset,width,count) in enumerate([("forge/block@1",2,25),("forge/tree@1.0.0",6,33),("studio/house@1",6,33)]):
        data=dict(format=1,seed=11,zones=dict(width=112,depth=40,columns=2,rows=1),
                  land=dict(roads=[dict(id="lane",points=[[5,21],[105,21]],width=width)]),
                  assets=[dict(id="part",source=asset)],
                  scene=[dict(id="edge",asset="part",space="lane",rule="studio/frontage@1")])
        reply=plan(d,"auto"+str(i),data)
        assert reply["skipped"]==0 and len(live(d/("auto"+str(i))))==count
    data["scene"][0].update(reserve=[6,12,6],params=dict(side="left"))
    data["land"].update(gap=1)
    assert plan(d,"reserve",data)["skipped"]==0
    placed=live(d/"reserve")
    assert len(placed)==14 and placed["edge/mark0"]["world"]["position"][2]==14
    data["scene"][0]["params"]["side"]=3
    assert plan(d,"explicit",data)["skipped"]==14
    print("OK  auto frontage on roads 2/6 m, reserved 6 m with gap, explicit overrides")


def frontage(d):
    data=get("land","--example")
    data.update(zones=dict(width=64,depth=32,columns=2,rows=1))
    data["land"]=dict(terrain="hills",step=1,roads=[dict(id="main",points=[[6,14],[26,14]])])
    data["assets"].append(dict(id="post",source="studio/marker@1"))
    data["scene"]=[
        dict(id="left",asset="post",space="main",rule="studio/frontage@1",params=dict(side=-3,gaps=[[4,5]])),
        dict(id="right",asset="pine",space="main",rule="studio/frontage@1"),
        dict(id="park",asset="pine",rule="forge/field@1",position=[36,0,0],width=24,depth=32)]
    key="left/mark0"
    data["edits"]=[dict(id=key,asset="post",params=dict(color=[41,51,61]))]
    plan(d,"short",data)
    a=live(d/"short")
    assert "left/mark1" not in a and "left/mark2" in a
    assert a[key]["world"]["position"][2]==11.5
    assert a["right/mark0"]["world"]["position"][2]==17.5
    assert abs(a[key]["world"]["rotation"][3])<1e-7
    assert abs(a["right/mark0"]["world"]["rotation"][3]-1)<1e-7
    original=get("land",d/"short.json","--id",key)["candidates"][0]
    changed=deepcopy(data)
    changed["land"]["roads"][0]["points"]=[[6,14],[6,21],[21,21],[26,14]]
    changed["moves"]=[original["pin"]]
    plan(d,"bent",changed)
    b=live(d/"bent")
    assert b[key]==a[key] and b["right/mark0"]["world"]!=a["right/mark0"]["world"]
    assert {k:r for k,r in a.items() if k.startswith("park/")}=={k:r for k,r in b.items() if k.startswith("park/")}
    pair=[]
    for name in ("short","bent"):
        w=d/name/"world.json"
        remote=get("world-pack",w,d/(name+"-pack"),"r0c1")
        path=Path(remote["pack"])
        pair.append([path.read_bytes()]+[(path.parent/f).read_bytes() for f in read(path)["meshes"].values()])
        nearby=get("world-pack",w,d/(name+"-pack"),"r0c0")
        row=next(r for r in read(Path(nearby["pack"]))["instances"] if r["id"]==key)
        assert row["params"]["color"]==[41,51,61]
    assert pair[0]==pair[1]
    changed["scene"][1]["params"]=dict(face=[28,31])
    plan(d,"aim",changed)
    aimed=live(d/"aim")
    assert all(aimed[k]==v for k,v in b.items() if not k.startswith("right/"))
    assert aimed["right/mark0"]["world"]["rotation"]!=b["right/mark0"]["world"]["rotation"]
    changed["scene"][0]["params"]["gaps"]=[[0,2]]
    save(d/"lost.json",changed)
    run("world-plan",d/"lost.json",d/"invalid",error="missing leader "+key)
    assert get("search","临街")["hits"][0]["id"]=="studio/frontage@1"
    print("OK  both sides, entrance, target, locked pose and colour, changed road, unrelated pack identical, lost key")


def bands(d):
    data=get("land","--example")
    data["scene"]=[dict(id="patch",asset="pine",slots=[
        dict(key=f"k{i}",position=[x,0,z]) for i,(x,z) in enumerate([(3,3),(6,5),(10,9),(14,11),(19,3)])]),
        dict(id="hand",asset="pine",slots=[dict(key="fixed",position=[24,0,3])])]
    data["land"]=dict(step=1,terrain="hills",roads=[dict(id="main",points=[[1,1],[31,1]])])
    plan(d,"plain",data)
    data["land"]["bands"]={"patch":[
        dict(metric="height",range=[0,5]),dict(metric="slope",range=[0,2]),
        dict(polygon=[[1,1],[18,1],[18,14],[1,14]],inside=True),
        dict(point=[14,11],range=[1,80]),dict(metric="boundary",density=[[0,1],[4,1]]),
        dict(road="main",scale=[[1.5,.5],[3.5,1],[7.5,1.2]],
             color=dict(field="crownColor",stops=[[1.5,[0,20,0]],[5.5,[100,100,80]]]))]}
    data["edits"]=[dict(id="patch/k2",asset="pine",params=dict(crownColor=[11,22,33]))]
    reply=plan(d,"bands",data)
    src=d/"bands.json"
    assert reply["skipped"]==2
    before,after=live(d/"plain"),live(d/"bands")
    assert before["hand/fixed"]==after["hand/fixed"]
    assert [after[f"patch/k{i}"]["world"]["scale"] for i in range(3)]==[.5,1,1.2]
    pack=get("world-pack",d/"bands/world.json",d/"band-pack","r0c0")
    colors={r["id"]:r["params"].get("crownColor") for r in read(Path(pack["pack"]))["instances"]}
    assert colors["patch/k0"]==[0,20,0] and colors["patch/k1"]==[50,60,40]
    second=get("world-pack",d/"bands/world.json",d/"band-pack","r1c0")
    assert next(r for r in read(Path(second["pack"]))["instances"] if r["id"]=="patch/k2")["params"]["crownColor"]==[11,22,33]
    road=get("land",src,"--road","main")
    assert road["points"]==get("land",src,"--expand")["land"]["roads"][0]["points"]
    assert road["cell"]==road["pavedXZ"]==[1,1] and "terrain" not in road
    row=get("land",src,"--id","patch/k1")["candidates"][0]
    assert row["bands"][-1]==3.5 and row["bandDefaults"]["crownColor"]==[50,60,40]
    assert {r["blockedBy"] for r in get("land",src,"--skipped")["candidates"]}=={"band/patch/2","band/patch/3"}
    for name in ("protected","pinned","override"):
        rev=deepcopy(data)
        rev["land"]["bands"]["patch"][4]["density"]=[[0,0]]
        rev["land"]["protect"]=["patch/k2"]
        if name=="protected":
            rev["land"]["protect"].append("patch/k1")
        else:
            rev["moves"]=[row["pin"]]
        if name=="override":
            rev["edits"].append(dict(id="patch/k1",asset="pine",params=dict(crownColor=[1,2,3])))
        plan(d,name,rev)
        current=get("world-pack",d/name/"world.json",d/(name+"-colors"),"r0c0")
        color=next(r["params"]["crownColor"] for r in read(Path(current["pack"]))["instances"] if r["id"]=="patch/k1")
        assert color==([1,2,3] if name=="override" else [50,60,40])
    run("land",src,"--road","absent",error="missing road")
    for bad in [dict(metric="slope",density=[[0,2]]),dict(road="lost",range=[0,1]),
                dict(metric="height",scale=[[1,1],[0,2]]),dict(polygon=[[1,1]],inside=False)]:
        broken=deepcopy(data)
        broken["land"]["bands"]["patch"]=[bad]
        save(d/"bad.json",broken)
        assert not get("land",d/"bad.json","--preflight")["ok"]
    print("OK  road-only query, combined bands, stable hand slot, actual pack scale, tint and single edit")


if __name__=="__main__":
    args=argparse.ArgumentParser()
    args.add_argument("--keep",type=Path)
    keep=args.parse_args().keep
    subprocess.run(["moon","build","--target","native","--debug"],cwd=ROOT,check=True)
    with TemporaryDirectory() as temp:
        dest=keep.resolve() if keep else Path(temp)
        if keep:
            dest.mkdir()
        routing(dest)
        frontage(dest)
        defaults(dest)
        bands(dest)
