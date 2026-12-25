"""Carry a checked layout method and nested asset definitions into an empty project."""
import json
from pathlib import Path
from shutil import copyfile
from tempfile import TemporaryDirectory
import subprocess

from focus import ROOT, read, run, save
from land_test import live


def test(d):
    origin,blank=d/"from",d/"empty"
    (origin/"project").mkdir(parents=True)
    (blank/"methods").mkdir(parents=True)
    copyfile(ROOT/"project/cafe.json",origin/"project/cafe.json")
    data=json.loads(run("land","--example"))
    data.update(zones=dict(width=64,depth=32,columns=2,rows=1))
    data["land"]=dict(roads=[dict(id="route",points=[[4,12],[25,12]])])
    data["assets"].append(dict(id="seat",ref="cafe:coralChair@1"))
    data["scene"]=[dict(id="chairs",asset="seat",space="route",rule="studio/frontage@1"),
                   dict(id="trees",asset="pine",space="route",rule="studio/frontage@1",params=dict(side="left"))]
    target="chairs/mark0/seat"
    data["edits"]=[dict(id=target,asset="cafe:cushion@1",params=dict(color=[10,70,100]))]
    save(origin/"plan.json",data)
    def get(*args,cwd=blank):
        return json.loads(run(*args,cwd=cwd))
    run("world-plan",origin/"plan.json","naked",cwd=blank,error="cafe:coralChair@1")
    for number,extra in ((1,[]),(2,["--freeze"])):
        key=f"lane@{number}"
        result=get("method-save","plan.json",key,"--about",'{"purpose":"林间入口排布","tags":["路边双排"]}',*extra,cwd=origin)
        copyfile(origin/result["file"],blank/result["file"])
        run("method-save","plan.json",key,cwd=origin,error="already exists")
    assert get("guide")["methods"]==2
    hits=get("search","路边双排")["hits"]
    assert len(hits)==2 and get(*hits[0]["next"])["mode"]=="live"
    assert get("method","lane@2")["mode"]=="slots"
    assert get("method","lane@1","--batch","chairs")["asset"]=="seat"
    assert not any("ref" in a for a in get("method","lane@1","--plan")["assets"])
    original=(blank/"methods/lane@1.json").read_bytes()
    report=get("method-use","lane@1","live")
    assert report["audit"]["ok"]
    get("method-use","lane@2","static")
    old=live(blank/"live")
    assert all(dict(r,rule=old[k]["rule"])==old[k] for k,r in live(blank/"static").items())
    save(blank/"bend.json",dict(roads=dict(route=dict(points=[[4,12],[25,12],[40,21],[58,21]]))))
    for key,name in (("lane@1","bend"),("lane@2","frozen")):
        get("method-use",key,name,"@bend.json")
    assert len(live(blank/"bend"))>len(old)==len(live(blank/"frozen"))
    change=dict(batches=dict(trees=dict(rule="studio/along@1",params=dict(spacing=5,side=-4,start=2))),
                assets=dict(pine=dict(source="studio/marker@1")))
    reply=get("method-use","lane@1","custom",json.dumps(change))
    assert reply["audit"]["ok"]
    new=live(blank/"custom")
    assert all(new[k]==row for k,row in old.items() if k.startswith("chairs/"))
    pick=get("locate",reply["world"],"--id",target,"--save","pick.json")
    assert pick["total"]==1 and pick["hits"][0]["params"]["color"]==[10,70,100]
    pack=get("world-pack",reply["world"],"pack",pick["zone"])
    get("try-edit","pick.json",'{"color":[40,50,60]}',"try")
    assert get("accept","try",pack["pack"],"kept")["complete"]
    assert not get("method-use","lane@1","drift",'{"batches":{"chairs":{"params":{"start":2}}}}')["audit"]["ok"]
    run("method-use","lane@3","missing",cwd=blank,error="missing method version")
    run("method-use","lane@1","missing",'{"batches":{"lost":{}}}',cwd=blank,error="lost")
    run("method-use","lane@1","missing",'{"assets":{"seat":{"ref":"cafe:coralChair@9"}}}',cwd=blank,error="cafe:coralChair@9")
    assert not (blank/"missing").exists() and (blank/"methods/lane@1.json").read_bytes()==original
    bad=read(blank/"methods/lane@2.json")
    bad["plan"]["assets"].pop()
    save(blank/"methods/lane@2.json",bad)
    run("method-use","lane@2","missing",cwd=blank,error="dependency changed")
    assert get("guide")["invalidMethods"]["total"]==1
    valid=get("search","路边双排")
    assert valid["total"]==1 and valid["invalidMethods"]["files"]==["methods/lane@2.json"]
    assert get("search","临街")["total"]>0 and get("method","lane@1")["mode"]=="live"
    run("method","lane@2",cwd=blank,error="dependency changed")
    print("OK  search, two standalone versions, nested edit, live vs slots, bend, custom rule, second accept, drift and missing dependencies")


if __name__=="__main__":
    subprocess.run(["moon","build","--target","native","--debug"],cwd=ROOT,check=True)
    with TemporaryDirectory() as tmp:
        test(Path(tmp))
