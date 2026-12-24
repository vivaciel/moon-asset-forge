"""Build local contact sheets from a focus-options index and its actual OBJs."""
import argparse
import os
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageOps

from preview import LIGHT, frame, load, render
from references import extract, read_json, write_json


def cameras(objects, view):
    if not isinstance(view, dict) or "eye" not in view or set(view) - {"scope", "eye", "width", "center"}:
        raise ValueError("each view needs eye and optionally scope, width and center")
    points = np.concatenate([o.vertices for o in objects])
    camera = frame(points, view["eye"], 4/3)
    camera.update(view)
    return camera, frame(points, LIGHT, 1)


def snapshot_refs(intent, folder, snapshot):
    if not snapshot:
        return extract(intent, folder)
    stats = read_json(snapshot / "measurements.json")
    if [item["reference"] for item in stats] != intent.get("references", []):
        raise ValueError("reference snapshot and round intent disagree")
    folder.mkdir()
    for i, item in enumerate(stats):
        if item["role"] != "note":
            name = f"crop-{i+1}.png"
            if item["image"] != name:
                raise ValueError("invalid crop name")
            (folder / name).write_bytes((snapshot / name).read_bytes())
    write_json(folder / "measurements.json", stats)
    return stats


def font_source():
    for path in ("/System/Library/Fonts/Hiragino Sans GB.ttc",
                 "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
                 "C:/Windows/Fonts/msyh.ttc"):
        if Path(path).is_file():
            return path
    return None


