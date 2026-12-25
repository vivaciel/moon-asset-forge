"""Integrity and independent local copies for immutable planning snapshots."""
from hashlib import sha256
import json
import os
from pathlib import Path
from shutil import copyfile
import stat
import sys
from tempfile import TemporaryDirectory
from contextlib import contextmanager


def encode(obj):
    return json.dumps(obj,ensure_ascii=False,separators=(",",":"),allow_nan=False).encode()


def digest(raw):
    return sha256(raw).hexdigest()


def runtime(binary):
    return dict(schema=2,forge=digest(binary.read_bytes()))


def location(base,key):
    path=Path(key)
    if path.is_absolute() or ".." in path.parts or ("/" in key and not key.startswith("zones/")):
        raise ValueError("invalid snapshot path "+key)
    return (base if key.endswith(".json") else base/"atlas")/key


def stamp(path):
    # Local cache, not authentication. ctime also changes on replacement
    # or restoration of mtime. A copy on another machine falls back to hashes.
    s=path.lstat()
    if not stat.S_ISREG(s.st_mode):
        raise ValueError("expected regular snapshot file "+str(path))
    return [s.st_dev,s.st_ino,s.st_size,s.st_mtime_ns,s.st_ctime_ns]


def seal(base,hashes,implementation):
    cache=base/"atlas"
    stamps=encode({k:stamp(location(base,k)) for k in hashes})
    manifest=encode(hashes)
    (cache/"manifest").write_bytes(manifest)
    (cache/"stamps").write_bytes(stamps)
    (cache/"root").write_bytes(encode(dict(overview=hashes["overview"],manifest=digest(manifest),
                                          stamps=digest(stamps),runtime=implementation)))


def inspect(index,implementation,full=False,*,visit=None):
    if index.top.get("runtime")!=implementation or "stamps" not in index.top:
        raise ValueError("old index or changed Forge runtime, run index again from plan.json")
    for path in (index.base/"zones",index.base/"atlas"):
        if path.is_symlink():
            raise ValueError("unexpected snapshot directory link "+str(path))
    raw=index.read(index.base/"atlas/stamps")
    if digest(raw)!=index.top["stamps"]:
        raise ValueError("changed snapshot stamps, rebuild index")
    stamps=json.loads(raw)
    if set(stamps)!=set(index.hashes) or index.top["overview"]!=index.hashes["overview"]:
        raise ValueError("inconsistent snapshot manifest")
    checked={}
    for k,h in index.hashes.items():
        path=location(index.base,k)
        s=stamp(path)
        index.stats+=1
        if full or visit is not None or s!=stamps[k]:
            raw=index.read(path)
            if digest(raw)!=h:
                raise ValueError("snapshot changed, rebuild index: "+k)
            if visit is not None:
                visit(k,raw)
        checked[k]=s
    return checked


def clone(source,dest):
    # clonefile creates a separate inode and uses copy-on-write on APFS.
    if sys.platform=="darwin":
        import ctypes
        if ctypes.CDLL(None).clonefile(os.fsencode(source),os.fsencode(dest),0)==0:
            return True
    copyfile(source,dest)
    return False


def carry(index,base,changes,checked,implementation):
    (base/"zones").mkdir()
    (base/"atlas").mkdir()
    hashes=index.hashes.copy()
    cost=dict(clonedBytes=0,copiedBytes=0,metadataFiles=len(checked))
    for k,s in checked.items():
        path=location(index.base,k)
        if k not in changes:
            copied=clone(path,location(base,k))
            cost["clonedBytes" if copied else "copiedBytes"]+=s[2]
        index.stats+=1
        if stamp(path)!=s:
            raise ValueError("snapshot changed during edit: "+k)
    for k,raw in changes.items():
        location(base,k).write_bytes(raw)
        hashes[k]=digest(raw)
    seal(base,hashes,implementation)
    return cost


def destination(dest,*sources):
    if dest.exists() or dest.is_symlink():
        raise ValueError("choose a new directory")
    for source in sources:
        if source.resolve() in dest.resolve().parents:
            raise ValueError("choose a directory outside the source snapshot")


@contextmanager
def staging(dest,*sources):
    destination(dest,*sources)
    with TemporaryDirectory(dir=dest.parent) as temp:
        base=Path(temp)/"index"
        yield base
        destination(dest,*sources)
        base.rename(dest)
