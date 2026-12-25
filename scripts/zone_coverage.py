"""Conservative zone coverage of watched pixels; no model loading or rasterization."""
import json
import re
from pathlib import Path

import numpy as np

if __package__:
    from .perspective import transform, vector
else:
    from perspective import transform, vector


def read(path):
    def unique(items):
        result = {}
        for key, value in items:
            if key in result:
                raise ValueError(f"{path}: duplicate field {key}")
            result[key] = value
        return result

    def invalid(value):
        raise ValueError(f"{path}: invalid JSON number {value}")

    return json.loads(Path(path).read_bytes(), object_pairs_hook=unique, parse_constant=invalid)


def _valid_seed(value):
    return type(value) in (int, float) and 0 <= value <= 2147483647 and int(value) == value


def _zone(row):
    """Input world.json uses a local [0,width] x [0,depth] rectangle."""
    fields = {"id", "recipe", "width", "depth", "position", "yaw", "scale", "seed", "edits", "refine"}
    name = row["id"]
    recipe = row["recipe"]
    if (set(row) - fields or not re.fullmatch("[a-z0-9_-]{1,80}", name)
            or not _valid_seed(row.get("seed", 0))
            or any(not isinstance(row.get(field, []), list) for field in ("edits", "refine"))
            or not recipe.endswith(".json") or recipe.startswith("/") or ".." in recipe
            or ":" in recipe or "\\" in recipe):
        raise ValueError(f"{name}: expected a world zone, not an exported index")
    w, d, scale, yaw = vector([row["width"], row["depth"], row.get("scale", 1), row.get("yaw", 0)], 4)
    p = vector(row.get("position", [0, 0, 0]))
    if (abs(p).max() > 100000 or max(w, d) > 10000 or not .001 <= scale <= 100
            or min(w, d)*scale < .001 or abs(yaw) > 360 or yaw % 90):
        raise ValueError(f"{name}: invalid zone bounds, scale or yaw")
    c, s = [(1, 0), (0, 1), (-1, 0), (0, -1)][int(yaw // 90) % 4]
    rotation = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]) * scale
    corner = p + rotation @ [w, 0, d]
    a, b = p[[0, 2]], corner[[0, 2]]
    return np.minimum(a, b), np.maximum(a, b), np.column_stack((rotation, p))


def _intersect(frame, box, far, centres, radii):
    """Project the truncated viewing pyramid onto XZ. Test its convex hull
    against axis-aligned rectangles with the separating axis theorem.
    """
    x, y, w, h = box
    xs, ys = x + .5 - frame.width/2, y + .5 - frame.height/2
    xy = np.array([[xs, ys], [xs+w-1, ys], [xs+w-1, ys+h-1], [xs, ys+h-1]])
    rays = (frame.axes[2] + (xy / frame.focal) @ frame.axes[:2])[:, [0, 2]]
    points = frame.eye[[0, 2]] + np.vstack([rays * frame.near, rays * far])
    # Every projected hull edge is the projection of a pyramid edge.
    edges = np.vstack([rays, rays[1]-rays[0], rays[3]-rays[0]])
    axes = np.vstack([np.eye(2), edges[:, ::-1] * [-1, 1]])
    vertices = points @ axes.T
    middle = np.einsum("ij,kj->ik", centres, axes)
    # Include the 1e-8 local boundary tolerance at any allowed zone scale.
    radius = np.einsum("ij,kj->ik", radii + 2e-6, np.abs(axes))
    return ((middle + radius >= vertices.min(axis=0)) &
            (middle - radius <= vertices.max(axis=0))).all(axis=1)


class WorldBounds:
    """Read only the manifest, once per route. Templates can be absent."""
    def __init__(self, path):
        self.path = Path(path)
        world = read(path)
        zones = world["zones"]
        if (world.get("format") != 1 or world["format"] is True or not _valid_seed(world.get("seed"))
                or set(world) != {"format", "seed", "zones"}
                or not isinstance(zones, list) or not 1 <= len(zones) <= 4096):
            raise ValueError(f"{path}: expected world.json with 1..4096 zones")
        self.records = {}
        lo, hi = np.empty((2, len(zones), 2))
        for i, row in enumerate(zones):
            lo[i], hi[i], pose = _zone(row)
            name = row["id"]
            if name in self.records:
                raise ValueError(f"duplicate zone {name}")
            if ((np.minimum(hi[:i], hi[i]) - np.maximum(lo[:i], lo[i])) > 1e-8).all(axis=1).any():
                raise ValueError(f"{name}: zone overlap")
            self.records[name] = row, pose
        self.centres, self.radii = (lo + hi)/2, (hi - lo)/2

    def coverage(self, scene, frame, targets, farthest):
        for key, actual in scene.zone_records.items():
            if key not in self.records:
                return dict(status="unknown", reason="unexpectedZone", zone=key)
            row, pose = self.records[key]
            if (any(actual.get(k) != row[k] for k in ("width", "depth", "recipe"))
                    or not np.allclose(transform(actual)[:3], pose, atol=1e-9, rtol=0)):
                return dict(status="unknown", reason="zoneMismatch", zone=key)
        if not targets:
            return dict(status="unknown", reason="needWatch")
        hit = np.zeros(len(self.records), dtype=bool)
        unknown = False
        for target, (members, _) in zip(targets, frame.masks):
            if target["status"] == "unknown" or "projectedBox" not in target:
                unknown = True
                continue
            hit |= _intersect(frame, target["projectedBox"], farthest[members].max(),
                              self.centres, self.radii)
        missing = sorted(name for name, needed in zip(self.records, hit)
                         if needed and name not in scene.zones)
        if missing:
            return dict(status="missing", missingCount=len(missing), missingZones=missing[:5],
                        load=["world-pack", str(self.path), "NEW", missing[0]])
        if unknown:
            return dict(status="unknown", reason="targetExtentUnknown")
        return dict(status="covered")
