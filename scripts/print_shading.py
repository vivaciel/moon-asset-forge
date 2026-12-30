"""Optional OBJ print preview. Palette choice and lighting are independent inputs."""
import numpy as np

if __package__:
    from .print_profiles import art_profile, settings
else:
    from print_profiles import art_profile, settings


def rgb(value):
    return np.array(list(bytes.fromhex(value[1:])), dtype=float)


def palette(path, *, plain=False):
    colors, finish = art_profile(path)
    paint = {k: rgb(v) for k, v in colors.items()}
    if finish and not plain:
        paint["print"] = finish
    return paint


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
    mix = paint.get("print", {}).get("source")
    if mix is not None:
        return np.clip(out * (0.89 + .13 * weight[:, None]) * (1-mix) + mix * rgb, 0, 255)
    return np.clip(out * (0.89 + .13 * weight[:, None]) + .05 * (rgb - out), 0, 255)


def contour(depth, ids, normals, rim=None, *, line=True, pixel=False):
    """Front-side discontinuities and sharp creases, skipping triangle seams."""
    marks = np.zeros(depth.shape, np.float32) if line else None
    for axis in (0, 1):
        for step in ((1,) if pixel else (1, 2)):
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


def contact(depth, x, y, normal):
    """Sample occluders above the tangent plane, ignoring distant surfaces."""
    h, w = depth.shape
    z = depth[y, x]
    total = np.zeros_like(z)
    for radius in (w / 380, w / 120):
        for angle in np.arange(8) * np.pi / 4:
            dx, dy = round(radius*np.cos(angle)), round(radius*np.sin(angle))
            inside = (x+dx >= 0) & (x+dx < w) & (y+dy >= 0) & (y+dy < h)
            dz = depth[(y+dy).clip(0,h-1), (x+dx).clip(0,w-1)] - z
            active = inside & (np.abs(dz) < w/45)
            dz[~active] = 0
            rise = normal[:,0]*dx + normal[:,1]*dy + normal[:,2]*dz
            above = np.maximum(0, rise / np.sqrt(dx*dx+dy*dy+dz*dz+1) - .06)
            total += active * above * (1-np.abs(dz)*45/w)
    return np.minimum(1, total/5)


