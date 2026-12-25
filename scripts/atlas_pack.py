"""Independent sets of pack v1 files for immutable Atlas snapshots."""
import json
import re

if __package__:
    from .atlas_cache import digest, encode, inspect, stamp
else:
    from atlas_cache import digest, encode, inspect, stamp


# The producer is the native executable. Bump this contract if the inputs
# passed to world-pack or the equivalence check change.
OPTIONS = dict(schema=1, command="world-pack", packVersion=1, style=None, draftGeometry=False)
EVIDENCE = "atlas-pack.json"


def zone_name(key):
    if not re.fullmatch("[a-z0-9_-]{1,80}",key):
        raise ValueError("invalid pack zone name")
    return "pack-"+key+".json"


def snapshot_inputs(index,implementation):
    # Read each template once, as part of full Atlas integrity validation.
    world=None
    def visit(name,raw):
        nonlocal world
        if name=="world.json":
            # Preserve ordering and signed zero in edits and transforms.
            world=json.loads(raw,parse_int=lambda n:-0.0 if n=="-0" else int(n))
        elif name.startswith("zones/"):
            template=json.loads(raw)
            if template.get("seedScope")!="shared" or any("ref" in a for a in template["assets"]):
                raise ValueError("expected frozen zone template: "+name)

    checked=inspect(index,implementation,full=True,visit=visit)
    if not world or set(world)!={"format","seed","zones"}:
        raise ValueError("changed or unsupported snapshot world")
    inputs={}
    for spec in world["zones"]:
        key=spec["id"]
        zone_name(key)
        recipe=spec["recipe"]
        if key in inputs or recipe!="zones/"+key+".json":
            raise ValueError("inconsistent snapshot zone "+key)
        inputs[key]=dict(recipe=index.hashes[recipe],
                         zone=digest(encode([world["format"],world["seed"],spec])))
    if not inputs or set(inputs)!=set(index.get("catalog")["zones"]) or len(inputs)!=index.get("overview")["zones"]:
        raise ValueError("inconsistent snapshot zone set")
    return inputs,checked


def manifest_meshes(raw,key):
    pack=json.loads(raw)
    if pack["packVersion"]!=1 or pack["zone"]["id"]!=key:
        raise ValueError("invalid pack for "+key)
    meshes=pack["meshes"]
    for name,path in meshes.items():
        if not re.fullmatch("m[0-9a-f]{1,16}",name) or path!="meshes/"+name+".json":
            raise ValueError("invalid mesh reference in "+key)
    if {row["mesh"] for row in pack["instances"] if "mesh" in row}!=set(meshes):
        raise ValueError("incomplete mesh table for "+key)
    return meshes.values()


def recover(old,base,current,actions,work):
    """Validate every old file, copying only the still referenced subset."""
    if old.is_symlink() or (old/"meshes").is_symlink():
        raise ValueError("unexpected directory link in old pack")

    def read(name,expected=None):
        path=old/name
        stamp(path)
        raw=path.read_bytes()
        work["oldBytesRead"]+=len(raw)
        if expected is not None and digest(raw)!=expected:
            raise ValueError("changed old pack: "+name)
        return raw

    def copy(name,raw):
        # The exact bytes just verified, never a link or a second read.
        with (base/name).open("xb") as f:
            f.write(raw)
        work["copiedBytes"]+=len(raw)

    previous=json.loads(read(EVIDENCE))
    if not isinstance(previous,dict) or previous.pop("checksum",None)!=digest(encode(previous)) or previous["options"]!=OPTIONS:
        raise ValueError("changed or unsupported old pack evidence")
    needed=set()
    seen=set()
    for key,entry in previous["zones"].items():
        filename=zone_name(key)
        checksum=entry["manifest"]
        if not isinstance(checksum,str):
            raise ValueError("missing manifest digest for "+key)
        raw=read(filename,checksum)
        paths=manifest_meshes(raw,key)
        seen.update(paths)
        if key not in current["zones"]:
            actions[key]="removed"
            continue
        row=current["zones"][key]
        if previous["runtime"]!=current["runtime"]:
            actions[key]="runtime"
        elif row["input"]!=entry["input"]:
            actions[key]="input"
        else:
            actions[key]="reused"
            row["manifest"]=checksum
            needed.update(paths)
            copy(filename,raw)
    if set(previous["meshes"])!=seen:
        raise ValueError("inconsistent old pack mesh evidence")
    for name in sorted(seen):
        checksum=previous["meshes"][name]
        if not isinstance(checksum,str):
            raise ValueError("missing mesh digest for "+name)
        raw=read(name,checksum)
        if name in needed:
            current["meshes"][name]=checksum
            copy(name,raw)


def produce_packs(index,base,old,implementation,forge):
    inputs,checked=snapshot_inputs(index,implementation)
    draft="draft" in index.hashes
    base.mkdir()
    (base/"meshes").mkdir()
    current=dict(options=OPTIONS,runtime=implementation,snapshot=index.top["manifest"],
                 draft=draft,zones={k:dict(input=v) for k,v in inputs.items()},meshes={})
    actions=dict.fromkeys(inputs,"new" if old else "fresh")
    work=dict(worldPackCalls=0,nativeInputBytes=0,oldBytesRead=0,copiedBytes=0,
              generatedBytes=0,instances=0,encoded=0,reusedEncodings=0,createdMeshes=0)
    if old:
        recover(old,base,current,actions,work)
    reports={}
    for key,row in current["zones"].items():
        if actions[key]=="reused":
            continue
        # Even namespace/about handling can trigger project discovery. Use
        # an empty project root: all definitions must be local to this zone.
        out=forge("world-pack",(index.base/"world.json").absolute(),base.absolute(),key,cwd=base)
        work["worldPackCalls"]+=1
        work["nativeInputBytes"]+=checked["world.json"][2]+checked["zones/"+key+".json"][2]
        work["instances"]+=out["instances"]
        work["encoded"]+=out["encoded"]
        work["reusedEncodings"]+=out["reused"]
        work["createdMeshes"]+=out["created"]
        reports[key]={k:v for k,v in out.items() if k!="pack"}
        raw=(base/zone_name(key)).read_bytes()
        work["generatedBytes"]+=len(raw)
        row["manifest"]=digest(raw)
        for path in manifest_meshes(raw,key):
            # world-pack checks exact file content on a shared prototype.
            if path not in current["meshes"]:
                mesh=(base/path).read_bytes()
                work["generatedBytes"]+=len(mesh)
                current["meshes"][path]=digest(mesh)
    current["meshes"]=dict(sorted(current["meshes"].items()))
    current["checksum"]=digest(encode(current))
    (base/EVIDENCE).write_bytes(encode(current))
    rebuilt=[k for k in inputs if actions[k]!="reused"]
    reused=[k for k in inputs if actions[k]=="reused"]
    removed=[k for k in actions if actions[k]=="removed"]
    work.update(packsRebuilt=len(rebuilt),packsReused=len(reused))
    return dict(actions=actions,generated=reports,work=work,rebuilt=rebuilt,reused=reused,removed=removed)
