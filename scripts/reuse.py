"""Measure library references separately from mesh sharing in one freshly built pack."""

import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess
import tempfile

FORGE = Path(__file__).resolve().parents[1] / '_build/native/debug/build/cmd/forge/forge.exe'


def counts(recipe, pack):
    # Follow actual parent links. A group may have a mesh of its own or none.
    assets = recipe['assets']
    refs = {a['id']: a['ref'] for a in assets if 'ref' in a}
    rows = {r['id']: r for r in pack['instances']}
    if len(rows) != len(pack['instances']):
        raise ValueError('duplicate instance ID')
    owner = {}
    hits, drawn, meshes = Counter(), Counter(), Counter()
    for key in rows:
        path = []
        k = key
        while k is not None and k not in owner:
            if k not in rows or k in path:
                raise ValueError(f'invalid parent chain at {k}')
            path.append(k)
            k = rows[k].get('parent')
        inherited = owner.get(k)
        for item in reversed(path):
            a = rows[item]['asset']
            if inherited is None and a in refs:
                inherited = refs[a]
                hits[inherited] += 1
            owner[item] = inherited
        mesh = rows[key].get('mesh')
        if mesh:
            if mesh not in pack['meshes']:
                raise ValueError(f'undeclared mesh at {key}')
            meshes[mesh] += 1
            if inherited is not None:
                drawn[inherited] += 1
    return dict(
        instances=len(rows),
        drawable=sum(meshes.values()),
        uniqueMeshes=len(meshes),
        singleUseMeshes=sum(n == 1 for n in meshes.values()),
        missingExternal=sum(bool(r.get('external')) for r in rows.values()),
        refKinds=len(hits),
        refRoots=sum(hits.values()),
        refDrawables=sum(drawn.values()),
        refs={name: dict(roots=hits[name], drawable=drawn[name]) for name in sorted(hits)},
        declaredUnused=sorted(set(refs.values()) - hits.keys()),
        localGroups=sum('children' in a for a in assets),
        localSources=dict(Counter(a['source'] for a in assets if 'source' in a)),
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('recipe', type=Path)
    parser.add_argument('style', nargs='?', type=Path)
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory() as d:
            raw = args.recipe.read_bytes()
            cmd = [FORGE, 'pack', args.recipe, d]
            if args.style:
                cmd.append(args.style)
            subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)
            if args.recipe.read_bytes() != raw:
                raise ValueError('recipe changed during pack')
            data = counts(json.loads(raw), json.loads((Path(d) / 'pack.json').read_bytes()))
            print(json.dumps(data, ensure_ascii=False))
    except (OSError, ValueError, TypeError, KeyError, subprocess.CalledProcessError) as exc:
        parser.error(str(exc))


if __name__ == '__main__':
    main()