def paint_pixels(out, ids, depth, normals, strengths, paint, options, samples,
                 *, axes=None, span=None, protected=None, elevation=None):
    """Shade visible fragments of the original mesh directly in the OBJ rasterizer."""
    paper, ink, shade = ((paint[k] for k in ("paper", "ink", "shade")) if paint is not None
                         else (np.array([247, 245, 238]), np.array([39, 29, 51]), np.array([55, 52, 87])))
    out[:] = paper
    style = (paint or {}).get("print", {})
    h, w = depth.shape
    if "sky" in style:
        top, bottom = map(rgb, style["sky"])
        side = (.24 * (2*np.arange(w)/w-1)**2)[:, None]
        for row in range(h):
            y = 2*row/h-1
            end = top if y < 0 else bottom
            out[row] = np.rint(paper + (end-paper)*y*y + (top-paper)*side*(1-y*y))
    ramp = np.array([rgb(v) for v in style.get("layers", [])])
    pixel = "pixel" in style
    view = np.einsum("ij,kj->ik", normals, axes) if "contact" in style or "edgeLight" in style else None
    line = options["line"]
    relief = options.get("relief", 0)
    rim = np.zeros(depth.shape, np.float32) if relief else None
    edges = contour(depth, ids, normals, rim, line=line, pixel=pixel) if line or relief else None
    rng = np.random.default_rng(41)
    steps = options["bands"] - 1
    for block, mask, index, visible, base, points in samples:
        y, x = np.where(mask)
        y += block.start
        facing = np.round(strengths[index] * steps) / steps
        if style:
            screen = np.where((x+y) % 2, .22, -.22) if pixel else 0
            facing = np.floor(strengths[index]*steps + screen + .5)/steps
        light = (.33 + .67 * facing) * visible
        dark = (1 - light) * options["shadow"]
        # A fine diagonal screen remains in the shadows, with clean lights.
        grid = np.cos(.59 * x + .31 * y) + np.cos(.59 * y - .31 * x)
        dots = options["dots"] * (grid > .65) * dark
        tint = dark + dots
        dry = 0
        if style.get("brush") or style.get("cut"):
            # Project onto the dominant plane in model space. Marks follow
            # the object through camera changes, including on its sides.
            nx, ny, nz = np.abs(normals[index]).T
            u = np.where((ny <= .72) & (nx > nz), points[:,2], points[:,0])/span
            v = np.where(ny > .72, points[:,2], points[:,1])/span
            wave = np.sin(71*u+17*v) + .4*np.sin(139*u)
            stroke = np.sin(1360*v+158*u+wave)
            dry = np.sin(94*u+167*v+wave) + .5*stroke
            tint *= 1 + style.get("brush",0)*dry*.12
            tint *= 1 + style.get("cut",0)*np.where(stroke>.68, -.42, .09)
        tint = tint[:, None]
        tone = base * (1.06 - .89 * tint) + shade * (.71 * tint)
        if relief:
            accent = relief * rim[block][mask]
            # Lift only the lit side. Darken in the local hue on the other side.
            tone += (255 - tone) * (np.maximum(accent, 0) * (.36 + .64 * light))[:, None]
            tone *= (1 + .54 * np.minimum(accent, 0))[:, None]
        if line:
            edge = (line * edges[block][mask])[:, None]
            if style.get("brush"):
                edge *= (1-style["brush"]*np.maximum(0,.42+dry*.39))[:,None]
            tone += (ink - tone) * edge
        if len(ramp):
            dist = np.clip(.5-1.6*depth[y,x]/w,0,1)
            if style.get("height") and elevation[1] > elevation[0]:
                height = (points[:,1]-elevation[0])/(elevation[1]-elevation[0])
                dist += style["height"]*(height-dist)
            shift = style.get("separation",0)*(np.maximum(0,normals[index,1])-.64)
            pos = np.clip(dist+shift,0,1)*(len(ramp)-1)
            lo = pos.astype(int)
            layer = ramp[lo]+(ramp[np.ceil(pos).astype(int)]-ramp[lo])*(pos-lo)[:,None]
            if style.get("height"):
                layer *= 1-style["height"]*(.28*tint + (.42*edge if line else 0))
            change = (layer-tone)*style["blend"]
            if protected is not None:
                change[protected[index]] = 0
            tone += change
        if style.get("contact"):
            tone *= (1-style["contact"]*contact(depth,x,y,view[index]))[:,None]
        if style.get("edgeLight"):
            glow = (1-np.minimum(1,np.abs(view[index,2])))**3*(.25+.75*visible*strengths[index])
            tone += (255-tone)*(style["edgeLight"]*glow)[:,None]
        if style.get("valley") and elevation[1] > elevation[0]:
            level = (points[:,1]-elevation[0])/(elevation[1]-elevation[0])
            f = np.clip(1.05-3.1*level+.015*dry, 0, 1)
            fade = np.clip(.5-1.6*depth[y,x]/w, 0, 1)
            # The air between hills settles over low, open surfaces.
            # Leave upright faces readable near the camera.
            cover = .38 + .62*np.maximum(0, normals[index,1])
            fog = style["valley"]*f*f*(3-2*f)*(.58+.38*cover+.04*fade)
            fog *= .59 + .41*np.maximum(cover, fade)
            if protected is not None:
                fog[protected[index]] = 0
            tone += (paper-tone)*fog[:,None]
        out[block][mask] = np.clip(tone, 0, 255)
        if options["grain"]:
            texture = rng.uniform(-1, 1, (*mask.shape, 1)) * 255 * options["grain"]
            out[block] = np.clip(out[block] + texture, 0, 255)
    if style.get("defocus"):
        far = depth < -.08*w
        if protected is not None:
            far[ids >= 0] &= ~protected[ids[ids >= 0]]
        defocus(out, depth, far, max(1, int(w*style["defocus"]/120+.5)))


def defocus(image, depth, far, radius):
    """Two separable box passes. Near samples never bleed into the far plane."""
    for axis in (1, 0):
        rows, d, mask = (np.swapaxes(a, 1, axis) for a in (image, depth, far))
        coord = np.arange(rows.shape[1])
        start = np.maximum(0, coord-radius)
        end = np.minimum(rows.shape[1], coord+radius+1)

        def sums(values):
            acc = np.pad(values.cumsum(axis=1, dtype=np.int32), ((0, 0), (1, 0)))
            return acc[:,end]-acc[:,start]

        for i in range(0, len(rows), 96):
            block = slice(i, i+96)
            active = mask[block]
            weight = np.clip((-d[block]/image.shape[1]-.08)*7, 0, 1)*active
            count = np.maximum(sums(active), 1)
            for channel in range(3):
                values = rows[block,:,channel]
                average = sums(values*active)/count
                values[:] = np.rint(values + weight*(average-values))
