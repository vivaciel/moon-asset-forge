"""Exercise zone reuse against direct world-pack bytes in an independent project."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
from shutil import copyfile, copytree, rmtree
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

import atlas
from atlas_cache import digest, encode
from focus import ROOT, read, run, save


def outputs(folder):
    files=list(folder.glob("pack-*.json"))+list((folder/"meshes").iterdir())
    return {str(p.relative_to(folder)):p.read_bytes() for p in files}


def check(d):
    def cli(*args,error=None):
        p=subprocess.run([sys.executable,ROOT/"scripts/atlas.py",*args],cwd=d,
                         capture_output=True,text=True)
        result=json.loads(p.stdout)
        if error:
            assert p.returncode and error in result["error"],(args,result)
            return
        assert not p.returncode and result.get("ok",True),(args,result)
        return result

    def index(data,name):
        save(d/(name+".json"),data)
        cli("index",name+".json",name)

    def packed(source,name,expected,old=None):
        report=cli("pack",source,name,*(["--reuse",old] if old else []))
        detail=read(d/report["details"])
        cost=report["work"]
        assert report["zones"]==report["read"]["zonesRead"]==len(read(d/source/"world.json")["zones"])
        assert cost["worldPackCalls"]==cost["packsRebuilt"]==len(expected)
        assert set(detail["rebuilt"])==set(detail["generated"])==set(expected)
        assert cost["packsReused"]+cost["packsRebuilt"]==report["zones"]
        assert cost["copiedBytes"]+cost["generatedBytes"]==sum(map(len,outputs(d/name).values()))
        return report

    grid=json.loads(run("world-plan","--grid-example",cwd=d))
    index(grid,"base")
    names=["r0c0","r0c1","r0c2"]
    packed("base","original",names)
    same=packed("base","same",[],"original")
    assert same["work"]["instances"]==same["work"]["createdMeshes"]==0
    cli("edit","base","draft","--id","lights/mark0","--params",'{"color":[21,22,23]}')
    partial=packed("draft","partial",["r0c0"],"original")
    assert partial["draft"] and partial["next"]==["verify","draft","FULL"]
    packed("draft","all",names)
    for key in names:
        run("world-pack","draft/world.json","direct",key,cwd=d)
    assert outputs(d/"partial")==outputs(d/"all")==outputs(d/"direct")
    assert (d/"partial/atlas-pack.json").read_bytes()==(d/"all/atlas-pack.json").read_bytes()
    with patch.object(atlas,"forge",wraps=atlas.forge) as calls:
        atlas.pack(atlas.Atlas(d/"base"),d/"again",d/"original")
        calls.assert_not_called()
        atlas.pack(atlas.Atlas(d/"draft"),d/"one",d/"again")
        assert calls.call_count==1 and calls.call_args.args[0]=="world-pack" and calls.call_args.args[3]=="r0c0"
    for file in outputs(d/"original"):
        assert not (d/"original"/file).samefile(d/"same"/file)
    before=outputs(d/"original")
    rmtree(d/"original")
    assert outputs(d/"same")==before and outputs(d/"partial")==outputs(d/"direct")
    print("OK  3/0/1 native calls, draft preview, independent bytes after deletion, direct world-pack")

    more=deepcopy(grid)
    more["zones"]=[{k:v for k,v in row.items() if k not in ("recipe","edits")}
                   for row in read(d/"base/world.json")["zones"]]
    more["zones"].append(dict(id="bonus",width=4,depth=4,position=[12,0,0]))
    more["scene"].append(dict(id="extra",asset="post",slots=[dict(key="p",position=[14,0,2])],
                              override=dict(color=[1,2,3])))
    index(more,"extended")
    assert packed("extended","extra",["bonus"],"same")["reasons"]["new"]==1
    assert packed("base","cut",[],"extra")["removed"]["examples"]==["bonus"]
    assert outputs(d/"cut")==before and len(outputs(d/"extra"))==len(before)+2
    more["zones"][-1].update(position=[12,0,4],yaw=90)
    index(more,"turned")
    packed("turned","rotated",["bonus"],"extra")
    assert read(d/"rotated/pack-bonus.json")["zone"]["rotation"]!=read(d/"extra/pack-bonus.json")["zone"]["rotation"]
    changed=deepcopy(grid)
    changed["seed"]+=1
    index(changed,"seed")
    packed("seed","seeded",names,"same")
    assert read(d/"seeded/pack-r0c0.json")["zone"]["seed"]!=read(d/"same/pack-r0c0.json")["zone"]["seed"]
    print("OK  added and removed zone with unique prototype, rotation, global seed")

    (d/"project").mkdir()
    library=d/"project/cafe.json"
    copyfile(ROOT/"project/cafe.json",library)
    shared=deepcopy(grid)
    shared.update(namespace="test",version="1")
    shared["assets"][0]=dict(id="post",ref="cafe:coralChair@1")
    shared.pop("edits")
    shared["scene"].pop()
    shared["scene"][0].pop("reserve")
    index(shared,"chairs")
    packed("chairs","old-style",names)
    data=read(library)
    chair=next(a for a in data["assets"] if a["id"]=="coralChair")
    next(c for c in chair["children"] if c["id"]=="seat")["override"]["color"]=[43,21,77]
    save(library,data)
    index(shared,"changed")
    library.write_text("invalid live project")
    packed("chairs","frozen",[],"old-style")
    packed("changed","style",names,"old-style")
    packed("changed","style-full",names)
    assert outputs(d/"style")==outputs(d/"style-full")!=outputs(d/"frozen")==outputs(d/"old-style")
    save(library,data)
    print("OK  changed shared dependency, old frozen definitions, no requirement for a live project")

    def refuse(source,old,reason):
        entries=set(d.iterdir())
        cli("pack",source,"unwritten","--reuse",old,error=reason)
        assert entries==set(d.iterdir())

    cli("pack","base","same",error="new directory")
    cli("pack","base","base/nested",error="outside")
    cli("pack","base","same/nested","--reuse","same",error="outside")
    copytree(d/"same",d/"damaged")
    evidence=d/"damaged/atlas-pack.json"
    doc=read(evidence)
    doc["runtime"]["forge"]="older"
    save(evidence,doc)
    refuse("base","damaged","evidence")
    doc.pop("checksum")
    doc["checksum"]=digest(encode(doc))
    save(evidence,doc)
    assert packed("base","version",names,"damaged")["reasons"]=={"runtime":3}
    copyfile(d/"same/atlas-pack.json",evidence)
    for name in ["pack-r0c2.json",next(k for k in before if k.startswith("meshes/"))]:
        path=d/"damaged"/name
        path.write_bytes(before[name]+b" ")
        refuse("base","damaged","changed old pack")
        path.unlink()
        path.symlink_to(d/"same"/name)
        refuse("base","damaged","regular")
        path.unlink()
        path.write_bytes(before[name])
    copytree(d/"draft",d/"bad-draft")
    (d/"bad-draft/preview/pack.json").write_text("{}")
    refuse("bad-draft","same","changed preview")
    copytree(d/"base",d/"bad-index")
    (d/"bad-index/zones/r0c2.json").write_text("{}")
    refuse("bad-index","same","snapshot changed")
    assert outputs(d/"same")==before
    print("OK  runtime mismatch, changed manifest/mesh/evidence, links, damaged draft/index, no partial writes")


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--keep",type=Path)
    keep=parser.parse_args().keep
    subprocess.run(["moon","build","--target","native","--debug"],cwd=ROOT,check=True)
    with TemporaryDirectory() as temp:
        directory=keep.resolve() if keep else Path(temp)
        if keep:
            directory.mkdir()
        check(directory)
