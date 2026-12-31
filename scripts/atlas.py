"""Build once from Forge, then inspect a local planning snapshot by shard."""
import argparse
from collections import Counter, defaultdict
from copy import deepcopy
from hashlib import sha256
import json
import math
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import time

if __package__:
    from .atlas_pack import produce_packs
    from .atlas_cache import carry, clone, destination, digest, encode, inspect, runtime, seal, staging, stamp
else:
    from atlas_pack import produce_packs
    from atlas_cache import carry, clone, destination, digest, encode, inspect, runtime, seal, staging, stamp

FORGE = Path(__file__).resolve().parents[1]/"_build/native/debug/build/cmd/forge/forge.exe"


def forge(*args,cwd=None):
    p = subprocess.run([FORGE,*args], cwd=cwd, text=True, capture_output=True)
    if p.returncode:
        raise ValueError((p.stdout or p.stderr).strip())
    return json.loads(p.stdout)


def load(path):
    return json.loads(path.read_bytes())


def bucket(key):
    return sha256(key.encode()).hexdigest()[:2]


def root(key):
    return "/".join(key.split("/")[:2])


def inside(rect,x,z):
    return rect[0]<=x<=rect[2] and rect[1]<=z<=rect[3]


def touches(a,b):
    w=min(a[2],b[2])-max(a[0],b[0])
    h=min(a[3],b[3])-max(a[1],b[1])
    return min(w,h)>=-1e-8 and max(w,h)>1e-8


