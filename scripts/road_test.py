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
