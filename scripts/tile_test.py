"""Check projected areas after both OBJ and packed terrain reach world space."""
import json
import math
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, obj, read, run, save


def cli(*args):
    return json.loads(run(*args))


def area(a, b, c):
    return ((b[2]-a[2])*(c[0]-a[0])-(b[0]-a[0])*(c[2]-a[2]))/2


def tile_pack(path):
    doc = read(path)
    row, = doc["instances"]
    mesh = read(path.parent / doc["meshes"][row["mesh"]])
    p, idx = mesh["positions"], mesh["indices"]
    vertices = [tuple(p[i+j]+row["position"][j] for j in range(3)) for i in range(0,len(p),3)]
    return vertices, [idx[i:i+3] for i in range(0,len(idx),3)]


def check(d, name, width, depth, nx, nz, cols, rows, x, z):
    # A sloping plane has a known height at every possible seam and clip.
    heights = [[.08*width*i/nx+.12*depth*j/nz for i in range(nx+1)] for j in range(nz+1)]
    plan = dict(format=1,seed=199,scene=[],assets=[],land=dict(terrain=heights),
                zones=dict(width=width,depth=depth,columns=cols,rows=rows,position=[x,1,z]))
    source = d / (name+".json")
    save(source,plan)
    world = Path(cli("world-plan",source,d/name)["world"])
    total, faces = 0, 0
    for zone in read(world)["zones"]:
        key = zone["id"]
        path = Path(cli("world-pack",world,d/(name+"-pack"),key)["pack"])
        vertices, triangles = tile_pack(path)
        origin = zone["position"]
        xyz = [[v[j]+origin[j] for j in range(3)] for v in vertices]
        assert all(abs(y-1-.08*(u-x)-.12*(v-z)) < 1e-8 for u,y,v in xyz)
        sizes = [area(*(xyz[i] for i in tri)) for tri in triangles]
        assert min(sizes)>width/nx*depth/nz*1e-12, (key,min(sizes))
        assert math.isclose(sum(sizes),zone["width"]*zone["depth"],rel_tol=1e-8)
        total += sum(sizes)
        faces += len(sizes)
        if name in ("high", "diag"):
            target = d / (name+"-obj")
            cli("world-build",world,target,key)
            points, indices = obj(target/key)
            local = [area(*(points[i-1] for i in tri)) for tri in indices]
            assert len(local)==len(sizes) and min(local)>width/nx*depth/nz*1e-12
            assert math.isclose(sum(local),sum(sizes),rel_tol=1e-8)
    assert math.isclose(total,width*depth,rel_tol=2e-9)
    print("OK  terrain",name,cols*rows,"tiles",faces,"faces",total,"m2")


def sliver(d):
    # A real cut 0.1 micrometre past a lattice vertex must survive even
    # though its smallest triangle is well below 1e-12 square metres.
    tile = dict(x=[1.0000001,1,0],z=[1,1,0],heights=[[0]*3,[0]*3],roads=[])
    src = d/"clip.json"
    save(src,dict(format=1,seed=8,assets=[dict(id="ground",source="forge/terrain@1",params=dict(tile=tile))],
                  scene=[dict(id="test",asset="ground")]))
    path = Path(cli("pack",src,d/"clip")["pack"])
    vertices, triangles = tile_pack(path)
    sizes = [area(*(vertices[i] for i in tri)) for tri in triangles]
    assert 4.9e-15 < min(sizes) < 5.1e-15 and abs(sum(sizes)-1.0000001)<1e-14
    print("OK  preserved real small cut",min(sizes),"m2")


if __name__ == "__main__":
    subprocess.run(["moon","build","--target","native","--debug"],cwd=ROOT,check=True)
    with TemporaryDirectory() as tmp:
        dest = Path(tmp)
        for args in [
            ("fine",.0033,.0037,5,5,3,2,0,0),
            ("small",.0125,.0183,4,12,7,3,-1.03,9.2),
            ("oblique",18.7,10.1,13,9,7,3,-3.1,4.7),
            ("shift",64.3,33.7,18,12,3,2,-123.4,331.1),
            ("high",72.23,210.27,15,18,6,3,3388.77,6081.1),
            ("diag",72.23,210.27,15,15,6,6,3388.77,6081.1),
            ("tinyhigh",.0125,.0183,4,12,7,3,88017.1,-32003.1),
        ]:
            check(dest,*args)
        sliver(dest)
