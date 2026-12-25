"""Check exported surfaces and assembled solids without using the SDK."""
import argparse
from copy import deepcopy
from itertools import combinations
import json
from math import dist
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, obj, read, rows, run, save


def mean(points):
    return [sum(v)/len(points) for v in zip(*points)]


def geometry(d,call):
    assert {"courtyard:pine@1","vegetation:pine@1"} <= {
        h["id"] for h in json.loads(run("search","松树"))["hits"]}
    card=next(h for h in call("search","枝条")["hits"] if h["kind"]=="technique")
    data=call(*card["next"])
    save(d/"sample.json",data)
    assert call("check","sample.json")["triangles"]==92
    # A raised rib mounted at an explicit non-uniform station. The actual
    # bottom of its OBJ must meet the middle of a top edge of the ring.
    levels=[dict(at=t,profile="main") for t in (0,.13,.4,.79,1)]
    data["assets"][0]["params"]["stations"]=levels
    data["scene"][0].update(yaw=31,pitch=11,scale=1.3,position=[1,2,3])
    data["scene"][2].update(lift=-.2,offset=[0,.05,0])
    save(d/"rib.json",data)
    call("build","rib.json","rib")
    points,_=obj(d/"rib")
    spine=[r[:3] for r in points[:-16]]
    base=mean([r[:3] for r in points[-16:-12]])
    assert min(dist(mean(pair),base) for pair in combinations(spine,2) if abs(dist(*pair)-.26)<1e-8)<1e-8
    frames=call("frames","rib.json","spine","0","0.4","0.9","1")["frames"]
    assert dist(base,call("find","rib.json","--id","fin")["worldPosition"])<1e-8
    # Remove only the vertical lift. It must be independent of the slope.
    flat=deepcopy(data)
    flat["scene"][2].pop("lift")
    save(d/"flat.json",flat)
    above=call("find","flat.json","--id","post")["worldPosition"]
    post=mean([r[:3] for r in points[-8:-4]])
    assert dist([post[0],post[1]+.26,post[2]],above)<1e-8
    assert frames[0]["local"]["position"]==rows(read(d/"rib/layout.json"))["spine"]["sockets"]["start"]["position"]
    # A vertical support with a triangular loft. Reverse sibling order,
    # use a scaled and rotated parent, then compare the end ring to the cap.
    support=deepcopy(data)
    support["assets"][0]["params"]=dict(path=[[0,0,0],[0,1,0],[0,3,0]],up=[0,0,1],
        profiles=dict(main=[[-.1,-.05],[.1,-.05],[0,.1]]),steps=3)
    support["assets"].append(dict(id="group",size=[4,6,4],children=[
        dict(id="cap",mount="pole",at=1,asset="tip"),
        dict(id="pole",asset="curve",position=[0,.3,0],scale=1.1)]))
    support["scene"]=[dict(id="rig",asset="group",position=[4,2,3],scale=1.4,yaw=61,pitch=13)]
    save(d/"support.json",support)
    call("build","support.json","support")
    points,_=obj(d/"support")
    cap=mean([r[:3] for r in points[-8:-4]])
    assert dist(cap,mean([r[:3] for r in points[3:6]]))<1e-8
    middle,end=call("frames","support.json","rig/pole","0.25","1")["frames"]
    assert dist(cap,end["world"]["position"])<1e-8
    assert abs(middle["local"]["position"][1]-.75)<1e-8
    # An external policy can consume the frame as an ordinary slot.
    placement=dict(middle["world"],key="external")
    support["scene"].append(dict(id="custom",asset="tip",slots=[placement]))
    save(d/"external.json",support)
    assert dist(call("find","external.json","--id","custom/external")["worldPosition"],placement["position"])<1e-8
    for field,value in [("mount","absent"),("at",1.3),("orient","east"),("offset",[1]),("lift","x"),("position",[1,2,3])]:
        invalid=deepcopy(data)
        invalid["scene"][1][field]=value
        save(d/"bad.json",invalid)
        run("check","bad.json",cwd=d,error=field)
    run("frames","sample.json","fin","0.1",cwd=d,error="provider")
    run("frames","sample.json","spine",*(["0"]*2049),cwd=d,error="2048")
    for path,error in [([[0,0,0],[0,0,0]],"segment"),([[0,0,i] for i in range(18)],"budget")]:
        bad=deepcopy(data)
        bad["assets"][0]["params"]=dict(path=path,steps=256)
        save(d/"bad.json",bad)
        run("check","bad.json",cwd=d,error=error)
    print("OK  asymmetric cubic rib and upright cap meet real OBJ, nested transforms, custom slots and guards")


