"""Local, opt-in measurements for reference crops and explicitly mapped plans."""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps


def read_json(path):
    def unique(pairs):
        obj = {}
        for key, value in pairs:
            if key in obj:
                raise ValueError(f"duplicate JSON field {key}")
            obj[key] = value
        return obj
    return json.loads(path.read_bytes(), object_pairs_hook=unique)


def write_json(path, doc):
    with path.open("x", encoding="utf8") as f:
        json.dump(doc, f, indent=2, ensure_ascii=False, allow_nan=False)
        f.write("\n")


def local_image(source):
    if not isinstance(source, str) or "://" in source or not Path(source).is_file():
        raise ValueError(f"expected a local image file, got {source!r}")
    with Image.open(source) as im:
        if getattr(im, "n_frames", 1) != 1:
            raise ValueError("choose a single image frame")
        return ImageOps.exif_transpose(im).convert("RGBA")


def palette(image, include):
    # A histogram of RGB bins, ordered by population. Each representative
    # is the mean of the original pixels in the bin, not a material estimate.
    rgb = np.asarray(image)[:, :, :3][include].astype(np.int32)
    if not len(rgb):
        raise ValueError("no visible foreground pixels")
    bins = (rgb // 32) @ np.array([64, 8, 1], dtype=np.int32)
    counts = np.bincount(bins, minlength=512)
    colors = []
    for key in np.argsort(-counts, kind="stable")[:5]:
        if counts[key] == 0:
            break
        value = np.rint(rgb[bins == key].mean(axis=0)).astype(int)
        colors.append({"rgb": value.tolist(), "fraction": float(counts[key]/len(rgb))})
    return colors


def silhouette(pixels):
    height, width = pixels.shape
    y, x = np.nonzero(pixels)
    if not len(x):
        return {"pixels": 0, "fraction": 0, "box": None, "aspect": None}
    w, h = int(x.max()-x.min()+1), int(y.max()-y.min()+1)
    return {"pixels": len(x), "fraction": len(x)/(width*height),
            "box": [int(x.min()), int(y.min()), w, h], "aspect": w/h}


def measure(ref):
    role = ref.get("role", "reference")
    if role not in ("reference", "plan", "silhouette"):
        raise ValueError("role must be reference, plan or silhouette")
    image = local_image(ref.get("source"))
    width, height = image.size
    rect = ref.get("region")
    # Older free text regions describe intent only. Never guess pixel bounds.
    if isinstance(rect, str) or rect is None:
        rect = [0, 0, width, height]
    if not isinstance(rect, list) or len(rect) != 4 or any(type(n) is not int for n in rect):
        raise ValueError("region must be [x,y,width,height] in pixels")
    x, y, w, h = rect
    if min(x, y) < 0 or min(w, h) < 1 or x+w > width or y+h > height:
        raise ValueError(f"region {rect} outside {width} x {height}")
    box = (x, y, x+w, y+h)
    crop = image.crop(box)
    crop.info.clear()
    result = {"reference": ref, "size": [width, height], "crop": rect, "role": role}
    visible = np.asarray(crop)[:, :, 3] >= 128
    if "mask" in ref:
        if role != "reference":
            raise ValueError("a separate mask is only for a reference photo")
        mask = local_image(ref["mask"])
        if mask.size != image.size:
            raise ValueError("mask must align with the full oriented image")
        mask = mask.crop(box)
        visible &= (np.asarray(mask.convert("L")) >= 128) & (np.asarray(mask)[:, :, 3] >= 128)
        result["silhouette"] = silhouette(visible)
        crop.putalpha(Image.fromarray(visible.astype("uint8") * 255))
    if role in ("plan", "silhouette"):
        gray = Image.fromarray(np.where(visible, np.asarray(crop.convert("L")), 0).astype("uint8"))
        result["silhouette"] = silhouette(np.asarray(gray) >= 128)
        crop = gray.convert("RGBA")
    if role == "plan":
        cells = ref.get("cells")
        if not isinstance(cells, list) or len(cells) != 2 or any(
                type(n) is not int or not 1 <= n <= 128 for n in cells):
            raise ValueError("plan needs cells [columns,rows], each 1..128")
        if cells[0] > w or cells[1] > h:
            raise ValueError("plan has fewer source pixels than requested cells")
        result["grid"] = np.asarray(gray.resize(tuple(cells), Image.Resampling.BOX)).tolist()
        result["mapping"] = "top-left corner of local rectangle, columns +X, rows +Z"
    elif "cells" in ref:
        raise ValueError("only an explicit plan can drive a spatial grid")
    if role == "reference":
        result["palette"] = palette(crop, visible)
    return result, crop


def extract(intent, folder):
    refs = intent.get("references", [])
    if not isinstance(refs, list):
        raise ValueError("references must be an array")
    folder.mkdir()
    stats = []
    for i, ref in enumerate(refs):
        if not isinstance(ref, dict):
            raise ValueError(f"references[{i}] must be an object")
        if ref.get("role") == "note":
            stats.append({"role": "note", "reference": ref})
            continue
        try:
            result, crop = measure(ref)
        except (ValueError, OSError) as e:
            raise ValueError(f"references[{i}]: {e}") from e
        result["image"] = f"crop-{i+1}.png"
        crop.save(folder / result["image"])
        stats.append(result)
    write_json(folder / "measurements.json", stats)
    return stats


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("intent", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    extract(read_json(args.intent), args.output)
    print(args.output / "measurements.json")
