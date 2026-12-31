"""Bundle forge pack files into an offline inspection page. No scene-specific assets."""
import argparse
import hashlib
import json
import math
import re
from pathlib import Path
import sys
import tarfile

HERE = Path(__file__).resolve().parent
THREE_HASH = 'd8fb8a21fbad612ef248dae2c87d817d468fd57f062e5cf9f90570ae7a5778a6'

def read(path):
    return json.loads(path.read_text(encoding='utf-8'))

def program(path):
    if hashlib.sha256(path.read_bytes()).hexdigest() != THREE_HASH:
        raise ValueError("expected the npm archive for three@0.174.0")
    with tarfile.open(path, 'r:gz') as tf:
        return [tf.extractfile('package/' + name).read().decode() for name in (
            'build/three.core.min.js', 'build/three.module.min.js',
            'examples/jsm/controls/OrbitControls.js', 'LICENSE')]

# Optional defaults live on art cards. A view can pin either part or
# select "base" to retain the ordinary print shader on that part.
TREE_PAIRS = {
    "cel@1": {"crown": "cel", "trunk": "cel"},
    "mini@1": {"crown": "felt", "trunk": "felt"},
    "dusk@1": {"crown": "enamel", "trunk": "metal"},
    "wash@1": {"crown": "ink", "trunk": "ink"},
}
TREE_FINISHES = {
    "crown": {"base": "原材质", "cel": "日光色块", "felt": "植绒", "enamel": "珐琅", "ink": "点叶"},
    "trunk": {"base": "原材质", "cel": "暖木", "felt": "毛毡", "metal": "鎏金", "ink": "干墨", "bark": "树皮"},
}


def tree_finishes(options, *, card=False):
    cfg = options.get("vegetation", {})
    if not isinstance(cfg, dict) or (card and cfg.keys() - TREE_FINISHES.keys()):
        raise ValueError("expected vegetation object with crown or trunk")
    pins = {}
    for key, choices in TREE_FINISHES.items():
        if key not in cfg:
            continue
        value = cfg[key]
        if not isinstance(value, str) or value not in choices:
            raise ValueError(f"vegetation.{key}: expected one of {', '.join(choices)}")
        pins[key] = value
    return pins


def profiles(art, render, keep, *, auto=False):
    if str(HERE.parent) not in sys.path:
        sys.path.insert(0, str(HERE.parent))
    from print_profiles import art_profile, settings
    def option(f, load):
        doc = read(f)
        value = load(doc)
        if load is art_profile:
            colors, finish = value
            value = {"palette": colors, "print": finish} if finish else colors
        name = doc.get("purpose", "")
        entry = {"id":f.stem, "name": name.split("，")[0][:14] if isinstance(name, str) and name else f.stem, "value": value}
        if load is art_profile:
            # Keep version-pinned art data portable. Artists can supply
            # their own pairing (including an empty one) on a local card.
            if "lighting" in doc:
                if doc["lighting"] not in ("day","dusk","night"):
                    raise ValueError("art.lighting needs day, dusk or night")
                entry["lighting"] = doc["lighting"]
            if "vegetation" in doc:
                entry["vegetation"] = tree_finishes(doc, card=True)
            elif isinstance(doc.get("id"), str) and doc["id"] in TREE_PAIRS:
                entry["vegetation"] = TREE_PAIRS[doc["id"]]
        return entry
    cards = []
    for f in art:
        try:
            cards.append(option(f, art_profile))
        except (OSError, ValueError) as exc:
            if not auto:
                raise
            print(f"Skipping optional art card {f}: {exc}", file=sys.stderr)
    return {"art": cards, "render": [option(f, settings) for f in render],
            "keep": keep, "auto": auto}


