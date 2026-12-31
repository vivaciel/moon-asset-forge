"""End-to-end offline index checks, including a writer in an unrelated project root."""
import argparse
import json
from pathlib import Path
from shutil import copyfile
import subprocess
import sys
from tempfile import TemporaryDirectory

from atlas import Atlas
from field_test import large_source
from focus import ROOT, read, run, save


def packs_equal(d,left,right):
    """Compare real manifests and prototype bytes one zone at a time."""
    files=instances=0
    for zone in read(d/left/"world.json")["zones"]:
        with TemporaryDirectory() as folder:
            comparisons=[]
            for source in (left,right):
                dest=Path(folder)/source
                data=json.loads(run("world-pack",source+"/world.json",dest,zone["id"],cwd=d))
                comparisons.append({p.relative_to(dest):p.read_bytes() for p in dest.rglob("*.json")})
            assert comparisons[0]==comparisons[1],zone["id"]
            files+=len(comparisons[0])
            instances+=data["instances"]
    return dict(files=files,instances=instances)


def check(d):
    def atlas(*args,error=None):
        p=subprocess.run([sys.executable,ROOT/"scripts/atlas.py",*args],cwd=d,capture_output=True,text=True)
        if error:
            assert p.returncode and error in p.stdout, (args,p.stdout,p.stderr)
            return
        assert p.returncode==0,(args,p.stdout,p.stderr)
        return json.loads(p.stdout)

    def cli(*args):
        return json.loads(run(*args,cwd=d))

    (d/"project").mkdir()
    copyfile(ROOT/"project/cafe.json",d/"project/cafe.json")
    data=cli("land","--example")
    data.update(zones=dict(width=64,depth=32,columns=2,rows=1))
    data["land"]=dict(roads=[dict(id="lane",points=[[4,12],[26,12]]),
                              dict(id="cross",points=[[24,2],[24,24]])])
    data["assets"].append(dict(id="seat",ref="cafe:coralChair@1"))
    data["scene"]=[dict(id="chairs",asset="seat",space="lane",rule="studio/frontage@1"),
                   dict(id="park",asset="pine",slots=[dict(key="one",position=[55,0,11])])]
    target="chairs/mark0/seat"
    data["edits"]=[dict(id=target,asset="cafe:cushion@1",params=dict(color=[10,20,30]))]
    save(d/"plan.json",data)
    save(d/"notes.json",dict(regions=[dict(id="west",purpose="庭院",rect=[0,0,32,32]),
                                     dict(id="east",rect=[32,0,64,32])],
                             batches=dict(chairs=dict(tags=["排椅"],status="review"))))
    atlas("index","plan.json","base","--notes","notes.json")
    assert atlas("overview","base")["status"] is None
    assert atlas("overview","base","--region","west")["details"]["neighbors"]["examples"]==["east"]
    assert atlas("overview","base","--road","lane")["details"]["contacts"]["examples"]==["cross"]
    batch=atlas("overview","base","--batch","chairs")
    assert batch["details"]["regions"]["examples"]==["west"] and batch["details"]["status"]=="review"
    assert batch["sources"]["cafe:cushion@1"]=="forge/rounded-box@1"
    assert batch["refs"]["seat"]=="cafe:coralChair@1" and not batch["read"]["zonesRead"]
    reply=atlas("query","base","--region","west","--name","排椅","--near","6.5","16","0.2","--status","edited")
    assert reply["total"]==1 and reply["read"]["zonesRead"]==1
    for status in ["review","edited","missing"]:
        small=atlas("query","base","--status",status)
        assert small["read"]["zonesRead"]==int(status!="missing")
    assert reply["hits"][0]["editIds"]==[target]
    key=reply["hits"][0]["id"]
    assert atlas("query","base","--under",key,"--offset","1","--limit","1")["total"]>2
    row=atlas("query","base","--id",target)["hits"][0]
    assert row["params"]["color"]==[10,20,30]
    selected=cli(*row["pick"])
    pack=cli("world-pack","base/world.json","pack",selected["zone"])
    cli("try-edit","PICK",'{"color":[50,60,70]}',"trial")
    assert cli("accept","trial",pack["pack"],"kept")["complete"]
    atlas("index","kept/plan.json","tinted")
    after=atlas("diff","base","tinted","--rule","studio/frontage@1")
    assert after["changes"]["colorFields"]["total"]==1 and after["placement"]["moved"]==0
    assert atlas("impact","base","--road","lane")["edits"]["examples"]==[target]
    assert atlas("impact","base","--asset","cafe:cushion@1")["batches"]["examples"]==["chairs"]
    # Local drafts are independently queryable; promotion uses the actual
    # selection, trial, pack and adoption commands for every round.
    save(d/"patch.json",dict(color=[50,60,70]))
    local=atlas("edit","base","one","--id",target,"--params","@patch.json")
    assert local["work"]["globalSamples"]==0 and local["work"]["layoutsRebuilt"]==1
    assert local["read"]["zonesRead"]==1 and local["impact"]["outsideNodes"]==72
    assert read(d/"one/world.json")==read(d/"kept/world.json")
    assert atlas("query","one","--id",target)["hits"][0]["params"]["color"]==[50,60,70]
    assert atlas("overview","one","--batch","chairs")["details"]==batch["details"]
    # Same bytes but a replaced shard must be read and counted, even outside the selection.
    inactive=d/"one/atlas/zone-r0c0"
    replacement=d/"replacement"
    copyfile(inactive,replacement)
    replacement.replace(inactive)
    two=atlas("edit","one","two","--near","55","11","0.1","--params",'{"crownColor":[12,34,56]}')
    assert two["zone"]=="r0c1" and two["rounds"]==2 and two["read"]["shardZones"]==2
    assert atlas("query","two","--status","edited")["total"]==2
    assert atlas("query","base","--status","edited")["total"]==1
    assert not (d/"one/zones/r0c1.json").samefile(d/"two/zones/r0c1.json")
    assert not (d/"base/atlas/zone-r0c1").samefile(d/"one/atlas/zone-r0c1")
    local_diff=atlas("diff","base","two","--local")
    assert local_diff["changes"]==atlas("diff","base","two")["changes"]
    assert local_diff["edits"]["rounds"]==2 and local_diff["edits"]["touched"]["total"]==2
    last=atlas("diff","one","two","--local")
    assert last["edits"]["rounds"]==1 and last["edits"]["touched"]["examples"]==["park/one"]
    atlas("diff","two","one","--local",error="ancestor")
    atlas("diff","one","tinted","--local",error="ancestor")
    atlas("edit","base","sibling","--id",target,"--params",'{"color":[6,7,8]}')
    atlas("diff","sibling","two","--local",error="ancestor")
    atlas("edit","one","restored","--id",target,"--params",'{"color":[10,20,30]}')
    restored=atlas("diff","base","restored","--local")
    assert not restored["changes"] and restored["edits"]["touched"]["examples"]==[target]
    assert restored["edits"]["rounds"]==2 and not restored["edits"]["worldAudit"]
    assert restored["next"]==["verify","restored","FULL"]
    stale=read(d/"restored/atlas/root")
    stale["runtime"]["forge"]="stale"
    save(d/"restored/atlas/root",stale)
    atlas("diff","base","restored","--local",error="runtime")
    promoted=atlas("verify","two","adopted")
    assert promoted["complete"] and promoted["rounds"]==2
    cost=promoted["read"]
    assert cost["zonesRead"]==cost["shardZones"]==cost["templateZones"]==promoted["fullZones"]==2
    assert cost["indexBytes"]==cost["snapshotBytes"]+cost["shardBytes"]+cost["metadataBytes"]
    assert read(d/"adopted/world.json")==read(d/"two/world.json")
    guide=cli("guide","adopted")
    assert not guide["sourceAvailable"] and guide["currentInputAvailable"]
    assert (d/guide["currentInput"]).is_file()
    replay=cli("rebuild",promoted["record"],"base/plan.json","from-zero")
    assert replay["ok"] and read(d/"from-zero/world.json")==read(d/"two/world.json")
    cli("keep",promoted["pick"],"local@1")
    blank=d/"blank"
    (blank/"shelf").mkdir(parents=True)
    copyfile(d/"shelf/local@1.json",blank/"shelf/local@1.json")
    run("place","local@1","-","placed",cwd=blank)
    assert read(blank/"placed/pack.json")["instances"][0]["params"]["crownColor"]==[12,34,56]
    atlas("edit","base","bad","--batch","chairs","--params","@patch.json",error="exactly one")
    atlas("edit","base","base/bad","--id",target,"--params","@patch.json",error="outside")
    atlas("edit","base","one","--id",target,"--params","@patch.json",error="new directory")
    atlas("edit","base","bad","--id","park/one","--params",'{"height":1.32}',error="--full")
    larger=atlas("edit","base","higher","--id","park/one","--params",'{"height":1.32}',"--full")
    assert larger["complete"]
    atlas("edit","base","bad","--id","park/one","--params",'{"height":10000}',"--full",error="error")
    (d/"two/preview/pack.json").write_text("{}")
    atlas("verify","two","bad",error="changed preview")
    atlas("diff","base","two","--local",error="changed preview")
    (d/"one/atlas/zone-r0c1").write_text("{}")
    atlas("edit","one","bad","--id",target,"--params","@patch.json",error="snapshot changed")
    atlas("diff","base","one","--local",error="snapshot changed")
    assert atlas("query","base","--id","park/one")["total"]==1
    assert not (d/"bad").exists()
    print("OK  local child, two zones, original unchanged, promotion, replay, empty project, full fallback and damaged drafts")
    extended=read(d/"plan.json")
    extended["land"]["roads"][0]["points"][1]=[52,12]
    save(d/"long.json",extended)
    diff=atlas("diff","base","long.json","--road","lane","--details","details.json")
    added=diff["forecast"]["addedInBatches"]["total"]
    assert added>4 and diff["forecast"]["missed"]["total"]==0
    assert len(read(d/"details.json")["changes"]["added"])==added
    data["zones"]["columns"]=1
    save(d/"cut.json",data)
    cut=atlas("diff","base","cut.json")
    assert cut["changes"]=={"zoneOnly":dict(total=1,examples=["park/one"])}
    data["land"]["roads"][0]["points"]=[[4,10],[26,10]]
    save(d/"move.json",data)
    moved=atlas("diff","base","move.json","--road","lane")
    assert moved["changes"]["moved"]["total"] and not moved["edits"]["ok"]
    data["scene"][0]["params"]=dict(gaps=[[0,2]])
    save(d/"stale.json",data)
    refusal=atlas("diff","base","stale.json")
    assert not refusal["ok"] and target in refusal["proposedPlan"]["error"]
    save(d/"custom.json",dict(group="asset",required=[target],maxRoots=1,connected=[["lane","cross"]]))
    test=atlas("check","base","--config","custom.json")
    assert test["issues"]==dict(total=1,examples=[dict(level="risk",group="seat",count=test["roots"]-1)])
    assert not atlas("check","base")["issues"]["total"]
    def compare_update(plan,name,*options):
        quick=atlas("update","base",plan,name,*options)
        full=atlas("update","base",plan,name+"-all",*options,"--full")
        assert quick["changes"]==full["changes"] and quick["edits"]==full["edits"]
        assert quick["ok"]==full["ok"] and quick["issues"]==full["issues"]
        assert full["work"]["layoutsReused"]==0
        assert quick["work"]["globalSamples"]==1
        assert quick["afterRead"]["templateZones"]==quick["work"]["planningZones"]
        assert read(d/name/"atlas/manifest")==read(d/(name+"-all")/"atlas/manifest")
        return quick

    shorter=read(d/"plan.json")
    shorter["land"]["roads"][0]["points"][1]=[20,12]
    save(d/"short.json",shorter)
    short=compare_update("short.json","short","--road","lane")
    atlas("diff","base","short","--local",error="ancestor")
    assert short["work"]["layoutsReused"]==1 and short["work"]["layoutsRebuilt"]==1
    assert short["read"]["zonesRead"]==short["afterRead"]["shardZones"]==1
    assert not (d/"short/atlas/zone-r0c1").samefile(d/"base/atlas/zone-r0c1")
    assert atlas("overview","short","--batch","chairs")["details"]["status"]=="review"
    packs_equal(d,"short","short-all")
    same=compare_update("plan.json","same")
    assert same["work"]["layoutsReused"]==2 and same["read"]["zonesRead"]==0
    rezone=compare_update("cut.json","rezone")
    assert rezone["changes"]==cut["changes"]
    drift=compare_update("move.json","drift","--road","lane")
    assert not drift["ok"] and drift["issues"][0]["kind"]=="moved"
    atlas("edit","drift","bad","--id",target,"--params","@patch.json",error="conflicts")
    atlas("update","base","stale.json","bad",error=target)
    # A formerly independent hand-written tree is now on another road.
    indirect=read(d/"plan.json")
    indirect["land"]["roads"][1]["points"]=[[55,2],[55,24]]
    save(d/"indirect.json",indirect)
    unexpected=compare_update("indirect.json","indirect","--road","cross")
    assert set(unexpected["forecast"]["missed"]["examples"])=={"park/one","chairs/mark6"}
    assert unexpected["changes"]["removed"]["examples"]==["park/one"]
    # Multiple batches on the same algorithm.
    shared=read(d/"plan.json")
    shared["scene"].append(dict(id="more",asset="pine",space="cross",rule="studio/frontage@1"))
    save(d/"shared.json",shared)
    atlas("index","shared.json","shared")
    shared["scene"][0]["params"]=dict(gaps=[[5,8]])
    shared["scene"][-1]["params"]=dict(gaps=[[5,8]])
    save(d/"gaps.json",shared)
    check=atlas("update","shared","gaps.json","revised","--rule","studio/frontage@1")
    assert check["changes"] and not check["forecast"]["missed"]["total"]
    assert atlas("impact","shared","--rule","studio/frontage@1")["batches"]["total"]==2
    # An unrelated live project change must not redirect a frozen edit.
    library=read(d/"project/cafe.json")
    chair=next(r for r in library["assets"] if r["id"]=="coralChair")
    seat=next(r for r in chair["children"] if r["id"]=="seat")
    seat["override"]["color"]=[43,21,77]
    save(d/"project/cafe.json",library)
    frozen=atlas("edit","base","old","--id",target,"--params","@patch.json")
    assert frozen["impact"]["changed"]["total"]==1
    assert read(d/"old/plan.json")==read(d/"one/plan.json")
    refreshed=compare_update("plan.json","refresh")
    assert refreshed["work"]["layoutsReused"]==0 and refreshed["changes"]["colorFields"]["total"]
    copyfile(ROOT/"project/cafe.json",d/"project/cafe.json")
    save(d/"list.json",["r0c0","r0c0"])
    run("world","base/world.json","bad","--zones","list.json",error="unique",cwd=d)
    assert not (d/"bad").exists()
    guard=read(d/"same/atlas/root")
    guard["runtime"]["forge"]="previous"
    save(d/"same/atlas/root",guard)
    atlas("update","same","plan.json","bad",error="runtime")
    del guard["runtime"]
    save(d/"same/atlas/root",guard)
    atlas("edit","same","bad","--id",target,"--params","@patch.json",error="old index")
    assert atlas("query","same","--id",target)["total"]==1
    (d/"refresh/zones/r0c1.json").unlink()
    atlas("update","refresh","plan.json","bad",error="r0c1")
    print("OK  update vs full, indirect loss, shared rule, pure rezone, stale edit, frozen project and runtime guards")
    (d/"base/atlas/zone-r0c1").write_text("{}")
    assert atlas("query","base","--id",target)["total"]==1
    atlas("query","base","--id","park/one",error="changed index")
    atlas("index","plan.json","base",error="new directory")
    print("OK  notes, roads, adjacency, nested edit, actual pack, color only, rule and asset, seam, drift, lost edit, custom checks, corruption")

    layers=cli("world-plan","--grid-example")
    layers["land"]=dict(protect=["lights/mark0"])
    layers["moves"]=[dict(id="lights/mark1",offset=[0,0,0.1])]
    layers["edits"]=[dict(id="edges/mark1",asset="stone",params=dict(color=[1,2,3]))]
    layers["spaces"].extend([dict(id="west",width=3,depth=2,scale=2),
                             dict(id="east",width=4,depth=6,position=[6,0,4],yaw=90),
                             dict(id="diagonal",width=2,depth=2,yaw=45)])
    save(d/"layers.json",layers)
    atlas("index","layers.json","layers")
    for status,expected in [("edited",{"edges/mark1"}),("protected",{"lights/mark0","edges/mark0"}),
                            ("corrected",{"lights/mark1","edges/mark1"})]:
        r=atlas("query","layers","--status",status)
        assert r["read"]["zonesRead"]==1 and {h["id"] for h in r["hits"]}==expected
    places=atlas("overview","layers","--region","--limit","1")
    assert not places["read"]["zonesRead"] and places["regions"]["nextOffset"]==1
    assert places["regions"]["total"]==2 and places["regions"]["hits"][0]["id"]=="west"
    west=atlas("overview","layers","--region","west")
    assert west["roots"]==atlas(*west["next"])["total"]==4
    assert west["edits"]==1 and west["protectedRoots"]==2 and west["read"]["zonesRead"]==2
    assert west["sharedBatches"]["examples"]==["edges","lights"]
    edge=west["batches"]["hits"][0]
    assert edge["outsideRoots"]==2 and edge["follow"]=="lights" and edge["override"]=="scene[1].override"
    assert edge["assets"]["examples"]==[dict(id="stone",roots=2)]
    atlas("edit","layers","painted","--region","west","--id","lights/mark1","--params",'{"color":[131,100,150]}')
    edited=atlas("overview","painted","--region","west","--offset","1")
    assert edited["edits"]==2 and edited["batches"]["hits"][0]["id"]=="lights"
    assert atlas("overview","painted","--region","east")["edits"]==0
    save(d/"places.json",dict(regions=[dict(id="west",rect=[0,0,3,4]),dict(id="harbor",space="east",style="白墙")]))
    update=atlas("update","layers","layers.json","named","--notes","places.json")
    assert update["work"]["layoutsRebuilt"]==0
    assert atlas("overview","named","--region","west")["roots"]==2
    harbor=atlas("overview","named","--region","harbor")
    assert harbor["details"]["style"]=="白墙" and harbor["details"]["rect"]["examples"]==[6,0,12,4]
    assert atlas("overview","named","--region")["regions"]["total"]==2
    atlas("overview","named","--region","east",error="unknown region")
    atlas("overview","named","--region","--limit","101",error="limit")
    for key in ("road","diagonal","missing"):
        save(d/"invalid.json",dict(regions=[dict(id="bad",space=key)]))
        atlas("index","layers.json","bad","--notes","invalid.json",error="axis-aligned")
    print("OK  named rectangular spaces, annotations, paging, shared batches, followers and live draft counts")
    # Start from the public search output. Two art districts share one load
    # zone, so a zone-level diff alone could miss damage to the other style.
    cli("search","街区规划","--out","city.json")
    save(d/"styles.json",dict(regions=[dict(id="旧街",purpose="住宅",style="暖色低层楼")]))
    city=atlas("index","city.json","city","--notes","styles.json")
    assert city["zones"]==1 and city["roots"]==20
    old=atlas("overview","city","--region","旧街")
    assert old["details"]["style"]=="暖色低层楼" and old["roots"]==16
    target=old["batches"]["hits"][0]
    assert target["id"]=="街屋" and target["space"]=="旧街" and not target["outsideRoots"]
    revised=read(d/"city.json")
    batch=next(b for b in revised["scene"] if b["id"]==target["id"])
    batch.setdefault("override",{})["color"]=[154,112,84]
    save(d/"new-city.json",revised)
    update=atlas("update","city","new-city.json","new-city","--batch",target["id"])
    assert update["ok"] and not update["forecast"]["missed"]["total"]
    diff=atlas("diff","city","new-city","--batch",target["id"])
    assert not diff["placement"]["changed"] and diff["changes"]["colorFields"]["total"]==16
    river=list(Atlas(d/"city").query(region="江湾"))
    assert len(river)==4 and river==list(Atlas(d/"new-city").query(region="江湾"))
    print("OK  search to district style change, 16 updated facades, 4 untouched waterfront roots")
    data=large_source()
    data["land"]=dict(terrain="hills",step=4,blocks=[[500,240,524,272]],gap=.4,
                      roads=[dict(id="westEast",points=[[6,258],[1018,258]],width=6)])
    save(d/"large.json",data)
    stats=atlas("index","large.json","large")
    overview=atlas("overview","large")
    info=atlas("query","large","--near","530","270","8","--limit","1")
    exact=atlas("query","large","--id",info["hits"][0]["id"])
    assert stats["zones"]==128 and stats["roots"]==23967 and overview["read"]["indexBytes"]<1000
    assert info["read"]["zonesRead"]==exact["read"]["zonesRead"]==1
    all_rows=atlas("query","large","--limit","1")
    assert all_rows["total"]==23967 and all_rows["read"]["zonesRead"]==128
    assert info["read"]["indexBytes"]*50<all_rows["read"]["indexBytes"]
    index=Atlas(d/"large")
    assert sum(r["world"]["scale"]>0 for r in index.query(near=(530,270,8)))==info["total"]
    metrics=dict(index=stats,overview=overview,near=info,exact=exact,full=all_rows)
    first=atlas("edit","large","draft","--id",info["hits"][0]["id"],"--params",'{"crownColor":[12,31,62]}')
    assert first["work"]["layoutsReused"]==127 and first["read"]["zonesRead"]==1
    assert first["read"]["indexBytes"]*20<all_rows["read"]["indexBytes"]
    metrics["edit"]=first
    local=atlas("diff","large","draft","--local")
    assert local["read"]["zonesRead"]==local["afterRead"]["zonesRead"]==1
    assert local["changes"]["colorFields"]["total"]==1 and local["work"]["globalSamples"]==0
    metrics["localDiff"]=local
    data["land"]["roads"][0]["points"]=[[6,238],[1018,238]]
    save(d/"shift.json",data)
    quick=atlas("update","large","shift.json","shifted","--road","westEast")
    full=atlas("update","large","shift.json","shifted-all","--road","westEast","--full")
    assert quick["changes"]==full["changes"] and quick["forecast"]==full["forecast"]
    assert quick["forecast"]["missed"]["total"]>1000
    assert quick["work"]["layoutsReused"]==96 and quick["read"]["zonesRead"]==32
    assert read(d/"shifted/atlas/manifest")==read(d/"shifted-all/atlas/manifest")
    metrics.update(update=quick,reference=full,packs=packs_equal(d,"shifted","shifted-all"))
    save(d/"cost.json",metrics)
    print("OK  road shift, 128 zones, identical packs:",metrics["packs"])
    print("OK  overview, near, full read bytes:",*[metrics[k]["read"]["indexBytes"] for k in ("overview","near","full")])


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--keep",type=Path)
    keep=p.parse_args().keep
    subprocess.run(["moon","build","--target","native","--debug"],cwd=ROOT,check=True)
    with TemporaryDirectory() as t:
        d=keep.resolve() if keep else Path(t)
        if keep:
            d.mkdir()
        check(d)