def adoption(d,call):
    data=call("mount","--example")
    data["assets"][1]=dict(id="tip",source="forge/rounded-box@1",
        params=dict(width=.21,height=.42,depth=.16,bevel=.04,segments=2,color=[12,44,155]))
    data["assets"].append(dict(id="unit",size=[.3,.48,.3],children=[dict(id="cap",asset="tip")]))
    children=data["scene"]
    children[0]["position"]=[0,1,0]
    for child in children[1:]:
        child.update(asset="unit",offset=[0,.05,0])
    data["assets"].append(dict(id="bar",size=[6,6,6],children=children))
    data["scene"]=[dict(id="rig",asset="bar",yaw=20,scale=1.1),
                   dict(id="spare",asset="tip",position=[3,0,2])]
    save(d/"assembly.json",data)
    target="rig/fin/cap"
    call("locate","assembly.json","--id",target,"--save","pick")
    base=call("pack","assembly.json","base")
    def accept(pick,pack,patch,name):
        report=call("try-edit",pick,json.dumps(patch),name+"-work")
        assert report["changed"]==1
        r=call("accept",name+"-work",pack,name)
        assert r["complete"] and r["changed"]==1
        return r
    color=[215,34,51]
    one=accept("pick",base["pack"],dict(color=color),"one")
    two=accept(one["pick"],one["pack"],dict(segments=5),"two")
    assert read(d/"two/result.json")["assets"]==data["assets"]
    old=rows(read(d/base["pack"]))
    prior=rows(read(d/two["pack"]))
    assert all(old[k]==v for k,v in prior.items() if k!=target)
    assert len({old[target]["mesh"],rows(read(d/one["pack"]))[target]["mesh"],prior[target]["mesh"]})==3
    changed=deepcopy(data)
    curve=changed["assets"][0]["params"]
    curve.update(steps=17,path=[[0,0,0],[.3,.8,1],[1,.7,2],[1.2,.3,3]])
    siblings=changed["assets"][-1]["children"]
    siblings.reverse()
    siblings.insert(0,dict(id="new",mount="spine",at=.19,asset="unit"))
    save(d/"regen.json",changed)
    record=two["record"]
    assert not call("rebuild",record,"regen.json","strict")["ok"]
    new=call("rebuild",record,"regen.json","live","--follow-mount")
    assert new["complete"] and new["verifiedFields"]==2 and new["mountTargets"]==1
    after=read(d/new["pack"])
    nodes=rows(after)
    shape=after["meshes"][nodes[target]["mesh"]]
    assert (d/"live"/shape).read_bytes()==(d/"two"/shape).read_bytes()
    assert nodes["spare"]==old["spare"] and nodes["rig/post/cap"]==old["rig/post/cap"]
    assert nodes["rig/fin"]["position"]!=old["rig/fin"]["position"]
    at=call("frames",new["copy"],"rig/spine","0.4")["frames"][0]
    assert abs(dist(call("find",new["copy"],"--id",target)["worldPosition"],at["world"]["position"])-.055)<1e-8
    assert call("rebuild",new["record"],"regen.json","again")["complete"]
    three=accept(new["pick"],new["pack"],dict(color=[91,14,163]),"three")
    assert call("rebuild",three["record"],"regen.json","third")["complete"]
    call("build",new["copy"],"real")
    cases={}
    def variant(name):
        v=deepcopy(data)
        cases[name]=v
        return v["assets"][-1]["children"]
    swap=variant("wrong")
    swap.append(dict(swap[0],id="alias"))
    swap[1]["mount"]="alias"
    variant("gone").pop(1)
    variant("detached")[1]=dict(id="fin",asset="unit")
    variant("otherFraction")[1]["at"]=.42
    variant("editedOwner")[1]["lift"]=.08
    variant("type")
    cases["type"]["assets"][1]=dict(id="tip",source="forge/block@1",params=dict(size=[.21,.42,.16]))
    variant("conflict")
    cases["conflict"]["edits"]=[dict(id=target,asset="tip",params=dict(color=[10,20,90]))]
    for key,v in cases.items():
        save(d/"bad.json",v)
        for label,flags in [("strict",[]),("follow",["--follow-mount"])]:
            report=call("rebuild",record,"bad.json",key+"-"+label,*flags)
            assert not report["ok"] and report["issues"][0]["id"]==target,(key,report)
        if key=="wrong":
            run("reapply",two["copy"],"bad.json","invalid.json",cwd=d,error=target)
    save(d/"bad.json",dict(data,scene=data["scene"]*2))
    run("check","bad.json",cwd=d,error="duplicate")
    assert read(d/"assembly.json")==data
    print("OK  nested name, two edits, follow, third adoption, geometry retained, unrelated stable, 14 strict and explicit conflicts")


def verify(d):
    def call(*args):
        return json.loads(run(*args,cwd=d))
    geometry(d,call)
    adoption(d,call)


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--keep",type=Path)
    keep=p.parse_args().keep
    subprocess.run(["moon","build","--target","native","--debug"],cwd=ROOT,check=True)
    with TemporaryDirectory() as t:
        d=keep.resolve() if keep else Path(t)
        if keep:
            d.mkdir()
        verify(d)
