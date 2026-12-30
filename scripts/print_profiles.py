"""Standard-library validation shared by the OBJ and Three.js viewers."""
import json
import math
import re


def profile(path, kind, keys, optional=()):
    # Saved previews embed their cards so a later edit or a moved project
    # cannot silently change an earlier look. Apply the same validation.
    if isinstance(path, dict):
        doc, path = path, f"saved {kind}"
    else:
        doc = json.loads(path.read_bytes())
    if not isinstance(doc, dict) or doc.get("format") != f"forge-{kind}@1":
        raise ValueError(f"{path}: expected a forge-{kind}@1 profile")
    data = doc.get("palette" if kind == "art" else "settings")
    required = set(keys)
    if not isinstance(data, dict) or not required <= data.keys() <= required.union(optional):
        raise ValueError(f"{path}: expected keys {', '.join(keys)}")
    return data


def palette(path):
    keys = "paper ink dark wood ground leaf red gold light shade".split()
    data = profile(path, "art", keys)
    if not all(isinstance(v, str) and re.fullmatch("#[0-9a-fA-F]{6}", v) for v in data.values()):
        raise ValueError(f"{path}: use #RRGGBB colors")
    return data


def settings(path):
    keys = "bands line dots grain shadow".split()
    data = profile(path, "render", keys, optional=("relief",))
    if type(data["bands"]) is not int or not 2 <= data["bands"] <= 8:
        raise ValueError(f"{path}: bands must be an integer in 2..8")
    for k in keys[1:] + (["relief"] if "relief" in data else []):
        v = data[k]
        if type(v) not in (int, float) or not math.isfinite(v) or not 0 <= v <= 1:
            raise ValueError(f"{path}: {k} must be in 0..1")
    return data


def art_profile(path):
    """Validate the optional surface treatment on both files and snapshots."""
    doc = path if isinstance(path, dict) else json.loads(path.read_bytes())
    colors = palette(doc)
    if "print" not in doc:
        return colors, {}
    spec = doc["print"]
    weights = {"source", "blend", "separation", "height", "contact", "edgeLight", "fiber", "pigment", "glow", "haze", "brush", "valley", "defocus"}
    if (not isinstance(spec, dict) or not spec.keys() <= weights | {"settings", "sky", "layers", "pixel"}
            or ("layers" in spec) != ("blend" in spec)
            or ("layers" not in spec and spec.keys() & {"height", "separation"})):
        raise ValueError("invalid art.print")
    settings({"format": "forge-render@1", "settings": spec.get("settings")})
    for key in weights & spec.keys():
        if type(spec[key]) not in (float, int) or not 0 <= spec[key] <= 1:
            raise ValueError(f"art.print.{key} must be in 0..1")
    if "pixel" in spec and (type(spec["pixel"]) is not int or not 2 <= spec["pixel"] <= 16):
        raise ValueError("art.print.pixel must be an integer in 2..16")
    for key, limit in (("sky", 2), ("layers", 8)):
        if key in spec:
            row = spec[key]
            if not (isinstance(row, list) and 2 <= len(row) <= limit
                    and all(isinstance(s, str) and re.fullmatch("#[a-fA-F0-9]{6}", s) for s in row)):
                raise ValueError(f"invalid art.print.{key}")
    return colors, spec