def validate_lighting(options):
    def number(n):
        return type(n) in (int, float) and math.isfinite(n)
    def point(p):
        return isinstance(p, list) and len(p)==3 and all(number(x) for x in p)
    if "lighting" in options and options["lighting"] not in ("day","dusk","night"):
        raise ValueError("lighting needs day, dusk or night")
    if "windowDensity" in options and (not number(options["windowDensity"]) or not 0<=options["windowDensity"]<=1):
        raise ValueError("windowDensity needs a number between 0 and 1")
    if "hazeDistance" in options and (not number(options["hazeDistance"]) or options["hazeDistance"]<=0):
        raise ValueError("hazeDistance needs a positive distance in metres")
    if "reflectionProbe" in options and not point(options["reflectionProbe"]):
        raise ValueError("reflectionProbe needs [x,y,z]")
    if "shadowFocus" in options:
        v = options["shadowFocus"]
        if (not isinstance(v,dict) or not point(v.get("center")) or
                not number(v.get("radius")) or v["radius"]<=0):
            raise ValueError("shadowFocus needs center [x,y,z] and a positive radius")
    lights = options.get("lights",[])
    if not isinstance(lights,list) or len(lights)>4:
        raise ValueError("lights: expected at most four local lights")
    for i, light in enumerate(lights):
        if (not isinstance(light,dict) or light.keys()-{"position","color","intensity","distance"}
                or not point(light.get("position"))
                or not re.fullmatch("#[0-9a-fA-F]{6}",str(light.get("color","#ffbc79")))
                or not number(light.get("intensity",14)) or light.get("intensity",14)<0
                or not number(light.get("distance",7)) or light.get("distance",7)<=0):
            raise ValueError(f"lights[{i}] needs position [x,y,z], optional #RRGGBB, intensity >= 0, distance > 0")


def validate_weathering(value):
    # Catch bad AI inputs before writing a preview. Same contract as
    # finish_options.mjs, without requiring a JS runtime to build the page.
    def unit(n, path):
        if type(n) not in (int,float) or not 0 <= n <= 1:
            raise ValueError(f"{path} needs a number between 0 and 1")
    axes = FINISH_CATALOG["controls"]
    def fields(obj, path, root=False):
        if not isinstance(obj, dict):
            raise ValueError(f"{path} needs an object")
        for k, v in obj.items():
            if root and k in ("slots", "paths"):
                continue
            if k not in axes and not (root and k == "legacy"):
                raise ValueError(f"{path}.{k} unknown setting")
            unit(v, f"{path}.{k}")
    if not isinstance(value, dict):
        return unit(value, "weathering")
    fields(value, "weathering", True)
    if "legacy" in value and any(k in value for k in axes):
        raise ValueError("weathering.legacy conflicts with scene finish controls")
    for group in ("slots", "paths"):
        pins = value.get(group, {})
        if not isinstance(pins, dict):
            raise ValueError(f"weathering.{group} needs an object")
        for name, spec in pins.items():
            if not name.strip():
                raise ValueError(f"weathering.{group} needs a non-empty name")
            fields(spec, f"weathering.{group}.{name}")


FINISH_CATALOG = read(HERE/"finishes.json")
REAL_SURFACES = FINISH_CATALOG["surfaces"]


def coating_modules(modules):
    # Node imports this exact catalog. Inline it once in standalone offline pages.
    header = "import finishCatalog from './finishes.json' with {type:'json'};"
    catalog = json.dumps(FINISH_CATALOG, ensure_ascii=False, separators=(',', ':'))
    sources = [(HERE/name).read_text(encoding="utf-8").replace(header, "") for name in modules]
    return f"const finishCatalog={catalog};\n" + "\n".join(sources)


def validate_finish_edits(options):
    amount = options.get("facadeVariation", 0)
    if type(amount) not in (float, int) or not 0 <= amount <= 1:
        raise ValueError("facadeVariation needs a number in [0,1]")
    paths = options.get("finishPaths", {})
    if not isinstance(paths, dict) or any(not path.strip() or name not in (*REAL_SURFACES, "base")
                                          for path, name in paths.items()):
        raise ValueError("finishPaths needs exact paths and realistic surface names")


