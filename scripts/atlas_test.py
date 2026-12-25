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
    (d/"one/atlas/zone-r0c1").write_text("{}")
    atlas("edit","one","bad","--id",target,"--params","@patch.json",error="snapshot changed")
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
    (d/"base/atlas/zone-r0c1").write_text("{}")
    assert atlas("query","base","--id",target)["total"]==1
    atlas("query","base","--id","park/one",error="changed index")
    atlas("index","plan.json","base",error="new directory")
    print("OK  notes, roads, adjacency, nested edit, actual pack, color only, rule and asset, seam, drift, lost edit, custom checks, corruption")

    layers=cli("world-plan","--grid-example")
    layers["land"]=dict(protect=["lights/mark0"])
    layers["moves"]=[dict(id="lights/mark1",offset=[0,0,0.1])]
    layers["edits"]=[dict(id="edges/mark1",asset="stone",params=dict(color=[1,2,3]))]
    save(d/"layers.json",layers)
    atlas("index","layers.json","layers")
    for status,expected in [("edited",{"edges/mark1"}),("protected",{"lights/mark0","edges/mark0"}),
                            ("corrected",{"lights/mark1","edges/mark1"})]:
        r=atlas("query","layers","--status",status)
        assert r["read"]["zonesRead"]==1 and {h["id"] for h in r["hits"]}==expected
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
    save(d/"cost.json",metrics)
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
