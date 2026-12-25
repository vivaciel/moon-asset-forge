"""Check exported surfaces and assembled solids without using the SDK."""
import argparse
from copy import deepcopy
from itertools import combinations
import json
from math import dist
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import CLI, ROOT, obj, read, rows, run, save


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


def handoff(d,call):
    from shutil import copyfile
    from time import perf_counter
    import shlex
    for word in ["挂件","悬挂"]:
        hit=call("search",word)["hits"][0]
        assert hit["kind"]=="technique"
    card=call(*hit["help"])
    assert card==call("mount","--help") and "search" in call("method","--help")["find"]
    def execute(line):
        for text in line.split(" && "):
            args=shlex.split(text)
            assert args.pop(0)=="forge"
            if ">" in args:
                save(d/args[-1],call(*args[:-2]))
            else:
                call(*args)
    for k in ["start","save","adjust","edit"]:
        execute(card[k])
    save(d/"next.json",read(d/"b/result.json"))
    execute(card["follow"])
    assert read(d/"final/result.json")["edits"][0]["params"]["color"]==[170,50,20]
    call("method-save","final/result.json","accent@1")
    call("method-use","accent@1","accent",'{"scene":{"post":{"override":{"color":[4,5,6]}}}}')
    assert call("find","accent/result.json","--id","post")["params"]["color"]==[4,5,6]
    assert call("find","accent/result.json","--id","fin")["params"]["color"]==[170,50,20]
    (d/"project").mkdir()
    copyfile(ROOT/"project/cafe.json",d/"project/cafe.json")
    src=read(d/"a.json")
    src["assets"][1]=dict(id="tip",ref="cafe:coralChair@1")
    src["edits"]=[dict(id="fin/seat",asset="cafe:cushion@1",params=dict(color=[34,55,70]))]
    save(d/"source.json",src)
    call("pack","source.json","original")
    name="joint@2"
    result=call("method-save","source.json",name,"--about",'{"purpose":"沿线装配","tags":["曲面支点"]}')
    blank=d/"blank"
    (blank/"methods").mkdir(parents=True)
    file=blank/result["file"]
    copyfile(d/result["file"],file)
    payload=file.read_bytes()
    run("method-save","source.json",name,cwd=d,error="already exists")
    run("method-save","source.json","test@2","--freeze",cwd=d,error="world plan")
    run("check",d/"source.json",cwd=blank,error="cafe:coralChair")
    cost=[]
    def get(*args):
        start=perf_counter()
        raw=run(*args,cwd=blank)
        cost.append((args[0],len(raw.encode()),round((perf_counter()-start)*1000,2)))
        return json.loads(raw)
    proc=subprocess.run([CLI,"list","曲面支点"],cwd=blank,capture_output=True,check=True)
    assert not proc.stdout
    if Path("/dev/stderr").exists():
        assert b"search" in proc.stderr
    hit=get("search","曲面支点")["hits"][0]
    info=get(*hit["next"])
    assert hit["mode"]==info["mode"]=="construction" and not info["missingCode"]
    # Get a named input from the short result, without reading the recipe.
    asset=info["sweeps"][0]
    patch=dict(assets={asset:dict(params=dict(path=[[0,0,0],[0,1,2],[2,1,3]],bezier=False,
        profiles=dict(main=[[-.1,-.05],[.1,-.05],[0,.1]])))})
    delta=json.dumps(patch,separators=(",",":"))
    use=info["next"][:2]
    copy=get(*use,"changed",delta)
    print("OK  empty project (command, stdout bytes, ms)",cost,"patch bytes",len(delta.encode()))
    assert copy["orientation"]==["mount"]
    get(*copy["build"])
    assert obj(blank/"NEW")[0]
    target="fin/seat"
    pick=get("locate",copy["copy"],"--id",target,"--save","selected")
    assert pick["hits"][0]["params"]["color"]==[34,55,70]
    assert get("try-edit","selected",'{"color":[11,22,33]}',"work")["changed"]==1
    assert get("accept","work",copy["pack"],"adopted")["complete"]
    assert get("method",name,"--deps")["refs"]["tip"]=="cafe:coralChair@1"
    assert get("method",name,"--inputs")["sweeps"]==[asset]
    assert get(*use,"default")["instances"]>20
    assert read(d/"original/pack.json")==read(blank/"default/pack.json")
    get(*use,"more",json.dumps(info["patch"]))
    new=dict(assets=dict(tip=dict(source="forge/block@1",params=dict(size=[.3,.3,.3]))))
    for bad,err in [(new,target),(dict(scene=dict(fin=dict(at=.3))),target),
                    (dict(assets=dict(none={})), "unknown assets selector")]:
        run(*use,"unsafe",json.dumps(bad),cwd=blank,error=err)
    save(blank/"switch.json",dict(new,edits=[]))
    get(*use,"swap","@switch.json")
    assert get("find","swap/result.json","--id","fin")["source"]=="forge/block@1"
    assert payload==file.read_bytes()
    run("method-use","joint@3","unsafe",cwd=blank,error="missing method version")
    damaged=read(file)
    damaged["dependencies"]["code"].clear()
    save(blank/"methods/joint@2.json",damaged)
    run(*use,"unsafe",cwd=blank,error="dependency changed")
    assert not (blank/"unsafe").exists()
    file.write_bytes(payload)
    print("OK  short card, independent pack, new section + path, child edit, explicit replacement and dependency guards")


