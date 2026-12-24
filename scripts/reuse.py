"""Measure library references separately from mesh sharing in one freshly built pack."""

import argparse
from collections import Counter
import json
from pathlib import Path
import shutil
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
    result = dict(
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
    return result, owner


def layers(folder, views, work, pack, data, owner):
    """A display-only comparison. Preserve poses and all non-reference geometry."""
    if not 0 < data['refDrawables'] < data['drawable'] or data['missingExternal']:
        raise ValueError('comparison needs both local and referenced geometry and no missing models')
    story = json.loads(views.read_bytes())
    if not story.get('views'):
        raise ValueError('comparison needs a story with camera views')
    rows = [r for r in pack['instances'] if owner[r['id']] is None]
    mesh_keys = {r['mesh'] for r in rows if r.get('mesh')}
    local = dict(pack, instances=rows, meshes={k: pack['meshes'][k] for k in sorted(mesh_keys)})
    labels = dict(story.get('labels', {}))
    labels.update({key: ref for key, ref in owner.items() if ref})
    title = story.get('title', views.stem)
    comparison = dict(
        title=title + ' · 复用对照',
        project=story.get('project', title) + '/reuse',
        labels=labels,
        views=story['views'],
        finishes=story.get('finishes', {}),
        stages=[
            dict(
                id='local',
                title='隐藏引用',
                pack='local.json',
                summary='仅隐藏项目引用及其子件。地形、摆位和本场造型按原样保留。',
            ),
            dict(
                id='full',
                title='完整场景',
                pack='pack.json',
                summary=f'按住对照。{data["refKinds"]} 种引用带来 {data["refDrawables"]} 个可绘制实例。点选查看来源。',
            ),
        ],
    )
    # All mesh paths come from the temporary pack just created by forge.
    shutil.copytree(work, folder)
    for name, doc in [('local', local), ('story', comparison), ('counts', data)]:
        (folder / (name + '.json')).write_text(json.dumps(doc, ensure_ascii=False), encoding='utf8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('recipe', type=Path)
    parser.add_argument('style', nargs='?', type=Path)
    parser.add_argument(
        '--layers',
        type=Path,
        nargs=2,
        metavar=('STORY', 'NEW_DIR'),
        help='write a comparison with and without project references',
    )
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
            pack = json.loads((Path(d) / 'pack.json').read_bytes())
            data, owner = counts(json.loads(raw), pack)
            if args.layers:
                views, folder = args.layers
                layers(folder, views, Path(d), pack, data, owner)
            print(json.dumps(data, ensure_ascii=False))
    except (OSError, ValueError, TypeError, KeyError, subprocess.CalledProcessError) as exc:
        parser.error(str(exc))


if __name__ == '__main__':
    main()
