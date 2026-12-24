"""Compare fixed refinement policies without changing any parcel transforms."""

from collections import Counter
import json
from pathlib import Path
from statistics import median
import subprocess
from tempfile import TemporaryDirectory
from time import perf_counter

ROOT = Path(__file__).resolve().parents[2]
FORGE = ROOT / '_build/native/debug/build/cmd/forge/forge.exe'


def forge(*args):
    result = subprocess.run([FORGE, *args], cwd=ROOT, text=True, capture_output=True)
    if result.returncode:
        raise RuntimeError(result.stdout + result.stderr)
    return json.loads(result.stdout)


def metrics(path):
    packs = [json.loads(f.read_bytes()) for f in sorted(path.glob('pack*.json'))]
    triangles = {
        key: len(json.loads((path / filename).read_bytes())['indices']) // 3
        for pack in packs
        for key, filename in pack['meshes'].items()
    }
    instances = []
    for pack in packs:
        zone = pack.get('zone')
        for row in pack['instances']:
            if zone and row['parent'] is None:
                row['id'] = zone['id'] + '/' + row['id']
                row['position'] = [a + b for a, b in zip(row['position'], zone['position'])]
            instances.append(row)
    draw = Counter(item['mesh'] for item in instances if item.get('mesh'))
    roots = {
        item['id']: [item[k] for k in ('position', 'rotation', 'scale', 'seed')]
        for item in instances
        if item['parent'] is None
    }
    metrics = dict(
        nodes=len(instances),
        meshes=len(draw),
        drawable=sum(draw.values()),
        uniqueTriangles=sum(triangles[k] for k in draw),
        expandedTriangles=sum(triangles[k] * copies for k, copies in draw.items()),
        bytes=sum(f.stat().st_size for f in path.rglob('*') if f.is_file()),
    )
    return roots, metrics


def plan():
    key = 'tide:coffee@1'
    width, height, depth = forge('show', key, '--brief')['footprint']['size']
    asset = dict(id='placeholder', source='forge/block@1', params=dict(size=[width, height, depth]))
    spacing = 2
    grid = dict(
        id='district',
        asset='placeholder',
        rule='forge/pave@1.0.0',
        width=8 * width + 7 * spacing + 0.001,
        depth=8 * depth + 7 * spacing + 0.001,
        params=dict(gap=spacing),
    )
    doc = dict(format=1, seed=125, assets=[asset, dict(id='shop', ref=key)], scene=[grid])
    common = dict(asset='placeholder', use='shop')
    # One local, metre-based rule. Only the independent oracle above needs grid IDs.
    center = [4 * width + 3.5 * spacing, 0, 4 * depth + 3.5 * spacing]
    near = [dict(common, within=dict(center=center, radius=8))]
    return doc, common, near, width + spacing, depth + spacing


def study(temp):
    doc, common, near, stride_x, stride_z = plan()
    source = temp / 'plan.json'
    source.write_text(json.dumps(doc))
    forge('layout', source, temp / 'draft')
    rows = json.loads((temp / 'draft/layout.json').read_bytes())['instances']
    assert len(rows) == 64
    baseline = {r['id']: [r[k] for k in ('position', 'rotation', 'scale', 'seed')] for r in rows}
    selected = {f'district/r{r}c{c}' for r in [3, 4] for c in [3, 4]}
    assert selected <= baseline.keys()
    manual = [dict(common, id=k, at=baseline[k][0]) for k in sorted(selected)]
    source.write_text(json.dumps(dict(doc, refine=manual)))
    reference = temp / 'manual'
    forge('pack', source, reference)
    forge('build', source, reference)
    results = []
    for n, changes in [(0, []), (4, near), (64, [common])]:
        source.write_text(json.dumps(dict(doc, refine=changes)))
        durations = []
        previous = None
        for i in range(3):
            path = temp / f'case{n}-{i}'
            start = perf_counter()
            try:
                forge('pack', source, path)
            except RuntimeError as exc:
                if n != 64 or 'mesh budget exceeded' not in str(exc):
                    raise
                results.append(dict(detailed=n, zones=1, error=str(exc).strip()))
                break
            durations.append((perf_counter() - start) * 1000)
            roots, stats = metrics(path)
            assert roots == baseline, 'a parcel moved or changed seed'
            if previous is not None:
                assert previous == stats
            previous = stats
        else:
            assert n != 64, 'expected the single-zone mesh budget to reject 64 shops'
            results.append(dict(detailed=n, zones=1, medianMs=round(median(durations), 1), **stats))
            if n == 4:
                assert forge('overview', source)['refined'] == 4
                forge('build', source, path)
                expected = {f.relative_to(reference) for f in reference.rglob('*') if f.is_file()}
                assert expected == {f.relative_to(path) for f in path.rglob('*') if f.is_file()}
                for filename in expected:
                    assert (reference / filename).read_bytes() == (path / filename).read_bytes(), filename
                results[-1]['within'] = near[0]['within']
                results[-1]['matchesManual'] = True

    # Keep the same site positions, changing ownership to four explicitly authored zones.
    w, d = 4 * stride_x, 4 * stride_z
    grid = doc['scene'][0]
    spacing = grid['params']['gap']
    grid.update(width=w - spacing + 0.001, depth=d - spacing + 0.001)
    source.write_text(json.dumps(dict(doc, refine=[common])))
    zones = [
        dict(id=f'z{r}{c}', recipe=source.name, width=w, depth=d, position=[w * c, 0, d * r])
        for r in range(2)
        for c in range(2)
    ]
    world = temp / 'world.json'
    world.write_text(json.dumps(dict(format=1, seed=125, zones=zones)))
    path = temp / 'split'
    start = perf_counter()
    for zone in zones:
        forge('world-pack', world, path, zone['id'])
    elapsed = (perf_counter() - start) * 1000
    roots, stats = metrics(path)

    def locations(table):
        return sorted(tuple(round(t, 5) for t in v[0]) for v in table.values())

    assert len(roots) == 64 and locations(roots) == locations(baseline)
    results.append(dict(detailed=64, zones=4, oneRunMs=round(elapsed, 1), **stats))
    assert results[0]['expandedTriangles'] == 64 * 12
    per_shop, remainder = divmod(results[-1]['expandedTriangles'], 64)
    assert not remainder and results[1]['expandedTriangles'] == 4 * per_shop + 60 * 12
    return results


if __name__ == '__main__':
    with TemporaryDirectory() as d:
        print(json.dumps(study(Path(d)), indent=2))
