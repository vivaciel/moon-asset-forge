"""Directed fit of two declared mesh instances. Coordinates and gaps in metres."""
import argparse
import json
from pathlib import Path

import numpy as np

if __package__:
    from .observe import Scene, read
    from .perspective import unit, vector
else:
    from observe import Scene, read
    from perspective import unit, vector

EPS = 1e-8
MAX_TESTS = 16000000
MAX_PAIRS = 200000


def projected_faces(node, origin, axes):
    positions, _, _, faces = node.mesh
    vertices = np.einsum("ij,kj->ik", positions, node.pose[:3, :3]) + (node.pose[:3, 3] - origin)
    p = (np.einsum("ij,kj->ik", vertices, axes))[faces]
    # Exclude zero-area projections. Only regions with common positive
    # transverse area can support an axial joint.
    normals = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    area = np.linalg.norm(normals, axis=1)
    if (area <= 1e-18).any():
        raise ValueError("degenerateTriangle")
    valid = np.flatnonzero(abs(normals[:, 2]) > 1e-10 * area)
    if not len(valid):
        raise ValueError("edgeOnFaces")
    return valid, p[valid]


def cross2(a, b):
    return a[..., 0]*b[..., 1] - a[..., 1]*b[..., 0]


def on_plane(p, tri):
    """Return interpolated heights and barycentric containment of 2D points."""
    a = tri[:, 0:1]
    e, f = tri[:, 1:2] - a, tri[:, 2:3] - a
    det = cross2(e, f)
    q = p - a[:, :, :2]
    u, v = cross2(q, f)/det, cross2(e, q)/det
    weights = np.stack((u, v, 1-u-v), axis=2)
    return a[:, :, 2] + e[:, :, 2]*u + f[:, :, 2]*v, weights


def overlap(a, b):
    """Each height is affine over a triangle. Gap extrema on the shared
    projection are at contained vertices or crossings of projected edges."""
    xy, uv = a[:, :, :2], b[:, :, :2]
    _, w = on_plane(xy, b)
    _, h = on_plane(uv, a)
    # Separating-axis test on both projected triangles. Disallow mere
    # point/edge tangency. The 2D boxes are only used to narrow candidates.
    shared = (w.max(1).min(1) > 1e-10) & (h.max(1).min(1) > 1e-10)
    ex, eu = np.roll(xy, -1, axis=1) - xy, np.roll(uv, -1, axis=1) - uv
    d = uv[:, None] - xy[:, :, None]
    det = cross2(ex[:, :, None], eu[:, None])
    valid = abs(det) > 1e-18
    safe = np.where(valid, det, 1)
    s = cross2(d, eu[:, None])/safe
    t = cross2(d, ex[:, :, None])/safe
    valid &= (s >= 0) & (s <= 1) & (t >= 0) & (t <= 1)
    points = xy[:, :, None] + np.where(valid, s, 0)[..., None]*ex[:, :, None]
    points = np.concatenate((xy, uv, points.reshape(-1, 9, 2)), axis=1)
    valid = np.concatenate((w.min(2) >= -1e-10, h.min(2) >= -1e-10,
                            valid.reshape(-1, 9)), axis=1) & shared[:, None]
    z1, w1 = on_plane(points, a)
    z2, w2 = on_plane(points, b)
    # Recheck both triangles, including nearly parallel edge pairs.
    valid &= (w1.min(2) >= -1e-10) & (w2.min(2) >= -1e-10)
    gaps = z2-z1
    # Negative signed overlap alone does not prove actual intersection.
    hits = (valid & (gaps <= EPS)).any(1) & (valid & (gaps >= -EPS)).any(1)
    minimum = np.where(valid, gaps, np.inf)
    i, j = np.unravel_index(minimum.argmin(), minimum.shape)
    return (minimum[i, j], i, np.r_[points[i, j], z1[i, j]], np.r_[points[i, j], z2[i, j]],
            np.flatnonzero(hits))


