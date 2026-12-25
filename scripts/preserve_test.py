"""Adopt two rounds, regenerate from zero, inspect live and frozen three-way conflicts."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save

SIGN = 'shops/a/front/shopSign'
BLUE = dict(bevel=.05, segments=3, color=[26, 83, 147])
RED = [207, 44, 90]


def note(params, key=SIGN):
    return dict(id=key, asset='harbor:shopSign@1', params=params)


def plan():
    return dict(format=1, seed=719,
                assets=[dict(id=kind, ref='harbor:' + kind + '@1') for kind in ('ochre', 'mint')],
                scene=[dict(id='shops', asset='ochre', reserve=[4, 6.5, 3.4],
                            slots=[dict(key='a', position=[4, 0, 4]), dict(key='b', position=[14, 0, 4])])],
                zones=[dict(id='old', width=18, depth=8)])


def cli(*args, **kw):
    return json.loads(run(*args, **kw))


def adopt(d, world, name, patch):
    pick, work = d / (name + '.json'), d / name
    cli('locate', world, '--zone', 'old', '--id', SIGN, '--save', pick)
    cli('try-edit', pick, json.dumps(patch), work)
    copy = world.parent / (name + '.json')
    result = cli('focus-apply', work, copy)
    assert result['edits'] == [note(patch)]
    return copy


def pack(d, world, name, zone='old'):
    folder = d / name
    file = Path(cli('world-pack', world, folder, zone)['pack'])
    doc = read(file)
    return rows(doc), {k: (folder / v).read_bytes() for k, v in doc['meshes'].items()}


def test(d):
    start = d / 'start.json'
    save(start, plan())
    base = Path(cli('world-plan', start, d / 'base')['world'])
    original = {p: p.read_bytes() for p in (d / 'base').rglob('*.json')}
    blue = adopt(d, base, 'blue', BLUE)
    red = adopt(d, blue, 'red', {'color': RED})
    before, _ = pack(d, base, 'before')
    adopted, meshes = pack(d, red, 'accepted')
    assert [key for key in adopted if before[key] != adopted[key]] == [SIGN]
    assert before[SIGN]['params']['color'] == [255, 227, 170]
    assert before[SIGN]['mesh'] != adopted[SIGN]['mesh']
    assert adopted[SIGN]['seed'] == before[SIGN]['seed']
    for old, new, label in [(base, blue, 'one'), (blue, red, 'two')]:
        s = cli('world-preserve', old, new, '--snapshot', d / (label + '.json'))
        assert s['ok'] and s['targets'] == 1 and not s['style']
    for damage in ('changes', 'before.edit', 'before.params', 'adopted.edit', 'adopted.params',
                   'before.binding', 'before.poses', 'targets', 'checksum'):
        broken = read(d / 'two.json')
        if damage == 'changes':
            broken['changes'] = []
        elif damage == 'targets':
            broken['targets'] = 0
        elif damage == 'checksum':
            del broken['sha256']
        else:
            side, key = damage.split('.')
            del broken['changes'][0][side][key]
        save(d / 'broken.json', broken)
        run('world-preserve', '--from', d / 'broken.json', start, d / 'damaged', error='snapshot')
        assert not (d / 'damaged').exists()
    assert original == {p: p.read_bytes() for p in original}
    expanded = plan()
    expanded['zones'].append(dict(id='extra', width=8, depth=8, position=[18, 0, 0]))

    def replay(name, source, snapshot='two', issue=None, cwd=ROOT):
        path = d / (name + '-input.json')
        save(path, source)
        report = cli('world-preserve', '--from', d / (snapshot + '.json'), path, d / name, cwd=cwd)
        assert report['ok'] == report['complete'] == (issue is None), report
        assert read(path) == source
        if issue:
            assert issue in [row['kind'] for row in read(Path(report['report']))['issues']], report
        return read(Path(report['plan'])), report

    first, info = replay('first', expanded, 'one')
    assert info['applied'] == 3
    second, info = replay('second', first)
    assert info['applied'] == 1 and second['edits'] == [note(dict(BLUE, color=RED))]
    assert pack(d, Path(info['world']), 'replayed') == (adopted, meshes)
    same, info = replay('same', second)
    assert info['applied'] == 0 and info['already'] == 1 and same == second
    run('world-preserve', '--from', d / 'two.json', start, d / 'same', error='already exists')
    direct = cli('world-preserve', base, red, start, d / 'direct')
    assert direct['ok'] and direct['applied'] == 3
    assert all(p.read_bytes() == data for p, data in original.items())
    print('OK  two focus-apply rounds, zero edits upstream, one unchanged copy and',
          len(adopted) - 1, 'unrelated nodes. All', len(meshes), 'prototypes, materials and seeds equal')

    independent = dict(first, edits=[note(dict(BLUE, segments=4))])
    assert replay('independent', independent)[0]['edits'] == [note(dict(BLUE, color=RED, segments=4))]
    green = [2, 40, 6]
    conflict = dict(first, edits=[note(dict(BLUE, color=green))])
    assert replay('conflict', conflict, issue='field')[0] == conflict
    # Adopting three fields collides on just one.
    partial, info = replay('partial', dict(expanded, edits=[note(dict(color=green))]), 'one', 'field')
    assert info['applied'] == 2 and partial['edits'] == [note(dict(BLUE, color=green))]
    removed = dict(first, edits=[note(dict(bevel=.05, segments=3))])
    assert replay('dropped', removed, issue='field')[0] == removed
    no_color = read(blue)
    del no_color['zones'][0]['edits'][0]['params']['color']
    save(base.parent / 'inherit.json', no_color)
    cli('world-preserve', blue, base.parent / 'inherit.json', '--snapshot', d / 'remove.json')
    assert replay('inherit', first, 'remove')[0] == removed
    assert replay('inherit-again', removed, 'remove')[1]['already'] == 1
    print('OK  independent field, partial conflict, cancelled override and inheritance')

    recut = deepcopy(first)
    recut['scene'][0]['slots'].reverse()
    recut['zones'] = [dict(id='new', width=9, depth=8), dict(id='east', width=9, depth=8, position=[9, 0, 0])]
    _, result = replay('moved-zone', recut)
    assert result['migrated'] == 1
    assert pack(d, Path(result['world']), 'recut-pack', 'new')[0][SIGN] == adopted[SIGN]
    deleted = deepcopy(expanded)
    deleted['scene'][0]['slots'].pop(0)
    assert replay('missing', deleted, 'one', 'missing')[0] == deleted
    moved = deepcopy(expanded)
    moved['scene'][0]['slots'][0]['position'][0] = 8
    moved['scene'][0]['slots'].append(dict(key='alt', position=[4, 0, 4]))
    moved['scene'][0]['slots'].append(dict(key='dup', position=[4, 0, 4]))
    hint = replay('moved', moved, 'one', 'moved')[1]['issues'][0]
    assert hint['ambiguous'] and hint['candidateCount'] == 2
    changed = deepcopy(expanded)
    changed['assets'][0]['ref'] = 'harbor:mint@1'
    assert replay('binding', changed, 'one', 'binding')[0] == changed
    swapped = read(base)
    swapped['zones'][0]['refine'] = [dict(id='shops/b', asset='ochre', use='mint')]
    swapped['zones'][0]['edits'] = [note(BLUE)]
    save(base.parent / 'swapped.json', swapped)
    result = cli('world-preserve', base, base.parent / 'swapped.json', start, d / 'swap')
    assert not result['ok'] and result['applied'] == 3 and result['issues'][0]['kind'] == 'refine'
    ordinary = ROOT / 'worlds/district/world.json'
    run('world-preserve', ordinary, ordinary, start, d / 'bad', error='world-plan baseline')
    assert not (d / 'bad').exists()
    print('OK  global key crossing, deletion, ambiguous relocation, parent ref change, refine and ordinary world refusal')

    # A previous capture remains meaningful after both worlds disappear.
    (d / 'base').rename(d / 'offline')
    local = d / 'local'
    (local / 'project').mkdir(parents=True)
    defs = read(ROOT / 'worlds/harbor/shore.json')
    sign = next(a for a in defs['assets'] if a['id'] == 'shopSign')
    sign['params']['color'] = green
    save(local / 'project/shore.json', defs)
    inherited, info = replay('inherited-change', expanded, 'one', 'field', cwd=local)
    assert info['applied'] == 2 and 'color' not in inherited['edits'][0]['params']
    sign['params'].update(color=[255, 227, 170], segments=4)
    save(local / 'project/shore.json', defs)
    partial, info = replay('default-conflict', expanded, 'one', 'field', cwd=local)
    assert partial['edits'] == [note(dict(color=BLUE['color'], bevel=.05))]
    sign['params'].update(color=green, segments=1)
    save(local / 'project/shore.json', defs)
    # Dropping a previously explicit color would now expose a different default.
    assert replay('rollback', first, 'remove', 'rollback', cwd=local)[0] == first
    # Keep another safe field on the same object when cancellation fails.
    mixed = read(d / 'offline/inherit.json')
    mixed['zones'][0]['edits'][0]['params']['segments'] = 4
    save(d / 'offline/mixed.json', mixed)
    cli('world-preserve', d / 'offline/blue.json', d / 'offline/mixed.json',
        '--snapshot', d / 'mixed.json')
    result, report = replay('mixed-result', first, 'mixed', 'rollback', cwd=local)
    assert report['applied'] == 1 and result == independent
    (local / 'project/shore.json').unlink()
    run('world-preserve', '--from', d / 'one.json', start, d / 'invalid', cwd=local, error='error:')
    assert not (d / 'invalid').exists()
    print('OK  snapshot without old files, changed defaults, final-value rollback and missing live dependency')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--keep', type=Path)
    keep = parser.parse_args().keep
    if keep:
        keep.mkdir()
        test(keep.resolve())
    else:
        with TemporaryDirectory() as tmp:
            test(Path(tmp))