def region_bounds(spaces):
    # A rectangular Forge space starts at its local (0,0). A diagonal
    # footprint cannot be represented by the Atlas rectangle predicate.
    for s in spaces:
        if (s.get("width",0)<=0 or s.get("depth",0)<=0 or s.get("yaw",0)%90
                or s.get("pitch",0)%360 or s.get("roll",0)%360):
            continue
        x,_,z=s.get("position",[0,0,0])
        dx,dz=s["width"]*s.get("scale",1),s["depth"]*s.get("scale",1)
        for _ in range(int(s.get("yaw",0)%360)//90):
            dx,dz=dz,-dx
        yield s["id"],[min(x,x+dx),min(z,z+dz),max(x,x+dx),max(z,z+dz)]


def annotations(doc, batches, spaces=()):
    if not isinstance(doc,dict) or set(doc)-{"purpose","status","regions","batches","issues"}:
        raise ValueError("notes: expected purpose, status, regions, batches or issues")
    regions={}
    available=dict(region_bounds(spaces))
    named=set()
    for region in doc.get("regions",[]):
        name=region["id"]
        if "rect" not in region:
            key=region.get("space",name)
            if not isinstance(key,str) or key not in available:
                raise ValueError(f"region {name}: expected an axis-aligned rectangular space {key} or explicit rect")
            region=dict(region,space=key,rect=available[key])
            named.add(key)
        rect=region["rect"]
        if (not isinstance(name,str) or not name or name in regions or not isinstance(rect,list) or len(rect)!=4 or
                not all(type(n) in (int,float) and math.isfinite(n) for n in rect) or
                rect[0]>=rect[2] or rect[1]>=rect[3]):
            raise ValueError("expected unique region and increasing finite rect")
        regions[name]=dict(region,purpose=region.get("purpose"),status=region.get("status"))
    for name,rect in available.items():
        if name not in regions and name not in named:
            regions[name]=dict(id=name,space=name,rect=rect,purpose=None,status=None)
    for name,meta in doc.get("batches",{}).items():
        if name not in batches or not isinstance(meta,dict):
            raise ValueError("unknown batch or invalid notes: "+name)
    return regions


def statuses(row,meta):
    # Author labels can coincide with the built-in names. Build and
    # filter from the same union, including edits below a root.
    if meta["status"]:
        yield meta["status"]
    if row["edits"]:
        yield "edited"
    for k in ("protected","corrected","resolved"):
        if row[k]:
            yield k


def zone_signature(manifest,zone,template,rows):
    # Frozen templates include all transitive definitions. Include the
    # frame, ordered edits, actual world slots and derived status metadata.
    return digest(encode([manifest["seed"],zone,template,rows]))


def layouts(base,manifest,roots,terrain,hashes,store,previous,work):
    old,checked=previous if previous else (None,None)
    prior=old.get("inputs") if old else {}
    signatures={}
    needed=[]
    cloned=copied=0
    for spec in manifest["zones"]:
        zone=spec["id"]
        key="zone-"+zone
        value=zone_signature(manifest,spec,hashes[spec["recipe"]],roots[zone])
        signatures[zone]=value
        if prior.get(zone)!=value:
            needed.append(zone)
            continue
        src=old.base/"atlas"/key
        if clone(src,base/"atlas"/key):
            cloned+=checked[key][2]
        else:
            copied+=checked[key][2]
        old.stats+=1
        if stamp(src)!=checked[key]:
            raise ValueError("changed zone during update: "+zone)
        hashes[key]=old.hashes[key]
    store("inputs",signatures)
    if work is not None:
        work.update(globalSamples=1,planningZones=len(signatures),layoutExportBytes=0,layoutsRebuilt=len(needed),
                    layoutsReused=len(signatures)-len(needed),clonedBytes=cloned,copiedBytes=copied,
                    exportExamples=needed[:4])
    if not needed:
        return
    with TemporaryDirectory() as temp:
        if len(needed)==len(signatures):
            forge("world",base/"world.json",temp)
        else:
            subset=Path(temp)/"zones.json"
            subset.write_bytes(encode(needed))
            forge("world",base/"world.json",temp,"--zones",subset)
        for zone in needed:
            raw=(Path(temp)/zone/"layout.json").read_bytes()
            if work is not None:
                work["layoutExportBytes"]+=len(raw)
            layout=json.loads(raw)
            children=defaultdict(list)
            for row in layout["instances"]:
                if row["id"].startswith("terrain/") and terrain:
                    continue
                k=root(row["id"])
                if k not in roots[zone]:
                    raise ValueError("unindexed instance "+row["id"])
                children[k].append(row)
            for k,v in roots[zone].items():
                v["nodes"]=children[k]
            store("zone-"+zone,roots[zone])


def compile_index(base,source,notes,previous=None,work=None,reader=None):
    implementation=runtime(FORGE)
    summary=forge("world-plan",source,base,"--snapshot")
    reads=reader or Reads(base)
    def snapshot(key):
        return json.loads(reads.read(base/key))
    plan=snapshot("plan.json")
    refs={a["id"]:a["ref"] for a in load(source)["assets"] if "ref" in a}
    manifest=snapshot("world.json")
    land=plan.get("land",{})
    report=snapshot("land.json") if "land" in plan else {}
    topology=snapshot("topology.json")
    if topology["format"]!=1:
        raise ValueError("unsupported snapshot topology")
    zones,roads,batches=(topology[k] for k in ("zones","roads","batches"))
    regions=annotations(notes,batches,plan.get("spaces",[]))
    for zone in zones.values():
        zone.update(count=0,batches=[])
    for name,batch in batches.items():
        meta=notes.get("batches",{}).get(name,{})
        batch.update(purpose=meta.get("purpose"),status=meta.get("status"),tags=meta.get("tags",[]),style=meta.get("style"),
                     zones=[],count=0,edits=[])
    edits=defaultdict(list)
    for e in plan.get("edits",[]):
        edits[root(e["id"])].append(e["id"])
        batches[e["id"].split("/")[0]]["edits"].append(e["id"])
    protected=set(land.get("protect",[]))
    moved={r["id"] for r in plan.get("moves",[])}
    resolved={r["id"] for r in report.get("resolved",[])}
    status_zones=defaultdict(set)
    roots=defaultdict(dict)
    lookup=defaultdict(dict)
    for row in snapshot("slots.json")["slots"]:
        k,name,zone=row["id"],row["batch"],row["zone"]
        if name=="terrain" and "land" in plan:
            continue
        batch=batches[name]
        batch["count"]+=1
        zones[zone]["count"]+=1
        if zone not in batch["zones"]:
            batch["zones"].append(zone)
            zones[zone]["batches"].append(name)
        leader=(row.get("follow") or name)+"/"+row["key"]
        row.update(edits=edits.get(k,[]),protected=leader in protected or leader.split("/")[0] in protected,
                   corrected=leader in moved,resolved=leader in resolved)
        for status in statuses(row,batch):
            status_zones[status].add(zone)
        if k in lookup[bucket(k)]:
            raise ValueError("duplicate root "+k)
        lookup[bucket(k)][k]=zone
        roots[zone][k]=row
    for region in regions.values():
        region["zones"]=[k for k,z in zones.items() if touches(z["rect"],region["rect"])]
        region["neighbors"]=[k for k,v in regions.items() if v!=region and touches(v["rect"],region["rect"])]
    # Region membership uses the same root-centre test as query.
    tests=0
    by_batch=defaultdict(set)
    for name,region in regions.items():
        occupied=set()
        region["roots"]=0
        for zone in region["zones"]:
            for r in roots[zone].values():
                tests+=1
                if tests>32000000:
                    raise ValueError("region membership budget exceeded, narrow notes")
                x,_,z=r["world"]["position"]
                if inside(region["rect"],x,z):
                    by_batch[r["batch"]].add(name)
                    occupied.add(zone)
                    region["roots"]+=1
        # Local colour edits leave root positions and owners unchanged.
        region["occupiedZones"]=sorted(occupied)
    for i,call in enumerate(plan["scene"]):
        batch=batches[call["id"]]
        batch.update(sceneIndex=i,space=call.get("space"),overrideFields=sorted(call.get("override",{})))
        batch["regions"]=sorted(by_batch[call["id"]])
        batch["units"]=[r["asset"] for r in call.get("mix",[call])]
    cache=base/"atlas"
    cache.mkdir()
    hashes={}
    def store(name,data):
        raw=encode(data)
        (cache/name).write_bytes(raw)
        hashes[name]=sha256(raw).hexdigest()
    for key,table in lookup.items():
        store("keys-"+key,table)
    for path in base.rglob("*.json"):
        hashes[str(path.relative_to(base))]=digest(reads.read(path))
    layouts(base,manifest,roots,"land" in plan,hashes,store,previous,work)
    sources={a["id"]:a.get("source",a.get("external","group")) for a in plan["assets"]}
    store("catalog",dict(zones=zones,roads=roads,batches=batches,regions=regions,sources=sources,
                         refs=refs,statusZones={k:sorted(v) for k,v in status_zones.items()}))
    info=dict(format=1,zones=len(zones),roots=sum(z["count"] for z in zones.values()),
              nodes=summary["instances"]-(len(zones) if "land" in plan else 0),
              roads=len(roads),batches=len(batches),regions=len(regions),edits=len(plan.get("edits",[])),
              purpose=notes.get("purpose"),status=notes.get("status"),issues=notes.get("issues"),
              terrain="custom" if isinstance(land.get("terrain"),list) else land.get("terrain","flat" if "land" in plan else None),
              protected=len(protected),skipped=summary.get("skipped",0),resolved=len(resolved),
              warnings=summary["warnings"],examples=dict(regions=list(regions)[:3],roads=list(roads)[:3],batches=list(batches)[:3]))
    store("overview",info)
    store("notes",notes)
    # Each shard has a checksum. Reads of small queries never open other zones.
    # A small root allows a true constant-size overview. Open the shard
    # directory only for drill-down and source checks.
    if runtime(FORGE)!=implementation:
        raise ValueError("Forge changed while indexing")
    seal(base,hashes,implementation)
    return info


class Reads:
    def __init__(self,folder):
        self.base=Path(folder)
        self.bytes=self.files=self.shard_bytes=self.source_bytes=self.stats=0
        self.shards=set()
        self.templates=set()

    def read(self,path):
        raw=path.read_bytes()
        self.bytes+=len(raw)
        self.files+=1
        if path.parent==self.base/"atlas" and path.name.startswith("zone-"):
            self.shards.add(path.name[5:])
            self.shard_bytes+=len(raw)
        elif path.suffix==".json":
            self.source_bytes+=len(raw)
            if path.parent==self.base/"zones":
                self.templates.add(path.stem)
        return raw

    def cost(self):
        return dict(indexBytes=self.bytes,files=self.files,zonesRead=len(self.shards|self.templates),
                    shardZones=len(self.shards),shardBytes=self.shard_bytes,
                    templateZones=len(self.templates),snapshotBytes=self.source_bytes,
                    metadataBytes=self.bytes-self.shard_bytes-self.source_bytes,statChecks=self.stats)

class Atlas(Reads):
    def __init__(self,folder,reader=None):
        if reader is None:
            super().__init__(folder)
        else:
            self.__dict__.update(vars(reader))
        self.top=json.loads(self.read(self.base/"atlas"/"root"))
        self.directory=None
        self.loaded={}

    @property
    def hashes(self):
        if self.directory is None:
            raw=self.read(self.base/"atlas"/"manifest")
            if sha256(raw).hexdigest()!=self.top["manifest"]:
                raise ValueError("changed manifest, rebuild")
            self.directory=json.loads(raw)
        return self.directory

    def get(self,key):
        if key not in self.loaded:
            hashes=self.top if key=="overview" else self.hashes
            if "/" in key or key not in hashes:
                raise ValueError("unknown shard "+key)
            data=self.read(self.base/"atlas"/key)
            if sha256(data).hexdigest()!=hashes[key]:
                raise ValueError("changed index, rebuild: "+key)
            self.loaded[key]=json.loads(data)
        return self.loaded[key]

    def query(self,*,region=None,zone=None,batch=None,status=None,near=None,name=None,id=None,under=None):
        catalog=self.get("catalog")
        zones=catalog["zones"]
        selected=set(zones)
        if id or under:
            k=root(id or under)
            directory="keys-"+bucket(k)
            if directory not in self.hashes:
                return
            selected.intersection_update([self.get(directory).get(k)])
        if zone:
            if zone not in zones:
                raise ValueError("unknown zone "+zone)
            selected.intersection_update([zone])
        if batch:
            selected.intersection_update(catalog["batches"][batch]["zones"])
        if status and "statusZones" in catalog:
            selected.intersection_update(catalog["statusZones"].get(status,[]))
        if region:
            area=catalog["regions"][region]
            rect=area["rect"]
            selected.intersection_update(area.get("occupiedZones",area["zones"]))
        if near:
            x,z,r=near
            if r<0 or not all(map(math.isfinite,near)):
                raise ValueError("expected finite near X Z R")
            selected.intersection_update(k for k,v in zones.items() if touches(v["rect"],[x-r,z-r,x+r,z+r])
                                         or inside(v["rect"],x,z))
        for key in sorted(selected):
            for row in self.get("zone-"+key).values():
                if batch and row["batch"]!=batch:
                    continue
                meta=catalog["batches"][row["batch"]]
                if status and status not in statuses(row,meta):
                    continue
                a,_,b=row["world"]["position"]
                if region and not inside(rect,a,b) or near and math.hypot(a-x,b-z)>r:
                    continue
                if id and not any(n["id"]==id for n in row["nodes"]):
                    continue
                if under and row["id"]!=root(under):
                    continue
                if name and name.lower() not in str([row["id"],row["asset"],meta["tags"],meta["purpose"],row["rule"]]).lower():
                    continue
                yield row


def preview_files(base):
    return preview_files_from_pack(base/"preview")


def preview_files_from_pack(folder,read=Path.read_bytes):
    return {str(p.relative_to(folder)):digest(read(p)) for p in folder.rglob("*.json")
            if p.name=="pack.json" or p.parent.name=="meshes"}


def checked_draft(index):
    draft=index.get("draft")
    if not draft["rounds"] or len(draft["rounds"])!=index.get("overview")["draftRounds"]:
        raise ValueError("incomplete local history")
    if preview_files_from_pack(index.base/"preview",index.read)!=draft["preview"]:
        raise ValueError("changed preview, repeat local edit")
    return draft


def select_one(index,filters):
    if not filters:
        raise ValueError("select one target with --id or query filters")
    selected=iter(hits(index,filters))
    hit=next(selected,None)
    if hit is None or next(selected,None) is not None:
        raise ValueError("expected exactly one match, narrow query or use --id")
    return hit


def verify(index,dest,filters=None,params=None):
    """Replay each round with normal adoption checks and permanent final paths."""
    destination(dest,index.base)
    implementation=runtime(FORGE)
    inspect(index,implementation,full=True)
    extra=select_one(index,filters) if filters is not None else None
    if "draft" not in index.hashes and not extra:
        raise ValueError("expected local draft, use edit first")
    with TemporaryDirectory(dir=dest.parent) as folder:
        temp=Path(folder)
        current=index.base
        rounds=[]
        if "draft" in index.hashes:
            draft=checked_draft(index)
            rounds=list(draft["rounds"])
            fresh=temp/"fresh"
            compile_index(fresh,index.base/"plan.json",index.get("notes"))
            rebuilt=Atlas(fresh)
            for key,value in index.hashes.items():
                if key.startswith(("zone-","keys-")) or key.endswith(".json"):
                    if rebuilt.hashes.get(key)!=value:
                        raise ValueError("full planning mismatch: "+key)
            # Start before the first override. All other fields are frozen.
            plan=json.loads(index.read(index.base/"plan.json"))
            if draft["originalEdits"] is None:
                plan.pop("edits",None)
            else:
                plan["edits"]=draft["originalEdits"]
            start=temp/"original.json"
            start.write_bytes(encode(plan))
            current=temp/"original"
            forge("world-plan",start,current)
        last_local=len(rounds)-1
        if extra:
            rounds.append(dict(zone=extra["zone"],change=dict(id=extra["id"])))
        for i,step in enumerate(rounds):
            last=i==len(rounds)-1
            zone=step["zone"]
            key=step["change"]["id"]
            path=temp/str(i)
            path.mkdir()
            pick=path/"pick"
            trial=path/"trial"
            world=current/"world.json"
            forge("locate",world,"--zone",zone,"--id",key,"--save",pick)
            patch=params
            if not (last and extra):
                (path/"patch").write_bytes(encode(step["change"]["params"]))
                patch="@"+str(path/"patch")
            forge("try-edit",pick,patch,trial)
            original=forge("world-pack",world,path/"pack",zone)
            if i==last_local:
                candidate=current/"candidate.json"
                forge("focus-apply",trial,candidate)
                if load(candidate)!=json.loads(index.read(index.base/"world.json")):
                    raise ValueError("history does not reproduce draft")
                forge("world-focus",index.base/"world.json",zone,key,path/"isolated")
                if preview_files(index.base)!=preview_files_from_pack(path/"isolated/base"):
                    raise ValueError("isolated pack differs from full replay")
            current=dest if last else path/"adopted"
            if last:
                if runtime(FORGE)!=implementation:
                    raise ValueError("Forge changed during verification")
                destination(dest,index.base)
            result=forge("accept",trial,original["pack"],current)
        result.update(scope="full plan and adoption per round, target zone packs",fullRounds=len(rounds),
                      fullZones=index.get("overview")["zones"])
        return result


def edit(index,dest,filters,params):
    with staging(dest,index.base) as base:
        implementation=runtime(FORGE)
        checked=inspect(index,implementation)
        hit=select_one(index,filters)
        key,zone=hit["id"],hit["zone"]
        catalog=deepcopy(index.get("catalog"))
        batch=catalog["batches"][hit["batch"]]
        shard=index.get("zone-"+zone).copy()
        item=shard[root(key)]=deepcopy(shard[root(key)])
        summary=index.get("overview").copy()
        trial=base.parent/"trial"
        try:
            report=forge("atlas-trial",index.base/"world.json",zone,key,params,trial)
        except ValueError as e:
            raise ValueError(str(e)+". For wider review retry edit with --full (try-edit + accept)") from e
        change=load(trial/"change.json")
        layout=load(trial/"layout.json")["instances"]
        nodes=[r for r in layout if root(r["id"])==item["id"]]
        old={n["id"]:n for n in item["nodes"]}
        if (key!=change["id"] or old[key]["asset"]!=change["asset"] or
                set(old)!={n["id"] for n in nodes}):
            raise ValueError("zone mismatch, rebuild index")
        item["nodes"]=nodes
        if key not in item["edits"]:
            item["edits"].append(key)
            batch["edits"].append(key)
            summary["edits"]+=1
        status=catalog["statusZones"]
        status["edited"]=sorted(set(status.get("edited",[]))|{zone})
        if "draft" in index.hashes:
            draft=deepcopy(checked_draft(index))
        else:
            plan=json.loads(index.read(index.base/"plan.json"))
            draft=dict(originalEdits=plan.get("edits"),rounds=[])
        draft["rounds"].append(dict(zone=zone,change=change,parent=index.top["manifest"]))
        summary["draftRounds"]=len(draft["rounds"])
        base.mkdir()
        (trial/"preview").rename(base/"preview")
        draft["preview"]=preview_files(base)
        if runtime(FORGE)!=implementation:
            raise ValueError("Forge changed during edit")
        changes={"plan.json":(trial/"plan.json").read_bytes(),"world.json":(trial/"world.json").read_bytes(),
                 "overview":encode(summary),"catalog":encode(catalog),"zone-"+zone:encode(shard),
                 "draft":encode(draft)}
        inputs=index.get("inputs").copy()
        manifest=json.loads(changes["world.json"])
        spec=next(z for z in manifest["zones"] if z["id"]==zone)
        rows={k:{n:v for n,v in r.items() if n!="nodes"} for k,r in shard.items()}
        inputs[zone]=zone_signature(manifest,spec,index.hashes[spec["recipe"]],rows)
        changes["inputs"]=encode(inputs)
        cost=carry(index,base,changes,checked,implementation)
        cost.update(globalSamples=0,layoutsRebuilt=1,layoutsReused=summary["zones"]-1,
                    nativeZone=zone,nativeInputsBytes=sum(checked[k][2] for k in
                        ("world.json","plan.json","zones/"+zone+".json")))
        impact=brief(report["impact"])
        impact["existingEdits"] = brief(dict(items=[r["id"] for r in report["impact"]["existingEdits"]]))["items"]
        return dict(ok=True,scope=report["scope"],id=key,zone=zone,index=str(dest),
                    rounds=summary["draftRounds"],impact=impact,work=cost,
                    preview=str(dest/"preview/pack.json"),next=["verify",str(dest),"FULL"])


def page(rows,offset,limit):
    hits=[]
    count=0
    for row in rows:
        if offset<=count<offset+limit:
            hits.append(row)
        count+=1
    return dict(total=count,hits=hits,nextOffset=offset+limit if offset+limit<count else None)


def hits(index,filters):
    under=filters.get("under")
    exact=filters.get("id")
    for row in index.query(**filters):
        for node in row["nodes"]:
            key=node["id"]
            if under:
                if not key.startswith(under+"/"):
                    continue
            elif key!=(exact or row["id"]):
                continue
            result=dict(id=key,zone=row["zone"],asset=node["asset"],batch=row["batch"],
                        rootPosition=row["world"]["position"],rule=row["rule"],follow=row["follow"],
                        edits=len(row["edits"]),children=len(row["nodes"])-1)
            if row["edits"]:
                result["editIds"]=row["edits"][:3]
            if exact:
                result.update(params=node["params"],rootWorld=row["world"],parent=node["parent"],
                              protected=row["protected"],resolved=row["resolved"],corrected=row["corrected"])
            result["pick"]=["locate",str(index.base/"world.json"),"--zone",row["zone"],"--id",key,"--save","PICK"]
            if "runtime" in index.top:
                result["edit"]=["edit",str(index.base),"NEW","--id",key,"--params","@PATCH"]
            yield result


def impact(index,kind,key):
    catalog=index.get("catalog")
    rows=catalog["batches"]
    if kind=="road" and key not in catalog["roads"]:
        raise ValueError("unknown road "+key)
    selected={k for k,row in rows.items() if (kind=="batch" and k==key) or
              (kind!="batch" and key in row[kind+"s"])}
    if not selected and kind!="road":
        raise ValueError("no batch dependency: "+key)
    selected.update(k for k,row in rows.items() if row["follow"] in selected)
    zones={z for k in selected for z in rows[k]["zones"]}
    edits=[e for k in sorted(selected) for e in rows[k]["edits"]]
    direct=dict(batches=sorted(selected),zones=sorted(zones),edits=edits,
                roots=sum(rows[k]["count"] for k in selected))
    if kind=="road":
        direct["corridorZones"]=catalog["roads"][key]["zones"]
    return direct


def brief(data):
    return {k:dict(total=len(v),examples=v[:4]) if isinstance(v,list) else v for k,v in data.items()}


def pack(index,dest,old=None):
    with staging(dest,index.base,*([old] if old else [])) as base:
        implementation=runtime(FORGE)
        for name in ("root","manifest","stamps"):
            stamp(index.base/"atlas"/name)
        if index.get("overview").get("reviewRequired"):
            raise ValueError("review edit conflicts and re-index an approved plan first")
        draft="draft" in index.hashes
        if draft:
            checked_draft(index)
        elif "draftRounds" in index.get("overview"):
            raise ValueError("missing draft history")
        report=produce_packs(index,base,old,implementation,forge)
        if runtime(FORGE)!=implementation:
            raise ValueError("Forge changed during pack")
        result=dict(ok=True,zones=index.get("overview")["zones"],draft=draft,
                    work=report["work"],reasons=Counter(report["actions"].values()),
                    details=str(dest/"report.json"),evidence=str(dest/"atlas-pack.json"),
                    scope="draft preview only; verify required" if draft else "snapshot packs only; no adoption")
        if draft:
            result["next"]=["verify",str(index.base),"FULL"]
        (base/"report.json").write_bytes(encode(dict(report,read=index.cost(),**result)))
        return dict(result,**brief({k:report[k] for k in ("rebuilt","reused","removed")}))


def region_overview(index,name,offset,limit):
    catalog=index.get("catalog")
    areas=catalog["regions"]
    if not name:
        # The directory answers "which district?" without loading a layout.
        items=(dict(id=k,style=r.get("style"),purpose=r.get("purpose"),status=r.get("status"),
                    roots=r.get("roots")) for k,r in areas.items())
        return dict(regions=page(items,offset,limit))
    if name not in areas:
        raise ValueError("unknown region "+name+", list with overview INDEX --region")
    # Draft edits live in the individual shards. Reuse the exact same
    # membership predicate and updated rows as query, even on older indices.
    assets=defaultdict(Counter)
    edits,protected=Counter(),Counter()
    for row in index.query(region=name):
        key=row["batch"]
        assets[key][row["asset"]]+=1
        edits[key]+=len(row["edits"])
        protected[key]+=int(row["protected"])
    shared=[]
    rows=[]
    for key in sorted(assets):
        batch=catalog["batches"][key]
        counts=assets[key]
        count=sum(counts.values())
        outside=batch["count"]-count
        if outside:
            shared.append(key)
        places=[k for k in batch.get("regions",[]) if k!=name]
        item=dict(id=key,roots=count,outsideRoots=outside,
                  edits=edits[key],protectedRoots=protected[key],follow=batch["follow"],
                  space=batch.get("space"),style=batch.get("style"),rule=batch["rule"])
        item.update(brief(dict(assets=[dict(id=k,roots=n) for k,n in counts.most_common()],
                               otherRegions=places,overrideFields=batch.get("overrideFields",[]))))
        if "sceneIndex" in batch:
            item["override"]=f'scene[{batch["sceneIndex"]}].override'
        rows.append(item)
    return dict(region=name,details=brief(areas[name]),roots=sum(row["roots"] for row in rows),
                edits=sum(edits.values()),protectedRoots=sum(protected.values()),
                batches=page(rows,offset,limit),**brief(dict(sharedBatches=shared)),
                plan=str(index.base/"plan.json"),next=["query",str(index.base),"--region",name])


def overview(index,args):
    result=index.get("overview").copy()
    if isinstance(result["issues"],list):
        result["issues"]=brief({"items":result["issues"]})["items"]
    for kind in ("region","zone","road","batch"):
        key=getattr(args,kind)
        if key is not None:
            if kind=="region":
                return region_overview(index,key,args.offset,args.limit)
            catalog=index.get("catalog")
            row=catalog["batches" if kind=="batch" else kind+"s"][key]
            result={kind:key,"details":brief(row)}
            if kind=="batch":
                result["sources"]={k:catalog["sources"].get(k) for k in row["assets"][:5]}
                result["refs"]={k:catalog.get("refs",{}).get(k) for k in row.get("units",[])[:5]}
            if kind=="road":
                result["zoneScope"]="road bounding rectangle"
                result["contactsScope"]="touching paved cells, navigation unknown"
            return result
    result["next"]="query INDEX --near X Z R | overview INDEX --region [ID] | impact INDEX --road ID"
    if result.get("draftRounds"):
        result["next"]="diff ANCESTOR INDEX --local | verify INDEX FULL"
    return result


def validate_source(index):
    for key,digest in index.hashes.items():
        if key.endswith(".json"):
            path=Path(key)
            if path.is_absolute() or ".." in path.parts or sha256(index.read(index.base/path)).hexdigest()!=digest:
                raise ValueError("snapshot changed, rebuild index: "+key)


def changed_pose(a,b):
    return (math.dist(a["position"],b["position"])>1e-6 or
            abs(a["scale"]-b["scale"])>a["scale"]*1e-8 or
            min(math.dist(a["rotation"],[s*x for x in b["rotation"]]) for s in (-1,1))>2e-8)


def node_changes(a,b,sources):
    # Compare resolved fields, not file text or zone-local root positions.
    def tree(row):
        return {n["id"]:n for n in row["nodes"]}
    left,right=tree(a),tree(b)
    if left.keys()!=right.keys():
        return "structure"
    changed=set()
    for key,x in left.items():
        y=right[key]
        if x["asset"]!=y["asset"] or sources[0].get(x["asset"])!=sources[1].get(y["asset"]):
            return "binding"
        if x["parent"]!=y["parent"] or x["seed"]!=y["seed"]:
            return "structure"
        if x["parent"] is not None and any(x[k]!=y[k] for k in ("position","rotation","scale")):
            return "childPose"
        if any(x.get(k)!=y.get(k) for k in ("size","radius","anchor","sockets","external","version")):
            return "contract"
        changed.update(k for k in x["params"].keys()|y["params"].keys() if x["params"].get(k)!=y["params"].get(k))
    if not changed:
        return None
    if all(k.lower().endswith("color") or k in ("band","accent") for k in changed):
        return "colorFields"
    return "parameters"


def changed_rows(before,after,sources):
    # If source identifiers changed, a byte-identical node can still have
    # a different binding. Compare all families in that case.
    zones=[set(i.get("catalog")["zones"]) for i in (before,after)]
    changed=sorted(z for z in zones[0]|zones[1] if sources[0]!=sources[1] or
                   before.hashes.get("zone-"+z)!=after.hashes.get("zone-"+z))
    return [{k:r for z in changed if z in names for k,r in index.get("zone-"+z).items()}
            for names,index in zip(zones,(before,after))]


def compare(before,after,prediction=None,details=None,*,incremental=False,local=False):
    if local:
        if details:
            raise ValueError("use full diff for --details and world-audit")
        implementation=runtime(FORGE)
        for index in (before,after):
            inspect(index,implementation)
        if "draft" in before.hashes:
            checked_draft(before)
        rounds=checked_draft(after)["rounds"] if "draft" in after.hashes else []
        start=next((i for i,r in enumerate(rounds) if r.get("parent")==before.top["manifest"]),None)
        if start is None:
            raise ValueError("expected ancestor and later draft from the same chain, use full diff")
        steps=rounds[start:]
        incremental=True
    sources=[i.get("catalog")["sources"] for i in (before,after)]
    if incremental:
        old,new=changed_rows(before,after,sources)
        result=dict(before=before.get("overview")["roots"],after=after.get("overview")["roots"])
    else:
        for index in (before,after):
            validate_source(index)
        result=forge("world-diff",before.base/"plan.json",after.base/"plan.json")
        old,new=({r["id"]:r for r in i.query()} for i in (before,after))
    if local:
        audit=dict(issues=[],rounds=len(steps),worldAudit=False,
                   **brief(dict(touched=sorted({s["change"]["id"] for s in steps}))))
    elif incremental and not any(i.get("overview")["edits"] for i in (before,after)):
        audit=dict(ok=True,complete=True,edits=0,conflicts=0,added=0,modified=0,issues=[])
    else:
        audit=forge("world-audit",before.base/"world.json",after.base/"world.json",*(["--all"] if details else []))
    categories=defaultdict(list)
    affected=set()
    changed=set()
    for key in sorted(old.keys()|new.keys()):
        a,b=old.get(key),new.get(key)
        if not a or not b:
            kind="added" if b else "removed"
        elif changed_pose(a["world"],b["world"]):
            kind="moved"
        else:
            kind=node_changes(a,b,sources)
            if not kind and a["zone"]!=b["zone"]:
                kind="zoneOnly"
        if kind:
            categories[kind].append(key)
            if kind!="zoneOnly":
                changed.add(key)
                affected.update(r["zone"] for r in (a,b) if r)
    report=dict(scope="root families, exclusive first difference; terrain excluded",changes=brief(categories),
                placement={k:result[k] for k in ("before","after","changed","moved","zoneOnly","seedChanged","assetChanged") if k in result},
                edits={k:v for k,v in audit.items() if k in ("ok","complete","edits","conflicts","added","modified")},
                issues=audit["issues"][:2],unchecked=["mesh","materials","visibility","navigation"])
    if local:
        report.update(scope="local draft chain, net family changes only",edits=audit,
                      work=dict(globalSamples=0,layoutsRebuilt=0),next=["verify",str(after.base),"FULL"])
        report["unchecked"].extend(["global planning","world-audit"])
    full=dict(changes=categories,placement=result,edits=audit)
    if prediction:
        predicted=impact(before,*prediction)
        batches=set(predicted["batches"])
        candidates={k for k,r in old.items() if r["batch"] in batches}
        additions={k for k in new.keys()-old.keys() if new[k]["batch"] in batches}
        forecast=dict(missed=sorted(changed-candidates-additions),addedInBatches=sorted(additions),
                      unchangedCandidates=sorted(candidates-changed),
                      unexpectedZones=sorted(affected-set(predicted["zones"])))
        report["forecast"]=brief(forecast)
        if incremental:
            omitted=predicted["roots"]-len(candidates)
            report["forecast"]["unchangedCandidates"]["total"]+=omitted
        full.update(prediction=predicted,forecast=forecast)
    if details:
        with details.open("xb") as output:
            output.write(encode(full))
        report["details"]=str(details)
    report["afterRead"]=after.cost()
    return report


def update(index,source,dest,prediction=None,notes=None,full=False):
    with staging(dest,index.base) as base:
        implementation=runtime(FORGE)
        checked=inspect(index,implementation,full=full)
        work={}
        previous=None if full else (index,checked)
        if prediction:
            impact(index,*prediction)
        reads=Reads(base)
        summary=compile_index(base,source,index.get("notes") if notes is None else notes,previous,work,reads)
        if runtime(FORGE)!=implementation:
            raise ValueError("Forge changed during update")
        fresh=Atlas(base,reads)
        result=compare(index,fresh,prediction,incremental=not full)
        audit=result["edits"]
        ok=audit["ok"] and audit["complete"]
        work.update(worldDiffPlans=2 if full else 0,
                    auditZones=[index.get("overview")["zones"],summary["zones"]]
                    if full or summary["edits"] or index.get("overview")["edits"] else [])
        result.update(index=str(dest),ok=ok,work=work,
                      scope="global plan, full diff" if full else "global plan, changed root families; terrain excluded")
        if "draft" in index.hashes:
            checked_draft(index)
            result["history"]="new snapshot only, verify original draft before transferring its record"
        if not ok:
            result["next"]="review edit conflicts before use, run diff --details or rebuild from an adopted record"
            summary["reviewRequired"]=True
            hashes=fresh.hashes.copy()
            raw=encode(summary)
            (base/"atlas/overview").write_bytes(raw)
            hashes["overview"]=digest(raw)
            seal(base,hashes,implementation)
        return result


def checks(index,filters,config):
    if set(config)-{"group","maxRoots","required","connected"}:
        raise ValueError("checks: group, maxRoots, required or connected")
    group=config.get("group","batch")
    if group not in ("zone","batch","asset","rule"):
        raise ValueError("invalid group")
    rows=list(index.query(**filters))
    counts=Counter(str(r[group]) for r in rows)
    issues=[]
    if "maxRoots" in config:
        for k,n in counts.items():
            if n>config["maxRoots"]:
                issues.append(dict(level="risk",group=k,count=n))
    if "required" in config:
        ids={node["id"] for r in rows for node in r["nodes"]}
        for key in config["required"]:
            if key not in ids:
                issues.append(dict(level="error",missingInSelection=key))
    for a,b in config.get("connected",[]):
        graph=index.get("catalog")["roads"]
        if a not in graph or b not in graph:
            issues.append(dict(level="error",missingRoad=[a,b]))
            continue
        seen=set()
        pending=[a]
        while pending:
            k=pending.pop()
            if k in seen:
                continue
            seen.add(k)
            if graph[k]["contacts"] is None:
                issues.append(dict(level="unknown",coverage="road cell budget"))
                break
            pending.extend(set(graph[k]["contacts"])-seen)
        else:
            if b not in seen:
                issues.append(dict(level="risk",noPavedConnection=[a,b]))
    return dict(roots=len(rows),group=group,groups=len(counts),largest=counts.most_common(5),
                issues=brief(dict(items=issues))["items"],scope="selected roots; road graph global",
                unchecked=["character clearance","navigation","mesh","visibility","aesthetics"])


def selector(args):
    for key in ("batch","rule","asset","road"):
        if getattr(args,key):
            return key,getattr(args,key)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    commands=p.add_subparsers(dest="cmd",required=True)
    make=commands.add_parser("index")
    make.add_argument("plan",type=Path)
    make.add_argument("dest",type=Path)
    make.add_argument("--notes",type=Path)
    for op in ("overview","query","impact","diff","check","edit","verify","update","pack"):
        sub=commands.add_parser(op,help={
            "edit":"unique query to independent local draft, --full for full adoption",
            "pack":"build independent pack v1 files, optionally reuse a checked pack set",
            "verify":"replay a draft chain with full planning and accept",
            "diff":"full comparison, --local only for ancestor to later draft",
            "update":"plan globally, reuse unchanged layout shards or --full",
        }.get(op,op))
        sub.add_argument("folder",type=Path)
        if op=="overview":
            group=sub.add_mutually_exclusive_group()
            group.add_argument("--region",nargs="?",const="",help="list regions, or inspect batches in a given region")
            for key in ("batch","road","zone"):
                group.add_argument("--"+key)
        if op in ("impact","diff","update"):
            group=sub.add_mutually_exclusive_group(required=op=="impact")
            for key in ("batch","rule","asset","road"):
                group.add_argument("--"+key)
        if op=="diff":
            sub.add_argument("after",type=Path)
            sub.add_argument("--details",type=Path)
            sub.add_argument("--local",action="store_true",help="compare snapshots on one local edit chain without full audit")
        if op=="update":
            sub.add_argument("plan",type=Path)
            sub.add_argument("--notes",type=Path)
            sub.add_argument("--full",action="store_true")
        if op in ("edit","verify","update","pack"):
            sub.add_argument("dest",type=Path)
        if op=="pack":
            sub.add_argument("--reuse",type=Path,metavar="OLD")
        if op=="edit":
            sub.add_argument("--full",action="store_true")
            sub.add_argument("--params",required=True)
        if op in ("query","check","edit"):
            for key in ("batch","region","zone","name","status"):
                sub.add_argument("--"+key)
            sub.add_argument("--near",type=float,nargs=3,metavar=("X","Z","R"))
        if op in ("query","edit"):
            group=sub.add_mutually_exclusive_group()
            group.add_argument("--id")
            group.add_argument("--under")
        if op in ("query","overview"):
            sub.add_argument("--offset",type=int,default=0)
            sub.add_argument("--limit",type=int,default=3)
        if op=="check":
            sub.add_argument("--config",type=Path)
    a=p.parse_args()
    if a.cmd in ("query","overview") and (not 1<=a.limit<=100 or a.offset<0):
        raise ValueError("expected limit 1..100 and nonnegative offset")
    start=time.perf_counter()
    if a.cmd=="index":
        with staging(a.dest) as base:
            result=compile_index(base,a.plan,load(a.notes) if a.notes else {})
            result=dict(index=str(a.dest),scope="full plan and all layouts",zones=result["zones"],
                        roots=result["roots"],storedBytes=sum(v.stat().st_size for v in base.rglob("*") if v.is_file()))
    else:
        index=Atlas(a.folder)
        filters={k:v for k,v in vars(a).items() if k in ("batch","region","zone","id","near","under","name","status") and v is not None}
        if a.cmd in ("edit","verify","update") and index.get("overview").get("reviewRequired"):
            raise ValueError("review edit conflicts and re-index an approved plan first")
        if a.cmd=="pack":
            result=pack(index,a.dest,a.reuse)
        elif a.cmd=="update":
            result=update(index,a.plan,a.dest,selector(a),load(a.notes) if a.notes else None,a.full)
        elif a.cmd=="overview":
            result=overview(index,a)
        elif a.cmd=="query":
            result=page(hits(index,filters),a.offset,a.limit)
        elif a.cmd=="verify":
            result=verify(index,a.dest)
        elif a.cmd=="edit":
            result=(verify if a.full else edit)(index,a.dest,filters,a.params)
        elif a.cmd=="impact":
            result=brief(impact(index,*selector(a)))
            result["scope"]="current direct dependencies; new positions, cascading avoidance and seam changes unknown"
        elif a.cmd=="diff":
            if a.local and a.after.is_file():
                raise ValueError("--local requires two snapshots")
            if a.after.is_file():
                trial=forge("land",a.after,"--preflight")
                if not trial["ok"]:
                    result=dict(ok=False,proposedPlan=trial,scope="planning failed; no placement comparison")
                else:
                    with TemporaryDirectory() as temp:
                        new=Path(temp)/"fresh"
                        compile_index(new,a.after,{})
                        result=compare(index,Atlas(new),selector(a),a.details)
            else:
                result=compare(index,Atlas(a.after),selector(a),a.details,local=a.local)
        else:
            result=checks(index,filters,load(a.config) if a.config else {})
        result["read"]=index.cost()
    result["ms"]=round(1000*(time.perf_counter()-start),2)
    print(encode(result).decode())


if __name__=="__main__":
    try:
        main()
    except (ValueError,KeyError,IndexError,TypeError,OSError) as e:
        print(encode(dict(ok=False,error=str(e))).decode())
        sys.exit(1)
