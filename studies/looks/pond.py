"""07 渡船样例。按固定的正交机位把倒影和浮叶烘进水面顶点色。"""

import math
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from print_shading import noise
from preview import raster


def c(rgb):
    return np.array(list(bytes.fromhex(rgb)), float)


def blend(a, b, t):
    return a + (b - a) * np.clip(t, 0, 1)[..., None]


def colors(p, cs):
    arr = np.array([c(v) for v in cs])
    x = np.clip(p, 0, 1) * (len(arr) - 1)
    return blend(arr[x.astype(int)], arr[np.ceil(x).astype(int)], x % 1)


def quant(t, n):
    return np.floor(np.clip(t, 0, 1) * n + 0.5) / n


def add_pond(model, parts, stones, eye, out):
    raw = model.read_text()
    verts = np.array([[float(s) for s in row.split()[1:]] for row in raw.splitlines() if row.startswith("v ")])
    tris = np.array([[int(s) - 1 for s in row.split()[1:]] for row in raw.splitlines() if row.startswith("f ")])
    M = 390
    # Regular water mesh in a horizontal basis, sampled independently of the picture resolution.
    v, u = np.mgrid[-7.9 : 7.9 : complex(0, M), -6.4 : 6.4 : complex(0, M)]
    ax, ay, az = eye
    ratio = -ax / az
    h = math.hypot(1, ratio)
    x = (u - v * ratio) / h
    z = (v + u * ratio) / h
    S = 0.048
    # Cast mirrored rays from the surface into the model above it.
    p = verts[:, :3].copy()
    p[:, 0] += (p[:, 1] - S) * ax / ay
    p[:, 2] += (p[:, 1] - S) * az / ay
    u0 = (p[:, 0] + ratio * p[:, 2]) / h
    v0 = (p[:, 2] - ratio * p[:, 0]) / h
    R = 900
    _, ids, weights = raster(
        np.array([(u0 + 6.4) * (R - 1) / 12.8, (v0 + 7.9) * (R - 1) / 15.8, -p[:, 1]]).T, tris, R, R
    )
    reflection = np.einsum("ijk,ijkl->ijl", weights, verts[tris[ids], 3:] * 255)
    reflection[ids < 0] = 0
    # Waterline distances in metres. The keel outline is pitched by -90 degrees.
    keel = parts["keel"]
    outline = np.array(keel["outline"]) * [1, -1] + keel["at"][::2]
    dist = np.full_like(x, 1e6)
    for a, b in zip(outline, np.roll(outline, -1, axis=0)):
        d = b - a
        t = np.clip(((x - a[0]) * d[0] + (z - a[1]) * d[1]) / (d @ d), 0, 1)
        dist = np.minimum(dist, np.hypot(x - a[0] - t * d[0], z - a[1] - t * d[1]))
    rocks = np.minimum.reduce([np.hypot(x - a, z - b) - r for a, b, r in stones])
    pier = parts["pier"]
    shore = np.hypot(
        np.maximum(0, x - pier["at"][0] - pier["size"][0] / 2),
        np.maximum(z - pier["at"][2] - pier["size"][2] / 2, 0),
    )
    broad = noise(1.25 * u + 19, 0.74 * v + 3)
    swell = noise(u * 0.91 + 0.26 * broad, 3.2 * v + 0.62 * broad)
    ripple = noise(u * 2.5 + 0.26 * swell, v * 10 + 0.49 * broad)
    fine = noise(u * 5.5, v * 25 + 1.5 * swell)
    glint = 0.46 * ripple + 0.44 * fine + 0.29 * swell
    slope = 0.024 * swell + 0.009 * ripple + 0.003 * fine
    bridge = np.minimum(rocks, shore)
    surf = np.minimum(rocks, dist)

    def mirror(col, amount, scale, tint):
        du = scale * (0.111 * ripple + 0.064 * fine + 0.11 * swell)
        dv = scale * (0.16 * swell + 0.09 * fine + 0.053 * ripple)
        tx = np.rint((u + du + 6.4) * (R - 1) / 12.8).clip(0, R - 1).astype(int)
        ty = np.rint((v + dv + 7.9) * (R - 1) / 15.8).clip(0, R - 1).astype(int)
        ref = reflection[ty, tx]
        return blend(col, ref * np.array(tint), (ids[ty, tx] >= 0) * amount)

    def foam(col, amount, white):
        # Flecks and interrupted bands cling to the local waterline.
        d = surf + 0.05 * ripple + 0.035 * fine
        lace = (
            (d < 0.088 + 0.05 * swell)
            | ((abs(d - 0.21 - 0.05 * swell) < 0.03) & (glint > 0.01))
            | ((d < 0.38) & (fine > 0.78))
        )
        return blend(col, c(white), lace * amount)

    def light(col, spots, tone):
        return blend(col, c(tone), np.clip((spots - 0.46) * 7, 0, 1))

    t = 0.37 - 0.03 * v + 0.2 * broad + 0.095 * swell + 0.042 * ripple + 0.23 * np.exp(-bridge * 0.71)
    col = colors(quant(t, 9), ["082338", "093d4a", "166562", "428573", "8abb86", "d7de91"])
    col = mirror(col, 0.84, 0.32, [0.53, 0.69, 0.64])
    col = light(col, glint - 0.16 + 0.29 * broad, "fff6bc")
    for a, b in [(-3.17, 1.91), (3.72, -2), (-1.71, 2.24), (2.8, 3.41)]:
        rr = np.hypot(x - a, z - b)
        rings = np.minimum(abs(rr - 0.72), abs(rr - 0.89))
        col = blend(col, c("bffab2"), 0.7 * (rings < 0.029) * (ripple > -0.21))
    # Scatter pads in small groups, excluding the hull, wharf and rocks.
    rng = np.random.default_rng(951)
    for a, b in [(-2.96, 2.51), (0.44, 4.45), (3.92, -1.97), (-0.64, -3.63)]:
        for j in range(9):
            xx = x - a - rng.normal() * 0.59
            zz = z - b - rng.normal() * 0.43
            radius = rng.uniform(0.115, 0.34)
            r = np.hypot(xx, zz)
            angle = np.arctan2(zz, xx) + rng.uniform(-3, 3)
            if np.any((r < radius + 0.08) & ((surf < 0.35) | (shore < 0.09))):
                continue
            leaf = (r < radius) & (np.cos(angle) < 0.89)
            col = blend(col, c("0b3f38"), (r < radius + 0.03) * 0.82)
            col = blend(col, c(["70ab3c", "abcb4c", "528e3e"][j % 3]), leaf * 1.0)
            col = blend(col, c("f8fe95"), leaf * (r > radius - 0.034) * (zz < 0) * 0.84)
            if j % 4 == 1:
                col = blend(col, c("ff9dad"), (r < 0.127 + 0.048 * np.cos(5 * angle)) * 1.0)
                col = blend(col, c("ffe8a8"), (r < 0.054) * 1.0)
    col = foam(col, 0.43, "b8eab5")
    dy = slope * 0.21
    data = np.dstack([x, dy + S, z, np.clip(col, 0, 255) / 255]).reshape(-1, 6)
    seq = np.arange(M * M).reshape(M, M)[:-1, :-1].ravel() + len(verts) + 1
    faces = np.concatenate((np.array([seq, seq + M, seq + 1]).T, np.array([seq + M, seq + M + 1, seq + 1]).T))
    with out.open("w") as w:
        w.write(raw + "\n")
        np.savetxt(w, data, fmt="v %.5f %.5f %.5f %.4f %.4f %.4f")
        np.savetxt(w, faces, fmt="f %d %d %d")
