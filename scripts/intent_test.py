"""Check author-supplied choices against actual world planning and exports."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save
from field_test import large_source
from land_test import plan, live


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


def retry(d):
    key="avenue/gate"
    data=gate()
    data["land"].update(terrain="hills",gap=.25)
    data["land"]["roads"][0]["mode"]="line"
    data["scene"][0]["slots"].append(dict(key="later",position=[15,0,12]))
    plan(d,"without",data)
    steps=[dict(offset=[0,0,5]),dict(position=[0,0,0]),dict(offset=[0,0,1.7]),
           dict(offset=[0,.1,1.7],scale=.8),dict(position=[20,0,12])]
    data["land"]["intent"]={"avenue":{"onFail":"error","try":steps}}
    src=d/"retry.json"
    save(src,data)
    original=src.read_bytes()
    result=cli("land",src,"--preflight")
    assert result["ok"] and result["placed"]==result["resolved"]==1
    decision,=result["resolvedExamples"]
    assert decision["step"]==4 and decision["scale"]==.8
    row,=cli("land",src,"--status","resolved","--near","15","8.7","0.01")["candidates"]
    assert row["id"]==key and row["rejected"]==["road/link","avenue/later","boundary","road/link"]
    assert row["original"]["position"]==decision["from"]
    assert row["world"]["position"]==decision["to"]
    assert row["world"]["position"]==[15,row["ground"]["height"]+.1,8.7]
    assert cli("land",src,"--skipped")["total"]==0
    assert cli("land",src,"--status","placed")["total"]==1
    assert cli("land",src,"--space",'{"size":[0.1,0.1],"points":[[15,8.7]]}')["results"][0]["blockedBy"]==key
    assert cli("world-plan",src,d/"retry")["resolved"]==1
    assert read(d/"retry/land.json")["resolved"]==[decision]
    assert live(d/"without")["avenue/later"]==live(d/"retry")["avenue/later"]
    chosen=live(d/"retry")[key]
    assert row["world"]==chosen["world"] and row["seed"]==chosen["seed"]
    assert cli("land",src,"--expand")["land"]["roads"]==cli("land",d/"without.json","--expand")["land"]["roads"]
    world=d/"retry/world.json"
    pick=d/"pick"
    cli("locate",world,"--id",key,"--save",pick)
    pack=cli("world-pack",world,d/"original",chosen["zone"])
    cli("try-edit",pick,'{"crownColor":[21,62,137]}',d/"trial")
    adopted=cli("accept",d/"trial",pack["pack"],d/"adopted")
    assert adopted["complete"]
    record=Path(adopted["record"])
    prior=record.read_bytes()
    revised=cli("land",src,"--expand")
    revised["zones"].update(rows=1,columns=1)
    save(d/"flat.json",revised)
    assert cli("rebuild",record,d/"flat.json",d/"newzone")["complete"]
    revised["land"]["terrain"]=[[y+1 for y in r] for r in revised["land"]["terrain"]]
    save(d/"up.json",revised)
    assert not cli("rebuild",record,d/"up.json",d/"strict")["ok"]
    up=cli("rebuild",record,d/"up.json",d/"up","--follow-ground")
    proof,=up["ground"]
    assert up["complete"] and proof["xz"]==[15,8.7] and abs(proof["deltaY"]-1)<1e-8
    instance=rows(read(Path(up["pack"])))[key]
    assert instance["params"]["crownColor"]==[21,62,137] and instance["scale"]==[.8]*3
    assert abs(instance["position"][1]-decision["to"][1]-1)<1e-8
    revised["land"]["intent"]["avenue"]["try"][3]["offset"]=[1,.1,1.7]
    save(d/"drift.json",revised)
    run("rebuild",record,d/"drift.json",d/"unsafe","--follow-ground",error="changed pre-ground pose")
    assert src.read_bytes()==original and record.read_bytes()==prior and not (d/"unsafe/record.json").exists()
    for bad in ([{}],[],steps*4,[dict(scale=0)],[dict(scale=2)],
                [dict(offset=[0,0,1],position=[1,0,0])],[dict(offset=[0,1])]):
        data["land"]["intent"][key]={"onFail":"skip","try":bad}
        save(d/"bad.json",data)
        assert not cli("land",d/"bad.json","--preflight")["ok"]
        run("world-plan",d/"bad.json",d/"never",error="try")
    for action in ("error","skip"):
        data["land"]["intent"][key]={"onFail":action,"try":steps[:3]}
        save(d/"exhaust.json",data)
        report=cli("land",d/"exhaust.json","--preflight")
        assert report["ok"]==(action=="skip") and report["resolved"]==0
        assert report["blocked" if action=="error" else "skipped"]==1
        result=cli("land",d/"exhaust.json","--id",key)["candidates"][0]
        assert result["rejected"]==row["rejected"]
    print("OK  ordered tries, all original winners first, exhausted, scaled tree, actual pack, adoption, new zones, +1 and drift")


def family(d):
    base=cli("world-plan","--grid-example")
    base["land"]=dict(step=.5,terrain="hills")
    plan(d,"family",base)
    before=live(d/"family")
    base["land"].update(blocks=[[6,1,7,3],[0,1,1,3]],
                        intent={"lights":{"onFail":"error","try":[dict(scale=.5)]}})
    report=plan(d,"slim",base)
    assert report["resolved"]==2 and "existing edit" in report["warnings"][0]
    after=live(d/"slim")
    for key,a in before.items():
        b=after[key]
        if key.endswith(("mark0","mark2")):
            assert b["seed"]==a["seed"] and b["asset"]==a["asset"]
            p,q=a["world"],b["world"]
            assert p["rotation"]==q["rotation"] and q["scale"]==p["scale"]*.5
            head=before["lights/"+key.split("/")[1]]["world"]["position"]
            assert all(abs((x+h)/2-y)<1e-8 for x,y,h in zip(p["position"],q["position"],head))
        else:
            assert b==a
    shot=cli("world-pack",d/"slim/world.json",d/"actual",after["lights/mark2"]["zone"])
    assert rows(read(Path(shot["pack"])))["lights/mark2"]["params"]["color"]==[218,36,73]
    manual=cli("slots",d/"slim.json","lights")
    plan(d,"fromslots",manual)
    assert {k:dict(v,rule=after[k]["rule"]) for k,v in live(d/"fromslots").items()}==after
    print("OK  rule-level shrink to fit, reserve, follower poses, old edit, other slots identical, manual replay")


def large(d):
    data = large_source()
    data["land"] = dict(terrain="hills",step=4,gap=.4)
    save(d/"large.json",data)
    packet = run("land",d/"large.json","--space",'{"size":[1,1],"rect":[400,100,500,200],"step":1,"limit":4}')
    reply = json.loads(packet)
    assert len(packet.encode())<1300 and len(reply["results"])==4
    print("OK  128 zones, 4 independent openings",len(packet.encode()),"bytes")
    data["land"].update(blocks=[[500,240,524,272]],
                        roads=[dict(id="westEast",points=[[6,258],[1018,258]],width=6)])
    src=d/"pressure.json"
    save(src,data)
    tail=cli("land",src,"--skipped","--offset","674","--limit","7")
    ids=[r["id"] for r in tail["candidates"]]
    assert tail["total"]==681 and len(ids)==7
    data["land"]["intent"]={k:dict(onFail="error") for k in ids}
    save(src,data)
    summary=cli("land",src,"--preflight")
    assert summary["blocked"]==7 and summary["skipped"]==674 and summary["placed"]==23967
    output=run("land",src,"--status","blocked","--limit","10")
    assert len(output.encode())<6000 and [r["id"] for r in json.loads(output)["candidates"]]==ids
    page=cli("land",src,"--batch","test3","--status","blocked","--near","940","260","300",
             "--offset","3","--limit","2","--skipped")
    assert page["total"]==7 and [r["id"] for r in page["candidates"]]==ids[3:5]
    assert cli("land",src,"--status","skipped")["total"]==674
    run("land",src,"--status","bogus",error="status")
    print("OK  7 required among 681 conflicts",len(output.encode()),"bytes")
    rules={row["id"]:{"onFail":"skip","try":[dict(scale=.6)]*16} for row in data["scene"]}
    data["land"]=dict(step=4,blocks=[[0,0,1024,512]],intent=rules)
    save(d/"budget.json",data)
    report=cli("land",d/"budget.json","--preflight")
    assert not report["ok"] and "retry budget exceeded" in report["error"]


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
        retry(dest)
        family(dest)
        large(dest)