def measure(base, part, axis):
    direction = unit(np.einsum("ij,j->i", base.pose[:3, :3], axis))
    transverse = unit(np.cross(direction, np.eye(3)[abs(direction).argmin()]))
    axes = np.array([transverse, np.cross(direction, transverse), direction])
    origin = base.pose[:3, 3]
    ia, a = projected_faces(base, origin, axes)
    ib, b = projected_faces(part, origin, axes)
    if len(a)*len(b) > MAX_TESTS:
        raise ValueError("faceBudget")
    lo, hi = b[:, :, :2].min(1), b[:, :, :2].max(1)
    best, witness, contact, tested = np.inf, None, None, 0
    step = max(1, 65536//len(b))
    for start in range(0, len(a), step):
        p = a[start:start+step, :, :2]
        x, y = np.nonzero(((p.max(1)[:, None] > lo) & (hi > p.min(1)[:, None])).all(2))
        tested += len(x)
        if tested > MAX_PAIRS:
            raise ValueError("pairBudget")
        x += start
        for i in range(0, len(x), 2048):
            u, v = x[i:i+2048], y[i:i+2048]
            gap, j, at, facing, hits = overlap(a[u], b[v])
            if gap < best:
                best = gap
                witness = dict(baseFace=int(ia[u[j]]), partFace=int(ib[v[j]]),
                               basePoint=(origin + np.einsum("i,ij->j", at, axes)).tolist(),
                               partPoint=(origin + np.einsum("i,ij->j", facing, axes)).tolist())
            if len(hits) and contact is None:
                contact = [int(ia[u[hits[0]]]), int(ib[v[hits[0]]])]
    if witness is None:
        raise ValueError("noSharedProjection")
    return dict(axisWorld=direction.tolist(), gap=round(float(best), 12) or 0.0,
                witness=witness, contactFaces=contact, testedPairs=tested)


def check(scene, spec):
    fields = {"base", "part", "axis", "minGap", "maxGap"}
    if not isinstance(spec, dict) or set(spec)-fields:
        raise ValueError("expected base, part, optional axis, minGap and maxGap")
    a, b = spec["base"], spec["part"]
    if not all(isinstance(s, str) and s for s in (a, b)) or a == b:
        raise ValueError("expected two distinct instance paths")
    axis = vector(spec.get("axis", [0, 1, 0]))
    if np.linalg.norm(axis) < 1e-12:
        raise ValueError("axis must be nonzero")
    low, high = vector([spec.get("minGap", 0), spec.get("maxGap", 0)], 2)
    if low > high:
        raise ValueError("minGap exceeds maxGap")
    row = dict(base=a, part=b, axis=axis.tolist(), minGap=low, maxGap=high)
    for key in (a, b):
        if key not in scene.table:
            return dict(row, status="unknown", reason="missingInstance", target=key)
        node = scene.table[key]
        for parent in node.chain:
            if scene.table[parent].missing:
                return dict(row, status="unknown", reason="missingResource", target=parent,
                            resource=scene.table[parent].missing)
        if node.mesh is None:
            return dict(row, status="unknown", reason="selectMeshChild", target=key)
    try:
        row.update(measure(scene.table[a], scene.table[b], axis))
    except ValueError as err:
        return dict(row, status="unknown", reason=str(err))
    gap = row["gap"]
    if gap <= EPS and row["contactFaces"] is None:
        return dict(row, status="unknown", reason="noSurfaceIntersection")
    if gap > high + EPS:
        return dict(row, status="fail", reason="tooFar")
    if gap < low - EPS:
        return dict(row, status="fail", reason="tooClose")
    return dict(row, status="pass", reason="inRange")


def assembly(packs, spec):
    """Check only explicit pairs. Both ok and complete are required."""
    if (not isinstance(spec, dict) or set(spec) != {"checks"} or
            not isinstance(spec["checks"], list) or not spec["checks"]):
        raise ValueError("expected a nonempty checks array")
    scene = packs if isinstance(packs, Scene) else Scene(packs)
    rows = [check(scene, item) for item in spec["checks"]]
    return dict(ok=all(r["status"] == "pass" for r in rows),
                complete=all(r["status"] != "unknown" for r in rows),
                scope="declared mesh pairs, base-local axis", unit="m", tolerance=EPS, checks=rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("packs", type=Path, nargs="+")
    parser.add_argument("--checks", type=Path, required=True)
    args = parser.parse_args()
    try:
        with np.errstate(over="raise", invalid="raise", divide="raise"):
            print(json.dumps(assembly(args.packs, read(args.checks)), ensure_ascii=False, allow_nan=False))
    except (OSError, ValueError, KeyError, TypeError, ArithmeticError, AttributeError) as err:
        parser.error(str(err))


if __name__ == "__main__":
    main()
