"""Small CPU rasterizer for Forge packs. Pixel centres, two-sided, opaque."""
import math

import numpy as np


def vector(values, size=3):
    v = np.asarray(values)
    if (v.shape != (size,) or v.dtype.kind not in "fiu" or not np.isfinite(v).all()
            or any(isinstance(n, bool) for n in values)):
        raise ValueError(f"expected {size} finite numbers")
    return v.astype(float)


def transform(row):
    x, y, z, w = vector(row["rotation"], 4)
    scale = vector(row["scale"])
    if (not math.isclose(x*x + y*y + z*z + w*w, 1, abs_tol=1e-6)
            or min(scale) <= 0 or not np.all(scale == scale[0])):
        raise ValueError(f'{row["id"]}: invalid rotation or scale')
    pose = np.eye(4)
    pose[:3, :3] = np.array([
        [1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)],
        [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)],
        [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)],
    ]) * scale
    pose[:3, 3] = vector(row["position"])
    return pose


def unit(v):
    norm = np.linalg.norm(v)
    if norm < 1e-12:
        raise ValueError("camera needs a direction and a nonparallel up vector")
    return v / norm


def camera(spec):
    fields = {"eye", "target", "up", "fov", "near", "width", "height", "name"}
    if not isinstance(spec, dict) or set(spec) - fields:
        raise ValueError("expected a single camera with eye, target, vertical fov, width and height")
    width, height = spec["width"], spec["height"]
    if (any(type(n) is not int or n < 1 for n in (width, height))
            or width * height > 2097152):
        raise ValueError("camera requires positive integer width, height up to 2 Mi pixels")
    fov, near = vector([spec["fov"], spec.get("near", .05)], 2)
    if not 0 < fov < 180 or near <= 0:
        raise ValueError("camera requires 0 < vertical fov < 180 and near > 0")
    eye = vector(spec["eye"])
    forward = unit(vector(spec["target"]) - eye)
    up = vector(spec.get("up", [0, 1, 0]))
    right = unit(np.cross(forward, up))
    # Positive depth, screen y downwards.
    axes = np.stack([right, np.cross(forward, right), forward])
    return eye, axes, height / (2 * math.tan(math.radians(fov) / 2)), near


def clip(tris, ids, near):
    """Clip in camera space, including vertex attributes, before dividing by z."""
    inside = tris[:, :, 2] >= near
    keep = inside.all(axis=1)
    extra, owners = [], []
    for i in np.flatnonzero(inside.any(axis=1) & ~keep):
        poly = []
        prev = tris[i, -1]
        for p in tris[i]:
            if (prev[2] >= near) != (p[2] >= near):
                q = prev + (p-prev) * ((near-prev[2]) / (p[2]-prev[2]))
                q[2] = near
                poly.append(q)
            if p[2] >= near:
                poly.append(p)
            prev = p
        for j in range(2, len(poly)):
            extra.append([poly[0], poly[j-1], poly[j]])
            owners.append(i)
    if extra:
        # Preserve input order for coplanar ties with unclipped triangles.
        order = np.concatenate([np.flatnonzero(keep), owners])
        rank = np.argsort(order, kind="stable")
        return np.concatenate([tris[keep], extra])[rank], ids[order[rank]]
    return tris[keep], ids[keep]


def on_screen(xy, width, height):
    """Separating axes of triangle vs viewport, independent of sample coverage."""
    box = np.array([width, height])
    hit = ((xy.max(axis=1) >= 0) & (xy.min(axis=1) <= box)).all(axis=1)
    for i in range(3):
        a = xy[:, i]
        edge = xy[:, i-1] - a
        n = edge[:, ::-1] * [-1, 1]
        side = ((xy[:, i-2]-a)*n).sum(axis=1)
        n[side < 0] *= -1
        hit &= ((np.where(n > 0, box, 0)-a)*n).sum(axis=1) >= 0
    return hit