def bundle(inputs, options, engine, *, branches=None):
    validate_finish_edits(options)
    validate_weathering(options.get("weathering",0))
    tree_finishes(options)
    if branches is not None:
        if __package__:
            from .branches import apply_branches, branch_rows
        else:
            from branches import apply_branches, branch_rows
        targets = []
    meshes, packs, ids = {}, [], set()
    for file in inputs:
        data = read(file)
        if data.get('packVersion') != 1 or data['rotation'] != 'XYZW' or data['unit'] != 'm':
            raise ValueError(f'{file}: unsupported pack')
        zone = (data.get('zone') or {}).get('id', '')
        if zone in ids:
            raise ValueError(f'duplicate zone {zone}')
        ids.add(zone)
        for key, name in data['meshes'].items():
            src = (file.parent/name).resolve()
            if file.parent.resolve() not in src.parents or src.suffix != '.json':
                raise ValueError(f'{file}: unexpected prototype path')
            geometry = read(src)
            if key in meshes and meshes[key] != geometry:
                raise ValueError(f'{file}: conflicting mesh {key}')
            meshes[key] = geometry
        for row in data['instances']:
            if row.get('mesh') and row['mesh'] not in data['meshes']:
                raise ValueError(f"{row['id']}: missing mesh")
        if branches is not None:
            targets.extend(branch_rows(data))
        # Preserve exact generator versions for optional surface shading. No
        # guessing from IDs, colours or the names the author gave their assets.
        sources = {a["id"]: a["source"] for a in data.get("assets", []) if a.get("source")}
        packs.append(dict(zone=data.get('zone'), nodes=data['instances'],
                          materials=data['materials'], sources=sources))
    if branches is not None:
        apply_branches(targets, meshes, branches)
        used = {row.get("mesh") for pack in packs for row in pack["nodes"]}
        meshes = {name: value for name, value in meshes.items() if name in used}
    # Offer the repository's existing cards locally. The plain light remains
    # selected until the author chooses one. No network or implicit path from
    # the recipe, and never override an explicit material or supplied cards.
    finishes = options.get('finishes', {})
    if not isinstance(finishes, dict) or any(not isinstance(v, str) or not v.strip() for v in finishes.values()):
        raise ValueError('finishes needs a mapping from material to surface')
    if ((isinstance(options.get("weathering"),dict) or options.get("finishPaths")
         or options.get("facadeVariation")) and "lighting" not in options and "prints" not in options):
        options = dict(options, lighting="day")
    # Wind and LOD follow the mesh generator, even when every slot is painted.
    plant_slots = {row["material"] for pack in packs for row in pack["nodes"]
                   if row.get("mesh") and pack["sources"].get(row["asset"])
                   in ("forge/tree@1.4.0", "forge/tree@1.5.0", "forge/grass@1.1.0")}
    if "prints" not in options and "lighting" not in options and "default" in plant_slots and "default" not in finishes:
        cards = sorted((HERE.parents[1]/"art").glob("*.json")) if HERE.parent.name == "scripts" else []
        options = dict(options, prints=profiles(cards, [], [], auto=True))
    if "lighting" in options and not options.get("prints",{}).get("art"):
        menu = options.get("prints") or profiles([], [], [])
        entry = dict(id="real@1", name="自然写实", value=None, lighting=options["lighting"])
        options = dict(options, prints=dict(menu,art=[entry]))
    if options.get("prints"):
        options = dict(options, prints=dict(options["prints"], treeFinishes=TREE_FINISHES))
        # Resolve by exact ID once. Never select an ambiguous name across zones.
        rows = [(pack, row) for pack in packs for row in pack["nodes"]]
        for key in options["prints"]["keep"]:
            matches = [(pack, row) for pack, row in rows
                       if key == row["id"] or (pack["zone"] and key == pack["zone"]["id"] + "/" + row["id"])]
            if len(matches) != 1:
                raise ValueError(f"--keep needs one exact instance, found {len(matches)} for {key}")
            pack, match = matches[0]
            # Only annotate the viewer copy, including the selected subtree.
            names = {match["id"]}
            children = {}
            for row in pack["nodes"]:
                children.setdefault(row.get("parent"), []).append(row["id"])
            todo = list(names)
            while todo:
                for child in children.get(todo.pop(), []):
                    if child not in names:
                        names.add(child)
                        todo.append(child)
            for row in pack["nodes"]:
                if row["id"] in names:
                    row["protectInk"] = True
    page = (HERE/'inspect.html').read_text()
    js = (HERE/'inspect.mjs').read_text()
    water = 'shallows' in finishes.values()
    for key in ('wind', 'flow') if water else ('wind',):
        vector = options.get(key)
        if vector is not None and not (isinstance(vector, list) and len(vector) == 2 and all(
                type(v) in (float, int) and math.isfinite(v) for v in vector)):
            raise ValueError(f'{key} needs [x, z] in metres per second')
    if water:
        js = js.replace('/* SHORE */', (HERE/'shore.mjs').read_text(encoding='utf-8'))
    outdoor = (plant_slots or options.get('sky') == 'daylight' or
               any(v in ('meadow', 'grove', 'ground') for v in finishes.values()))
    if type(options.get('lod', True)) is not bool:
        raise ValueError('lod must be true or false')
    if plant_slots and not options.get('model') and options.get('lod', True):
        js = js.replace('/* LOD */', (HERE/'lod.mjs').read_text(encoding='utf-8'))
    if outdoor and not options.get('model') and options.get('wind') != [0, 0]:
        js = js.replace('/* WIND */', (HERE/'wind.mjs').read_text(encoding='utf-8'))
    real = any("lighting" in card for card in options.get("prints",{}).get("art",[]))
    if real or "lighting" in options:
        validate_lighting(options)
        js = js.replace("/* SKYLIGHT */", (HERE/"skylight.mjs").read_text(encoding="utf-8"))
    if real or any(f in REAL_SURFACES for f in finishes.values()):
        modules = ["finish_options.mjs", "pbr.mjs", "pbr_finish.mjs", "interior.mjs"]
        if real:
            modules.append("finish_editor.mjs")
        js = js.replace("/* COATINGS */", coating_modules(modules))
    if options.get("prints"):
        js = js.replace("/* PRINT LOOK */", (HERE/'print_look.mjs').read_text(encoding="utf-8"))
    payload = json.dumps([packs, meshes, options, engine], ensure_ascii=False, separators=(',',':'))
    return page.replace('/* INSPECT */', js).replace('/* PAYLOAD */', payload.replace('<',r'\u003c'))

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('packs',nargs='+',type=Path)
    p.add_argument('--three',required=True,type=Path,help='three-0.174.0.tgz')
    cameras = p.add_mutually_exclusive_group()
    cameras.add_argument('--views',type=Path,help='optional camera and surface settings')
    cameras.add_argument('--model',action='store_true',help='frame one isolated pack from four angles without fog')
    p.add_argument('--art', action='append', type=Path, default=[], help='repeat for palette choices')
    p.add_argument('--render', action='append', type=Path, default=[], help='repeat for lighting choices')
    p.add_argument('--branches', type=Path, help='optional branch rule for forge/tree@1.0.0')
    p.add_argument('--keep', action='append', default=[], help='keep original colors of an exact instance or group')
    p.add_argument('-o','--output',type=Path,required=True)
    p.add_argument('--quiet', action='store_true', help=argparse.SUPPRESS)
    a = p.parse_args()
    if a.output.suffix != '.html':
        p.error('output must be .html')
    if a.model and len(a.packs)!=1:
        p.error('--model requires a single pack')
    options=read(a.views) if a.views else {}
    if a.model:
        options={'model':True,'fog':False}
    if "prints" in options:
        p.error('use --art or --render rather than prints in a view file')
    if a.keep and not a.art:
        p.error('--keep requires --art')
    extended = a.art or a.render or a.branches or a.quiet
    if extended and (a.output.exists() or a.output.is_symlink()):
        p.error('choose a new HTML output')
    if a.art or a.render:
        try:
            options["prints"] = profiles(a.art, a.render, a.keep)
        except (ValueError, OSError) as exc:
            p.error(str(exc))
    try:
        rule = read(a.branches) if a.branches else None
        if a.branches and rule is None:
            raise ValueError("expected a branch rule")
        page=bundle(a.packs,options,program(a.three),branches=rule)
    except (ValueError, OSError) as exc:
        p.error(str(exc))
    a.output.parent.mkdir(parents=True,exist_ok=True)
    with a.output.open('x' if extended else 'w', encoding='utf-8') as out:
        out.write(page)
    if not a.quiet:
        print(a.output,len(page.encode('utf-8')),'bytes')

if __name__=='__main__':
    main()
