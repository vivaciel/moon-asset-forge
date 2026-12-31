"""Maintainer build only. The extracted forge.mjs has no package dependencies."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
REVISION = "721845edf8923a79836f2e92e7b45735bea70f55"


def names(rows):
    return [{"asset": child["asset"]} for row in rows
            for child in row.get("mix", [row]) if "asset" in child]


def metadata(doc):
    # Search also checks the footprint of a selected group. Keep its declared
    # extent and dependency names, never child poses, geometry or palettes.
    stub = {k: doc[k] for k in ("namespace", "version", "about") if k in doc}
    stub.update(format=1, assets=[], scene=names(doc.get("scene", [])))
    stub["scene"].extend({"asset": row["use"]} for row in doc.get("refine", []))
    for raw in doc["assets"]:
        item = {k: raw[k] for k in ("id", "source", "ref", "size", "radius", "anchor",
                                    "external", "version") if k in raw}
        if "children" in raw:
            item["children"] = [dict(child, id=str(i)) for i, child in enumerate(names(raw["children"]))]
        if "ref" in raw and len(raw) > 2:
            item["params"] = {}  # derived variant, not a plain alias
        stub["assets"].append(item)
    return stub


def catalog():
    paths = [p for folder in ("project", "examples", "art", "scenes", "styles", "shelf")
             for p in sorted((ROOT / folder).glob("*.json"))]
    paths.extend(ROOT / p for p in json.loads((ROOT / "forge.index.json").read_bytes())["recipes"])
    entries = []
    for path in paths:
        key = path.relative_to(ROOT).as_posix()
        if not re.fullmatch(r"[a-zA-Z0-9@_/-]+\.json", key):
            raise ValueError(key)
        data = path.read_bytes()
        doc = json.loads(data)
        if key.startswith("art/"):
            info = {k: doc[k] for k in ("format", "id", "purpose", "tags")}
            info.update(shape="…", focus="…", palette={})
        elif key.startswith("scenes/"):
            info = {k: doc[k] for k in ("format", "id", "purpose", "tags", "recipe")}
        elif key.startswith("styles/"):
            info = {k: doc[k] for k in ("id", "purpose", "tags", "example") if k in doc}
            info["kind"] = "style"
        elif key.startswith("shelf/"):
            info = doc["info"]
        else:
            info = metadata(doc)
        entries.append(dict(path=key, name=path.stem, size=len(data),
                            sha256=hashlib.sha256(data).hexdigest(), info=info))
        # Tiny parameter patches ship with the generators they target. Large
        # style cards, visual looks and examples stay lazy and revision-pinned.
        if (key.startswith("styles/") and len(data) <= 512) or key == "art/real@1.json":
            entries[-1]["inline"] = data.decode("utf-8")
    # Fail a release build if the working tree has drifted from its pinned data.
    stamp = hashlib.sha256(json.dumps([(e["path"], e["sha256"]) for e in entries if "inline" not in e]).encode()).hexdigest()
    if stamp != "aa9500dcb41cc23eaee75396ca8e7589dacd0ce32d1d3592897889d26edfe58e":
        raise ValueError(f"Re-pin the GitHub revision and its catalog digest together ({stamp})")
    return dict(revision=REVISION, entries=entries)


def build(dest):
    manifest = catalog()
    subprocess.run(["moon", "build", "cmd/forge", "--target", "js", "--release"], cwd=ROOT, check=True)
    dest.mkdir(parents=True, exist_ok=True)
    engine = ROOT / "_build/js/release/build/cmd/forge/forge.js"
    code = "\n".join([(HERE / f).read_text() for f in ("preview.mjs", "host.mjs")] + [
        "const __mafHost = portableHost(" + json.dumps(manifest, ensure_ascii=False, separators=(",", ":")) + ");",
        engine.read_text()])
    core = Path.home() / ".moon/lib/core"
    version = re.search(r'version = "([^"]+)"', (core / "moon.mod").read_text())[1]
    notice = f"""MoonAssetForge, MIT. Copyright (c) 2026 vivaciel.
https://github.com/vivaciel/moon-asset-forge
Bundled MoonBit CLI with a Node adapter. Apache-2.0 dependencies:
- moonbitlang/core {version}, https://github.com/moonbitlang/core
- moonbitlang/x 0.5.10, https://github.com/moonbitlang/x
  Copyright 2025 International Digital Economy Academy
See Apache-2.0.txt and moonbit-core-NOTICE.txt. Node.js is not bundled.
"""
    files = {"forge.mjs": code.encode(), "examples/read_pack.py": (HERE / "read_pack.py").read_bytes(), "README.md": (HERE / "README.md").read_bytes(),
             "LICENSE": (ROOT / "LICENSE").read_bytes(), "licenses/NOTICE.txt": notice.encode(),
             "licenses/Apache-2.0.txt": (core / "LICENSE").read_bytes(),
             "licenses/moonbit-core-NOTICE.txt": (core / "NOTICE").read_bytes()}
    package = dest / "MoonAssetForge-portable.zip"
    with zipfile.ZipFile(package, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, data in files.items():
            archive.writestr(zipfile.ZipInfo(name), data, zipfile.ZIP_DEFLATED, compresslevel=9)
    (dest / "forge.mjs").write_bytes(files["forge.mjs"])
    print(package, package.stat().st_size, "bytes", hashlib.sha256(package.read_bytes()).hexdigest())


if __name__ == "__main__":
    build(Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "out/portable")
