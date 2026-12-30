"""可选示例。把普通配方的带色网格交给 Python，给每个三角形留一个可回查的实例 ID。"""
import json
from pathlib import Path
import sys


def apply(row, point):
    # 米制右手系，+Y 朝上，前方 -Z。先缩放，再按 XYZW 四元数旋转，最后平移。
    a, b, c = (v * s for v, s in zip(point, row["scale"]))
    x, y, z, w = row["rotation"]
    u, v, t = 2*(y*c-z*b), 2*(z*a-x*c), 2*(x*b-y*a)
    dx, dy, dz = row["position"]
    return (a+w*u+y*t-z*v+dx, b+w*v+z*u-x*t+dy, c+w*t+x*v-y*u+dz)


def load(path):
    path = Path(path)
    data = json.loads(path.read_bytes())
    if data["packVersion"] != 1 or data["zone"] or any(r.get("external") for r in data["instances"]):
        raise ValueError("此例只读单配方内置网格。分区和外部资源见 docs/pack.md")
    rows = {r["id"]: r for r in data["instances"]}
    meshes, points, colors, faces, owner = {}, [], [], [], []
    for key, row in rows.items():
        mesh_id = row.get("mesh")
        if not mesh_id:
            continue
        if mesh_id not in meshes:
            file = (path.parent / data["meshes"][mesh_id]).resolve()
            if path.parent.resolve() not in file.parents or file.suffix != ".json":
                raise ValueError("网格文件不在包内")
            meshes[mesh_id] = json.loads(file.read_bytes())
        mesh = meshes[mesh_id]
        start = len(points)
        chain = [row]
        while chain[-1]["parent"]:
            if len(chain) >= len(rows):
                raise ValueError("实例父级出现循环")
            chain.append(rows[chain[-1]["parent"]])
        for p in zip(*[iter(mesh["positions"])]*3):
            for ancestor in chain:
                p = apply(ancestor, p)
            points.append(p)
        colors.extend(zip(*[iter(mesh["colors"])]*3))  # 0..1 sRGB，未乘材质底色
        for tri in zip(*[iter(mesh["indices"])]*3):
            faces.append(tuple(start+i for i in tri))
            owner.append(key)
    return points, colors, faces, owner


if __name__ == "__main__":
    points, colors, faces, owner = load(sys.argv[1])
    # 接上一个外部三角形。若渲染器重排了三角形，owner 也要按同一顺序重排。
    n = len(points)
    points.extend([(0, 0, 1), (1, 0, 1), (0, 1, 1)])
    colors.extend([(1, .55, .12)]*3)
    faces.append((n, n+1, n+2))
    owner.append(None)
    face = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    print(json.dumps(dict(triangle=face, id=owner[face], vertices=len(points),
                          triangles=len(faces)), ensure_ascii=False))