def alignment(d,call):
    # One build, no probing and subtracting the automatic bottom anchor.
    raw=read(d/"rib.json")
    host=raw["scene"][0]
    host["align"]="start"
    path=raw["assets"][0]["params"]["path"]
    path[:]=[[p[0]-7,p[1]+4,p[2]+11] for p in path]
    save(d/"aligned.json",raw)
    call("build","aligned.json","aligned")
    points,faces=obj(d/"aligned")
    old,prior=obj(d/"rib")
    start=mean([v[:3] for v in points[:4]])
    assert dist(host["position"],start)<1e-9 and prior==faces
    delta=[x-y for x,y in zip(points[0][:3],old[0][:3])]
    assert len(points)==len(old)
    assert all(dist(a[:3],[x+y for x,y in zip(b,delta)])<1e-8 for a,b in zip(points,old))
    host.update(yaw=0,pitch=0,scale=1,position=path[0])
    save(d/"authored.json",raw)
    call("build","authored.json","authored")
    points,_=obj(d/"authored")
    assert dist(path[0],mean([v[:3] for v in points[:4]]))<1e-8
    assert dist(path[-1],mean([v[:3] for v in points[4:8]]))<1e-8
    group=read(d/"support.json")
    pole=group["assets"][-1]["children"][1]
    pole.update(align="start",position=[.4,.8,.2])
    group["assets"][-1]["anchor"]=[.4,.8,.2]
    save(d/"align-parent.json",group)
    call("build","align-parent.json","group")
    points,_=obj(d/"group")
    assert dist(mean([v[:3] for v in points[:3]]),[4,2,3])<1e-8
    pole.update(position=[.4,.8,4])
    save(d/"bad.json",group)
    run("check","bad.json",cwd=d,error="aligned guide exceeds")
    for change,err in [(dict(align="end"),"align"),(dict(asset="tip"),"provider")]:
        bad=deepcopy(raw)
        bad["scene"][0].update(change)
        save(d/"bad.json",bad)
        run("check","bad.json",cwd=d,error=err)
    call("locate","authored.json","--id","fin","--save","aligned-pick")
    call("pack","authored.json","raw")
    call("try-edit","aligned-pick",'{"color":[11,22,33]}',"aligned-edit")
    record=call("accept","aligned-edit","raw/pack.json","aligned-final")["record"]
    path[-1][0]+=1
    save(d/"revised.json",raw)
    assert call("rebuild",record,"revised.json","aligned-live","--follow-mount")["complete"]
    host["position"]=[-6,4,11]
    save(d/"moved.json",raw)
    assert not call("rebuild",record,"moved.json","moved","--follow-mount")["ok"]
    print("OK  one-build start, transformed hosts, unchanged relative geometry, group anchor, bounds and replay")


