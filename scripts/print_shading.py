"""Optional OBJ print preview. Palette choice and lighting are independent inputs."""
import json
import math
import re

import numpy as np


def profile(path, kind, keys):
    doc = json.loads(path.read_bytes())
    if not isinstance(doc, dict) or doc.get("format") != f"forge-{kind}@1":
        raise ValueError(f"{path}: expected a forge-{kind}@1 profile")
    data = doc.get("palette" if kind == "art" else "settings")
    if not isinstance(data, dict) or set(data) != set(keys):
        raise ValueError(f"{path}: expected keys {', '.join(keys)}")
    return data


def palette(path):
    keys = "paper ink dark wood ground leaf red gold light shade".split()
    data = profile(path, "art", keys)
    if not all(isinstance(v, str) and re.fullmatch("#[0-9a-fA-F]{6}", v) for v in data.values()):
        raise ValueError(f"{path}: use #RRGGBB colors")
    return {k: np.array(list(bytes.fromhex(v[1:])), dtype=float) for k, v in data.items()}


def settings(path):
    keys = "bands line dots grain shadow".split()
    data = profile(path, "render", keys)
    if type(data["bands"]) is not int or not 2 <= data["bands"] <= 8:
        raise ValueError(f"{path}: bands must be an integer in 2..8")
    for k in keys[1:]:
        v = data[k]
        if type(v) not in (int, float) or not math.isfinite(v) or not 0 <= v <= 1:
            raise ValueError(f"{path}: {k} must be in 0..1")
    return data


def color_blocks(colors, paint):
    """Assign a limited set of inks from RGB families. No asset or scene IDs."""
    if paint is None:
        return colors
    rgb = colors.astype(float)
    r, g, b = rgb.T
    value = r * .28 + g * .58 + b * .14
    out = np.broadcast_to(paint["wood"], rgb.shape).copy()
    out[value > 146] = paint["ground"]
    out[(g > r * 1.05) | (b > r * 1.1)] = paint["leaf"]
    out[(r > 165) & (r > g * 1.95)] = paint["red"]
    out[(r > 198) & (g > 124) & (b < g * .62)] = paint["gold"]
    out[(value < 70) & (b < 96)] = paint["dark"]
    out[(r > 175) & (g > 90) & (g < 130) & (b < 82)] = paint["wood"] * .46 + paint["gold"] * .54
    out[value > 211] = paint["light"]
    # Keep small variations between related parts, including darker trim.
    weight = np.clip((value - 72) / 90, -.9, 1.)
    return np.clip(out * (0.89 + .13 * weight[:, None]) + .05 * (rgb - out), 0, 255)


def contour(depth, ids, normals):
    """Front-side discontinuities and sharp creases, skipping triangle seams."""
    marks = np.zeros(depth.shape, np.float32)
    for axis in (0, 1):
        for step in (1, 2):
            start = (slice(step, None), slice(None))
            end = (slice(None, -step), slice(None))
            if axis == 1:
                start, end = start[::-1], end[::-1]
            for front, back in [(start, end), (end, start)]:
                a, b = ids[front], ids[back]
                mask = (a >= 0) & (a != b)
                y, x = np.where(mask)
                gap = depth[front][y, x] - depth[back][y, x]
                kink = (normals[a[y, x]] * normals[b[y, x]]).sum(axis=1) < .58
                edge = np.where(gap > step * 3.5, 1., np.where((gap >= 0) & kink, .52, 0.))
                marks[front][y, x] = np.maximum(marks[front][y, x], edge * (1 if step == 1 else .72))
    return marks


def paint_pixels(out, ids, depth, normals, strengths, paint, options, samples):
    """Shade visible fragments of the original mesh directly in the OBJ rasterizer."""
    paper, ink, shade = ((paint[k] for k in ("paper", "ink", "shade")) if paint is not None
                         else (np.array([247, 245, 238]), np.array([39, 29, 51]), np.array([55, 52, 87])))
    out[:] = paper
    line = options["line"]
    edges = contour(depth, ids, normals) if line else None
    rng = np.random.default_rng(41)
    steps = options["bands"] - 1
    for block, mask, index, visible, rgb in samples:
        facing = np.round(strengths[index] * steps) / steps
        light = (.33 + .67 * facing) * visible
        dark = (1 - light) * options["shadow"]
        y, x = np.where(mask)
        y += block.start
        # A fine diagonal screen remains in the shadows, with clean lights.
        grid = np.cos(.59 * x + .31 * y) + np.cos(.59 * y - .31 * x)
        dots = options["dots"] * (grid > .65) * dark
        tint = (dark + dots)[:, None]
        tone = rgb * (1.06 - .89 * tint) + shade * (.71 * tint)
        if line:
            edge = (line * edges[block][mask])[:, None]
            tone += (ink - tone) * edge
        out[block][mask] = np.clip(tone, 0, 255)
        if options["grain"]:
            texture = rng.uniform(-1, 1, (*mask.shape, 1)) * 255 * options["grain"]
            out[block] = np.clip(out[block] + texture, 0, 255)