def sheet(out, index, original, entries, refs, views, number):
    # One page holds the unchanged original plus up to three alternatives.
    width, gap, margin = 1920, 16, 36
    columns = len(entries)+1
    tile = min(740, (width-2*margin-gap*(columns-1))//columns)
    width = tile*columns+gap*(columns-1)+2*margin
    ref_cols = min(3, width//480)
    header = 102 + ((len(refs)+ref_cols-1)//ref_cols)*142
    photo_h = tile*3//4
    image = Image.new("RGB", (width, header+112+(photo_h+46)*len(views)+68), "#f3f0e9")
    draw = ImageDraw.Draw(image)
    font = font_source()
    ink, accent, subtle = "#172f35", "#086c69", "#405b5c"

    def text(x, y, size, value, limit, color=ink):
        face = ImageFont.truetype(font, size) if font else ImageFont.load_default(size=size)
        value = str(value).replace("\n", " ")[:250]
        if not font:
            value = value.encode("ascii", "replace").decode()
        if draw.textlength(value, font=face) > limit:
            while value and draw.textlength(value+"...", font=face) > limit:
                value = value[:-1]
            value += "..."
        draw.text((x,y), value, font=face, fill=color)

    def tr(zh, en):
        return zh if font else en

    draw.rectangle((0,0,width,80),fill=ink)
    text(margin,16,32,tr("方案对照", "Study")+"   /   "+index["target"],width-570,"white")
    text(width-472,27,18,f"SEED   {index['seed']}     /     OBJ     /     {number:02d}",450,"#bbded7")
    for i, ref in enumerate(refs):
        box_w = (width-2*margin+gap)//ref_cols
        x, y = margin+i%ref_cols*box_w, 96+i//ref_cols*142
        draw.rectangle((x,y,x+box_w-gap,y+126),fill="white")
        with Image.open(out/"references"/ref["image"]) as source:
            method = Image.Resampling.NEAREST if ref["role"] != "reference" else Image.Resampling.LANCZOS
            thumb = ImageOps.contain(source.convert("RGBA"), (196,106), method=method)
            px, py = x+10+(196-thumb.width)//2, y+(126-thumb.height)//2
            image.paste(thumb,(px,py),thumb)
            draw.rectangle((px-1,py-1,px+thumb.width,py+thumb.height),outline="#9cadac")
        x += 220
        limit = box_w-250
        text(x,y+12,16,f"REF {i+1:02d}  /  {ref['role'].upper()}",limit,accent)
        text(x,y+41,19,ref["reference"].get("borrow","") if font else str(ref["crop"]),limit)
        if "palette" in ref:
            for k, color in enumerate(ref["palette"]):
                draw.rectangle((x+40*k,y+85,x+40*k+35,y+107),fill=tuple(color["rgb"]))
        else:
            shape = ref["silhouette"]
            ratio = f"{shape['aspect']:.2f}" if shape["aspect"] else "?"
            legend = tr("白格占比","White") if ref["role"] == "plan" else tr("轮廓占比","Mask")
            text(x,y+82,17,f"{legend} {shape['fraction']:.1%}   /   {ratio} W:H",limit,subtle)
    for i, item in enumerate([original]+entries):
        x = margin+i*(tile+gap)
        y = header
        text(x,y,23,item["title"],tile,accent if i else ink)
        cost = item["sceneTriangles"]
        cost_text = f"{cost:,}" if cost is not None else "?"
        text(x,y+39,19,tr("选区", "Local")+f" {item['triangles']:,}    /    "+tr("场景","Scene")+" "+cost_text,tile)
        if i:
            info = (f"Δ {item['delta']:+,}    ·    " + tr("变动","Touched") +
                    f" {item['added']+item['changed']+item['removed']}    ·    " +
                    tr("保留覆盖","Kept")+f" {len(item['preserved'])}")
            if item["movedEdits"]:
                info += tr("    移位 ","    Moved ")+str(len(item["movedEdits"]))
        else:
            info = tr("原始几何与顶点色","Original geometry and vertex colours")
        text(x,y+74,17,info,tile,subtle)
        for j, view in enumerate(views):
            y = header+112+j*(photo_h+46)
            tag = tr("场景","Context") if view["scope"] == "context" else tr("选区","Selection")
            text(x,y,16,f"{j+1:02d}    {tag}    /    {view['width']:.2f} m",tile,subtle)
            with Image.open(out/item["images"][j]) as photo:
                image.paste(photo.resize((tile,photo_h),Image.Resampling.LANCZOS),(x,y+32))
    footer = tr("每行共用正交机位与光向。参考范围由作者指定，未求解照片透视。",
                "Orthographic views locked per row. No photo perspective matching.")
    if index["rejected"]:
        footer += tr("    已拒绝 ","    Rejected  ") + str(len(index["rejected"]))+"  /  index.json"
    text(margin,image.height-52,18,footer,width-2*margin,subtle)
    name = f"board-{number}.png"
    image.save(out/name)
    return name


def build(batch, out, views_file=None, snapshot=None):
    index = read_json(batch/"index.json")
    options = index["candidates"]
    if not options:
        raise ValueError("no accepted candidates")
    rounds = [batch/o["round"] for o in options]
    intent = read_json(rounds[0]/"intent.json")
    stats = read_json(rounds[0]/"report.json")
    original = {"title":"原稿  /  Original" if font_source() else "Original",
                "triangles":stats["selection"]["before"]["triangles"],
                "sceneTriangles":stats["context"]["before"]["triangles"],"images":[]}
    for opt, folder in zip(options, rounds):
        if read_json(folder/"intent.json") != intent:
            raise ValueError("inconsistent reference intent")
        opt["title"] = opt["id"] + ("   /   "+opt["label"] if font_source() and opt["label"] != opt["id"] else "")
        opt["images"] = []
    scopes = {"selection": ("base","preview")}
    if original["sceneTriangles"] is not None:
        scopes["context"] = ("before","after")
    default = [{"scope": s, "eye": [0.39,0.88,1]} for s in scopes]
    views = read_json(views_file) if views_file else intent.get("views",default)
    if not isinstance(views,list) or not views:
        raise ValueError("expected at least one view")
    # Keep explicit camera requests strict. An inherited intent can be shared
    # between full-scene and layout-only batches.
    if views_file is None and "context" not in scopes:
        views = [v for v in views if not isinstance(v, dict) or v.get("scope") != "context"] or default
    for i, view in enumerate(views):
        if not isinstance(view, dict):
            raise ValueError(f"invalid view {i}")
        scope = view.get("scope","selection")
        if scope == "context" and scope not in scopes:
            raise ValueError(f"--views[{i}]: --layout has no context OBJ, use selection views only")
        if not isinstance(scope, str) or scope not in scopes:
            raise ValueError(f"views[{i}]: unavailable scope {scope}, choose from {', '.join(scopes)}")
    out.mkdir()
    refs = snapshot_refs(intent, out/"references", snapshot)
    actual = []
    for i, view in enumerate(views):
        scope = view.get("scope","selection")
        before, after = scopes[scope]
        paths = [rounds[0]/before/"scene.obj"] + [folder/after/"scene.obj" for folder in rounds]
        objects = [load(path) for path in paths]
        camera, light = cameras(objects, dict(view,scope=scope))
        actual.append(camera)
        for j, (model, record) in enumerate(zip(objects,[original]+options)):
            name = f"view-{i+1}-{j}.png"
            render(model,camera,light).save(out/name)
            record["images"].append(name)
    write_json(out/"views.json",actual)
    shown = [r for r in refs if "image" in r]
    pages = [sheet(out,index,original,options[i:i+3],shown,actual,i//3+1)
             for i in range(0,len(options),3)]
    write_json(out/"board.json",dict(index, batch=os.path.relpath(batch,out), original=original, pages=pages, intent=intent,
                                     views=actual, measurements=refs))
    return pages


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("batch",type=Path)
    parser.add_argument("output",type=Path)
    parser.add_argument("--views",type=Path)
    parser.add_argument("--refs",type=Path,help="snapshot previously produced by references.py")
    args = parser.parse_args()
    try:
        for page in build(args.batch,args.output,args.views,args.refs):
            print(args.output/page)
    except ValueError as error:
        parser.error(str(error))