def samples(xy, width, height):
    """Stream bounded batches of pixel centres inside projected triangles."""
    a, b, c = xy.transpose(1, 2, 0)
    e, f = b - a, c - a
    det = e[0]*f[1] - e[1]*f[0]
    lo = np.ceil(np.maximum(xy.min(axis=1)-.5, 0)).astype(int)
    hi = np.floor(np.minimum(xy.max(axis=1)-.5, [width-1, height-1])).astype(int)
    dx, dy = (hi-lo+1).T
    ends = np.cumsum(np.where(abs(det) > 1e-12, dx*dy, 0))
    for start in range(0, int(ends[-1]), 131072):
        k = np.arange(start, min(start+131072, ends[-1]))
        i = np.searchsorted(ends, k, side="right")
        offset = k - (ends[i] - dx[i]*dy[i])
        x = lo[i, 0] + offset % dx[i]
        y = lo[i, 1] + offset // dx[i]
        px, py = x+.5-a[0, i], y+.5-a[1, i]
        u = (px*f[1, i] - py*f[0, i])/det[i]
        v = (py*e[0, i] - px*e[1, i])/det[i]
        hit = (u >= -1e-10) & (v >= -1e-10) & (u+v <= 1+1e-10)
        yield i[hit], (y*width+x)[hit], np.stack([1-u-v, u, v], axis=1)[hit]


class Frame:
    def __init__(self, spec, groups, count, image):
        self.eye, self.axes, self.focal, self.near = camera(spec)
        self.width, self.height = spec["width"], spec["height"]
        size = self.width * self.height
        self.depth = np.zeros(size)  # reciprocal forward distance
        self.owner = np.full(size, -1, dtype=np.int32)
        self.ties = np.zeros(size, bool)
        self.rgb = np.full((size, 3), [189, 217, 231], dtype=np.uint8) if image else None
        self.past_near = np.zeros(count, bool)
        self.in_frame = np.zeros(count, bool)
        self.near_clipped = np.zeros(count, bool)
        self.screen_clipped = np.zeros(count, bool)
        self.masks = [(members, np.zeros(size, bool)) for members in groups]

    def draw(self, tris, ids):
        self.near_clipped[ids[(tris[:, :, 2] < self.near).any(axis=1)]] = True
        tris, ids = clip(tris, ids, self.near)
        self.past_near[ids] = True
        xy = tris[:, :, :2] * (self.focal / tris[:, :, 2:3])
        xy += [self.width/2, self.height/2]
        outside = (xy < 0) | (xy > [self.width, self.height])
        self.screen_clipped[ids[outside.any(axis=(1, 2))]] = True
        keep = on_screen(xy, self.width, self.height)
        if not keep.any():
            return
        tris, ids, xy = tris[keep], ids[keep], xy[keep]
        self.in_frame[ids] = True
        for i, pixels, weights in samples(xy, self.width, self.height):
            if not len(i):
                continue
            for members, mask in self.masks:
                mask[pixels[members[ids[i]]]] = True
            weights /= tris[i, :, 2]
            # Ignore roundoff between coplanar triangles (40 bits of precision).
            mantissa, exponent = np.frexp(weights.sum(axis=1))
            depth = np.ldexp(np.rint(mantissa * 2**40), exponent-40)
            nearer = depth > self.depth[pixels]
            np.maximum.at(self.depth, pixels, depth)
            # Resolve equal-depth overlaps deterministically, even across batches.
            at_front = depth == self.depth[pixels]
            wins = nearer & at_front
            dest, first = np.unique(pixels[wins], return_index=True)
            index = np.flatnonzero(wins)[first]
            self.owner[dest] = ids[i[index]]
            self.ties[dest] = False
            self.ties[pixels[at_front & (ids[i] != self.owner[pixels])]] = True
            if self.rgb is not None:
                linear = np.einsum("ij,ijk->ik", weights[index], tris[i[index], :, 3:])
                linear = np.clip(linear / depth[index, None], 0, 1)
                srgb = np.where(linear <= .0031308, 12.92*linear, 1.055*linear**(1/2.4)-.055)
                self.rgb[dest] = np.rint(srgb*255).astype(np.uint8)
