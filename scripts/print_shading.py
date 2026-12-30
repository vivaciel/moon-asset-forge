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


def lattice():
    # Integer permutation shared with the Node preview.
    grid = np.arange(65536, dtype=np.uint32)
    for shift in (7,16):
        grid = (grid ^ (grid >> shift))*np.uint32(0x45d9f3b)
    return ((grid ^ (grid >> 16)).astype(np.float32)/2147483648.-1).reshape(256,256)


GRAIN = lattice()


def noise(x, y):
    i, j = np.floor(x).astype(np.int32), np.floor(y).astype(np.int32)
    u, v = x-i, y-j
    a, b = i & 255, (i+1) & 255
    k, l = j & 255, (j+1) & 255
    return ((GRAIN[k,a]*(1-u)+GRAIN[k,b]*u)*(1-v)
            + (GRAIN[l,a]*(1-u)+GRAIN[l,b]*u)*v)


def paper_texture(x, y, width, style):
    u, v = x/width, y/width
    light = 0
    if style.get("fiber"):
        flecks = noise(u*521,v*514)+.6*noise(u*1251,v*1148)
        thread = noise(u*14,v*570)+noise(u*622,v*21)
        light = style["fiber"]*(22*flecks+10*thread+11*noise(u*22,v*33)+8*noise(u*86,v*62))
    if style.get("haze"):
        fog = noise(6*u,2*v)+.31*noise(16*u,7*v)+.13*noise(31*u,19*v)
        distance = (u-.63)**2+(v-.41)**2
        light += style["haze"]*(47*fog-171*distance+12*noise(841*u,822*v))
    return light


def strokes(points, span, ny, valley):
    x,y,z = points.T/span
    u,v = x+.26*z, y+.17*z
    fold = noise(19*u,16*v)+.28*noise(49*u,32*v)
    drag = u+.027*fold+.004*noise(90*u,72*v)
    dry = noise(drag*294,v*26)+.48*noise(drag*836,v*119)
    vein = noise(54*u,168*v+5*fold)
    slope = 1-.87*np.maximum(0,ny)**5
    pool = slope*(.56*fold+.43*dry+.35*vein)
    deposit = slope*np.maximum(0,1-np.abs(dry+.22)*6)*np.maximum(0,vein+.43)
    cloud = 0
    if valley:
        wind = noise(x*9,z*7)
        cloud = noise(x*19,z*46+3*wind)+.55*noise(x*53,z*112+5*wind)+.68*wind
    return dry, pool, deposit, cloud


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
    textured = style.get("fiber") or style.get("haze")
    if textured and "sky" in style:
        for start in range(0,h,96):
            block = slice(start,start+96)
            y,x = np.where(ids[block] < 0)
            y += start
            tex = paper_texture(x,y,w,style)
            out[y,x] = np.rint(np.clip(out[y,x]+tex[:,None],0,255))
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
            screen = np.where((x+y) % 2, .072, -.072) if pixel else 0
            facing = np.floor(strengths[index]*steps + screen + .5)/steps
        light = (.33 + .67 * facing) * visible
        dark = (1 - light) * options["shadow"]
        # A fine diagonal screen remains in the shadows, with clean lights.
        grid = np.cos(.59 * x + .31 * y) + np.cos(.59 * y - .31 * x)
        dots = options["dots"] * (grid > .65) * dark
        tint = dark + dots
        dry = pool = cloud = 0
        marks = style.get("brush") or style.get("pigment")
        if marks:
            dry, pool, deposit, cloud = strokes(points,span,normals[index,1],style.get("valley"))
            tint *= 1 + style.get("brush",0)*dry*.12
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
                dist += style["height"]*(height-dist)+style.get("pigment",0)*(.143*pool+.054*dry)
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
        fade = np.clip(.5-1.6*depth[y,x]/w, 0, 1)
        if marks:
            pressure = marks*(1-.52*fade)
            if protected is not None:
                pressure[protected[index]] = 0
            tone += (pressure*(32*pool-55*deposit))[:,None]
            if style.get("brush"):
                wash = style["brush"]*np.maximum(0,.38-pool)*.38
                if protected is not None:
                    wash[protected[index]] = 0
                tone += (paint["ground"]-tone)*wash[:,None]
        if style.get("contact"):
            tone *= (1-style["contact"]*contact(depth,x,y,view[index]))[:,None]
        if style.get("edgeLight"):
            glow = (1-np.minimum(1,np.abs(view[index,2])))**3*(.25+.75*visible*strengths[index])
            tone += (255-tone)*(style["edgeLight"]*glow)[:,None]
        if style.get("valley") and elevation[1] > elevation[0]:
            level = (points[:,1]-elevation[0])/(elevation[1]-elevation[0])
            f = np.clip(1.03-2.84*level+.21*cloud+.064*dry, 0, 1)
            # The air between hills settles over low, open surfaces.
            # Leave upright faces readable near the camera.
            cover = .38 + .62*np.maximum(0, normals[index,1])
            fog = style["valley"]*f*f*(3-2*f)*(.58+.38*cover+.04*fade)
            fog *= .59 + .41*np.maximum(cover, fade)
            if protected is not None:
                fog[protected[index]] = 0
            tone += (paper-9+np.asarray(12*cloud).reshape(-1,1)-tone)*fog[:,None]
        if textured:
            grain = paper_texture(x,y,w,style)
            if style.get("haze"):
                grain *= fade*fade
            tone += grain[:,None]
        out[block][mask] = np.clip(tone, 0, 255)
        if options["grain"]:
            texture = rng.uniform(-1, 1, (*mask.shape, 1)) * 255 * options["grain"]
            out[block] = np.clip(out[block] + texture, 0, 255)
    if style.get("defocus"):
        far = depth < -.08*w
        if protected is not None:
            far[ids >= 0] &= ~protected[ids[ids >= 0]]
        defocus(out, depth, far, max(1, int(w*style["defocus"]/120+.5)))

    if style.get("glow"):
        scatter(out, ids, style["glow"])


def scatter(image, ids, gain):
    """Scatter only from bright surfaces that won the depth test."""
    h,w = ids.shape
    step = max(1,int(w/200+.5))
    rows,cols = (h+step-1)//step,(w+step-1)//step
    energy = image[:,:,0].astype(np.float32)+image[:,:,1]-338
    energy[ids<0] = 0
    field = np.pad(np.clip(energy/100,0,1), ((0,rows*step-h),(0,cols*step-w)))
    field = field.reshape(rows,step,cols,step).mean(axis=(1,3))
    source = np.pad(field,9)
    light = np.zeros_like(field)
    for b in range(-9,10):
        for a in range(-9,10):
            light += source[9+b:9+b+rows,9+a:9+a+cols]*(.42/(1+.37*(a*a+b*b))**2)
    if light.any():
        from PIL import Image
        # Bilinear interpolation of cell centres, cropped to the visible area.
        f = np.asarray(Image.fromarray(light).resize((cols*step,rows*step),Image.Resampling.BILINEAR))[:h,:w]
        weight = gain*f/(1+f)
        for c in range(3):
            channel = image[:,:,c]
            channel[:] = np.rint(channel+(255-channel)*weight)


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
