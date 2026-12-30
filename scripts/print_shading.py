"""Optional OBJ print preview. Palette choice and lighting are independent inputs."""
import numpy as np

if __package__:
    from .print_profiles import palette as read_palette, settings
else:
    from print_profiles import palette as read_palette, settings


def palette(path):
    return {k: np.array(list(bytes.fromhex(v[1:])), dtype=float) for k, v in read_palette(path).items()}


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


def contour(depth, ids, normals, rim=None, *, line=True):
    """Front-side discontinuities and sharp creases, skipping triangle seams."""
    marks = np.zeros(depth.shape, np.float32) if line else None
    for axis in (0, 1):
        for step in (1, 2):
            start = (slice(step, None), slice(None))
            end = (slice(None, -step), slice(None))
            if axis == 1:
                start, end = start[::-1], end[::-1]
            for front, back, sign in [(start, end, 1), (end, start, -1)]:
                a, b = ids[front], ids[back]
                mask = (a >= 0) & (a != b)
                y, x = np.where(mask)
                gap = depth[front][y, x] - depth[back][y, x]
                kink = (normals[a[y, x]] * normals[b[y, x]]).sum(axis=1) < .58
                edge = np.where(gap > step * 3.5, 1., np.where((gap >= 0) & kink, .52, 0.))
                edge *= 1 if step == 1 else .72
                if line:
                    marks[front][y, x] = np.maximum(marks[front][y, x], edge)
                if rim is not None:
                    # Graphic light from the top left of the page. Select the
                    # strongest edge only, so corners don't get a double coat.
                    value = edge * sign * (0.83 if axis == 0 else 0.55)
                    old = rim[front][y, x]
                    rim[front][y, x] = np.where(np.abs(value) > np.abs(old), value, old)
    return marks


def paint_pixels(out, ids, depth, normals, strengths, paint, options, samples):
    """Shade visible fragments of the original mesh directly in the OBJ rasterizer."""
    paper, ink, shade = ((paint[k] for k in ("paper", "ink", "shade")) if paint is not None
                         else (np.array([247, 245, 238]), np.array([39, 29, 51]), np.array([55, 52, 87])))
    out[:] = paper
    line = options["line"]
    relief = options.get("relief", 0)
    rim = np.zeros(depth.shape, np.float32) if relief else None
    edges = contour(depth, ids, normals, rim, line=line) if line or relief else None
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
        if relief:
            accent = relief * rim[block][mask]
            # Lift only the lit side. Darken in the local hue on the other side.
            tone += (255 - tone) * (np.maximum(accent, 0) * (.36 + .64 * light))[:, None]
            tone *= (1 + .54 * np.minimum(accent, 0))[:, None]
        if line:
            edge = (line * edges[block][mask])[:, None]
            tone += (ink - tone) * edge
        out[block][mask] = np.clip(tone, 0, 255)
        if options["grain"]:
            texture = rng.uniform(-1, 1, (*mask.shape, 1)) * 255 * options["grain"]
            out[block] = np.clip(out[block] + texture, 0, 255)