def top_pin(d,call):
    sample=call("mount","--example")
    sample["assets"][1]["params"]["size"]=[.12,.30,.12]
    sample["scene"][0].update(align="start",position=[0,1,-1.7],scale=1.2,yaw=15,pitch=6)
    for child in sample["scene"][1:]:
        child.update(pin="top",lift=.03,offset=[.04,-.08,.02],scale=.8)
    sample["scene"][1].update(pitch=37,yaw=-19)
    save(d/"hung.json",sample)
    # An unpinned sibling with the same controls gives the target, including
    # offset, lift and parent transforms. Check the actual OBJ cap centre.
    anchor=deepcopy(sample)
    for c in anchor["scene"][1:]:
        c.pop("pin")
    save(d/"unpin.json",anchor)
    call("build","unpin.json","unpin")
    points,_=obj(d/"unpin")
    targets=[mean([v[:3] for v in points[i:i+4]]) for i in (-16,-8)]
    call("method-save","hung.json","suspended@1")
    call("method-use","suspended@1","short",'{"assets":{"tip":{"params":{"size":[0.12,0.16,0.12]}}}}')
    assert read(d/"short/result.json")["scene"]==sample["scene"]
    for source,name,height in [("hung.json","tall",.30),("short/result.json","small",.16)]:
        call("build",source,name)
        points,_=obj(d/name)
        for i,goal in zip((-16,-8),targets):
            part=points[i:][:8]
            low,high=[mean([v[:3] for v in part[j:j+4]]) for j in (0,4)]
            assert dist(goal,high)<1e-8 and abs(dist(low,high)-height*.8*1.2)<1e-8
    a,b=[rows(read(d/n/"layout.json")) for n in ("tall","small")]
    assert all(b[k]==v for k,v in a.items() if k not in ("fin","post"))
    # A nonzero native anchor is consumed once, by the assembly itself.
    nested=deepcopy(sample)
    nested["assets"].append(dict(id="hanger",size=[.12,.3,.12],anchor=[.1,.2,.3],
        children=[dict(id="detail",asset="tip",position=[.1,.2,.3])]))
    nested["scene"][1]["asset"]="hanger"
    nested["assets"].append(dict(id="group",size=[12,6,12],children=nested["scene"]))
    nested["scene"]=[dict(id="frame",asset="group",position=[2,3,4],pitch=27,yaw=19,scale=1.4)]
    save(d/"nested.json",nested)
    call("build","nested.json","nested")
    points,_=obj(d/"nested")
    cap=mean([v[:3] for v in points[-12:-8]])
    nested["assets"][-1]["children"][1].pop("pin")
    save(d/"loose.json",nested)
    assert dist(cap,call("find","loose.json","--id","frame/fin")["worldPosition"])<1e-8
    # The bottom would fall through the floor, even though the attachment fits.
    group=nested["assets"][-1]
    group["children"]=[dict(id="bar",asset="curve",align="start",position=[0,.1,0]),
                       dict(id="item",asset="tip",mount="bar",at=0,pin="top")]
    save(d/"low.json",nested)
    run("check","low.json",cwd=d,error="mounted component exceeds group size")
    group["children"][1].pop("pin")
    save(d/"loose.json",nested)
    call("check","loose.json")
    # Circular generator uses the instance's measured height after edits.
    rod=deepcopy(sample)
    rod["assets"][1]=dict(id="tip",source="forge/lathe@1.0.0",params=dict(radius=.03,height=.3))
    rod["edits"]=[dict(id="post",asset="tip",params=dict(height=.16))]
    save(d/"rod.json",rod)
    tip=call("find","rod.json","--id","post")
    assert abs(dist(tip["worldPosition"],targets[1])-.16*.8*1.2)<1e-8
    for bad,err in [("bottom","pin"),(False,"pin"),("top","cylinder height")]:
        doc=deepcopy(sample)
        doc["scene"][1]["pin"]=bad
        if bad=="top":
            doc["assets"][1]=dict(id="tip",external="test/pole",version="1",radius=.1)
        save(d/"bad.json",doc)
        run("check","bad.json",cwd=d,error=err)
    # A manually matched anchor has the same coordinates but different intent.
    assert call("find","hung.json","--id","post")["mount"]["pin"]=="top"
    proxy=dict(sample,assets=sample["assets"]+[dict(sample["assets"][1],id="other")])
    save(d/"bad.json",dict(proxy,refine=[dict(id="post",asset="tip",use="other")]))
    run("check","bad.json",cwd=d,error="cannot be combined with refine")
    call("pack","hung.json","tall")
    call("locate","hung.json","--id","post","--save","pinpick")
    call("try-edit","pinpick",'{"color":[13,31,72]}',"pinwork")
    record=call("accept","pinwork","tall/pack.json","pinfinal")["record"]
    assert call("rebuild",record,"hung.json","identical-pin")["complete"]
    changed=deepcopy(sample)
    changed["scene"][2].pop("pin")
    changed["scene"][2]["lift"]-=.3*.8
    save(d/"manual.json",changed)
    def pos(file):
        return call("find",file,"--id","post")["worldPosition"]
    assert dist(pos("manual.json"),pos("hung.json"))<1e-8
    for mode,flags in [("strict",[]),("follow",["--follow-mount"])]:
        issue=call("rebuild",record,"manual.json","repin-"+mode,*flags)
        assert not issue["ok"] and issue["issues"][0]["id"]=="post"
    sample["assets"][0]["params"]["steps"]=19
    save(d/"newpath.json",sample)
    assert call("rebuild",record,"newpath.json","hanglive","--follow-mount")["complete"]
    print("OK  pin top at 0.30 and 0.16 m, rolled path, nested anchor, edited cylinder, bounds and same-pose rebinding")


def verify(d):
    def call(*args):
        return json.loads(run(*args,cwd=d))
    geometry(d,call)
    alignment(d,call)
    top_pin(d,call)
    adoption(d,call)
    folder=d/"author"
    folder.mkdir()
    handoff(folder,lambda *args: json.loads(run(*args,cwd=folder)))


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
