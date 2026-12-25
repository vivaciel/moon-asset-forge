"""Each invocation is a fresh process. Rebuild with only one record and fresh inputs."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save, unchanged
from preserve_test import plan, note, SIGN, BLUE, RED


def init(d):
    for name in ('examples/luggage.json', 'project/atelier.json', 'worlds/lacquer.json',
                 'worlds/harbor/shore.json', 'forge.index.json'):
        (d / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / name, d / name)


def compare(d, a, b):
    before, after = d / a, d / b
    assert read(before) == read(after)
    for mesh in read(before)['meshes'].values():
        assert (before.parent / mesh).read_bytes() == (after.parent / mesh).read_bytes()


def recipe(d):
    cli = lambda *args: json.loads(run(*args, cwd=d))
    source = 'examples/luggage.json'
    style = 'worlds/lacquer.json'
    key = 'pair/r0c1/boss'
    old = (d / source).read_bytes()
    cli('locate', source, '--id', key, '--save', 'boss')
    original = cli('pack', source, 'original', style)['pack']
    profile = [[0, 1, 0], [.3, .95, 1], [.6, .8, 0], [1, .45, 0]]
    save(d / 'patch.json', dict(sides=48, profile=profile))
    cli('try-edit', 'boss', '@patch.json', 'try')
    assert cli('guide', 'try')['kind'] == 'trial'
    assert not (d / 'try/record.json').exists()
    run('accept', 'try', original, 'bad', cwd=d, error='pack differs')
    edit = d / 'try/edit.json'
    saved = edit.read_bytes()
    save(edit, {'.': {'sides': 21}})
    run('accept', 'try', original, 'bad', '--style', style, cwd=d, error='pack differs')
    edit.write_bytes(saved)
    first_mesh = d / 'original' / next(iter(read(d / original)['meshes'].values()))
    raw = first_mesh.read_bytes()
    first_mesh.write_text('{}')
    run('accept', 'try', original, 'bad', '--style', style, cwd=d, error='prototype content mismatch')
    first_mesh.write_bytes(raw)
    assert not (d / 'bad').exists()
    result = cli('accept', 'try', original, 'accepted', '--style', style)
    assert result['unchanged'] == 65 and result['verifiedFields'] == 2 and result['changed'] == 1
    assert cli('guide', 'accepted') == cli('guide', result['record'])
    after = rows(read(d / result['pack']))
    unchanged(rows(read(d / original)), after, {key})
    assert after[key]['params']['profile'] == profile and after[key]['material'] == 'jade'
    assert cli('keep', result['pick'], 'clasp@1')['nodes'] == 1
    placed = cli('place', 'clasp@1', '-', 'placed')
    cap = rows(read(d / placed['pack']))['item']
    assert cap['material'] == 'jade' and cap['params'] == after[key]['params']
    assert cli('take', result['pick'], 'last', '--work', 'try')['edit'] == {'.': dict(sides=48, profile=profile)}
    # Same field written three times. Match the longest complete prefix,
    # preserving other input fields and rejecting an unrecorded value.
    cli('try-edit', result['pick'], '{"sides":20}', 'twenty')
    two = cli('accept', 'twenty', result['pack'], 'two')
    cli('try-edit', two['pick'], '{"sides":28}', 'next')
    three = cli('accept', 'next', two['pack'], 'three')
    for n, item in enumerate((result, two, three), 1):
        rerun = cli('rebuild', three['record'], item['copy'], 'again' + str(n))
        assert rerun['ok'] and rerun['matchedRounds'] == n
        compare(d, three['pack'], rerun['pack'])
    modified = read(d / two['copy'])
    modified['edits'][-1]['params']['sides'] = 22
    save(d / 'third.json', modified)
    clash = cli('rebuild', three['record'], 'third.json', 'third')
    assert not clash['ok'] and clash['matchedRounds'] == 0
    assert read(d / clash['copy']) == modified and 'record' not in clash
    # Reapply still protects whole patches. Rebuild merges only changed fields.
    fresh = read(d / source)
    fresh['edits'][-1]['params']['color'] = [19, 206, 55]
    save(d / 'fresh.json', fresh)
    run('reapply', result['copy'], 'fresh.json', 'bad.json', cwd=d, error='conflicting explicit edits')
    rebuilt = cli('rebuild', result['record'], 'fresh.json', 'rebuilt')
    actual = rows(read(d / rebuilt['pack']))[key]
    assert actual['params'] == dict(cap['params'], color=[19, 206, 55]) and actual['material'] == 'jade'
    fresh['edits'][-1]['params']['sides'] = 20
    save(d / 'collision.json', fresh)
    conflict = cli('rebuild', result['record'], 'collision.json', 'candidate')
    assert not conflict['ok'] and not conflict['complete'] and conflict['conflicts'] == 1
    assert conflict['issues'][0]['field'] == 'sides'
    assert 'record' not in conflict and not (d / 'candidate/record.json').exists()
    patch = read(d / conflict['copy'])['edits'][-1]['params']
    assert patch['profile'] == profile and patch['sides'] == 20
    cli('locate', conflict['copy'], '--id', key, '--save', 'bad-pick')
    cli('try-edit', 'bad-pick', '{"sides":25}', 'blocked')
    run('accept', 'blocked', original, 'bad', cwd=d, error='unresolved candidate')
    assert (d / source).read_bytes() == old
    print('OK  real styled original, SDK leaf, current selection and keep, 65 unchanged, partial conflict, legacy refusal')


def world(d):
    cli = lambda *args: json.loads(run(*args, cwd=d))
    start = plan()
    save(d / 'plan.json', start)
    source = cli('world-plan', 'plan.json', 'base')['world']
    old = (d / source).read_bytes()
    pack = cli('world-pack', source, 'old', 'old')['pack']
    cli('locate', source, '--id', SIGN, '--save', 'initial')
    cli('try-edit', 'initial', json.dumps(BLUE), 'blue')
    a = cli('accept', 'blue', pack, 'a')
    run("rebuild", a["record"], "plan.json", "unsafe", "--follow-ground", cwd=d, error="recorded automatic grounding")
    assert not (d/"unsafe").exists()
    previous = (d / a['record']).read_bytes()
    assert a['rounds'] == 1 and a['verifiedFields'] == 3 and a['unchanged'] == 221
    cli('try-edit', a['pick'], json.dumps(dict(color=RED)), 'red')
    b = cli('accept', 'red', a['pack'], 'b', '--after', a['record'])
    assert json.loads(run('take', b['pick'], 'paint', '--work', 'red', cwd=d))['edit'] == {'.': {'color': RED}}
    for n, item in enumerate((a, b), 1):
        rerun = cli('rebuild', b['record'], item['plan'], 'recheck' + str(n))
        assert rerun['ok'] and rerun['matchedRounds'] == n
        compare(d, b['pack'], rerun['pack'])
    changed = read(d / b['plan'])
    changed['edits'][0]['params']['bevel'] = .04
    save(d / 'mixed.json', changed)
    mixed = cli('rebuild', b['record'], 'mixed.json', 'mixed')
    assert not mixed['ok'] and mixed['matchedRounds'] == 0 and read(d / mixed['plan']) == changed
    cli('keep', b['pick'], 'sign@1')
    placed = cli('place', 'sign@1', '-', 'proof')
    assert rows(read(d / placed['pack']))['item']['params']['color'] == RED
    cli('try-edit', a['pick'], '{"smooth":false}', 'matte')
    run('accept', 'matte', a['pack'], 'bad', '--after', b['record'], cwd=d, error='wrong adoption source')
    (d / a['record']).unlink()
    run('accept', 'matte', a['pack'], 'bad', cwd=d, error='missing record')
    (d / a['record']).write_bytes(previous)
    c = cli('accept', 'matte', a['pack'], 'c')
    assert c['rounds'] == b['rounds'] == 2 and c['verifiedFields'] == 4
    assert (d / a['record']).read_bytes() == previous and (d / source).read_bytes() == old
    # Only ship the embedded chain. No previous file, preview, pack or script.
    new = d / 'reader'
    init(new)
    fresh = deepcopy(start)
    fresh['zones'].append(dict(id='extra', width=8, depth=8, position=[18, 0, 0]))
    save(new / 'input.json', fresh)
    for item in (a,b,c):
        path = Path(item['record']).parent.name + '.json'
        shutil.copyfile(d / item['record'], new / path)
        report = json.loads(run('rebuild', path, 'input.json', path+'-new', cwd=new))
        assert report['ok'] and report['complete'] and report['verifiedFields'] == item['verifiedFields']
        compare(d, item['pack'], new / report['pack'])
    material = rows(read(new / 'c.json-new/pack-old.json'))[SIGN]['params']
    assert not material['smooth'] and all(material[k] == v for k,v in BLUE.items())
    for damage in ('missing', 'order', 'content', 'other'):
        data = read(new / 'c.json')
        if damage == 'missing':
            data['rounds'].pop(0)
        elif damage == 'order':
            data['rounds'].reverse()
        elif damage == 'content':
            data['rounds'][0]['snapshot']['changes'][0]['adopted']['edit'].pop('color')
        else:
            data['rounds'][1] = read(new / 'b.json')['rounds'][1]
        save(new / 'broken.json', data)
        run('rebuild', 'broken.json', 'input.json', 'bad', cwd=new, error='record')
    run('rebuild', 'b.json', 'examples/luggage.json', 'bad', cwd=new, error='kinds differ')
    assert not (new / 'bad').exists()
    # Standalone repro of a shifted global key and an explicit color conflict.
    fresh['edits'] = [note({'color': [3,4,5]})]
    save(new / 'clash.json', fresh)
    blocked = json.loads(run('rebuild','b.json','clash.json','clash',cwd=new))
    assert not blocked['ok'] and not (new / 'clash/record.json').exists()
    assert read(new / blocked['plan'])['edits'] == [note(dict(BLUE,color=[3,4,5]))]
    fresh.pop('edits')
    fresh['scene'][0]['slots'][0]['position'][0] = 7
    save(new / 'drift.json', fresh)
    moved = json.loads(run('rebuild','c.json','drift.json','moved',cwd=new))
    assert not moved['ok'] and moved['issues'][0]['kind'] == 'moved'
    print('OK  cumulative branches, red selection, rollback, relocated reader, missing/altered rounds, drift and conflicts')




def nested_ground(d):
    init(d)
    cli = lambda *args: json.loads(run(*args, cwd=d))
    start = plan()
    start['zones'] = dict(width=18, depth=8, rows=1, columns=2)
    start['land'] = dict(step=2)
    save(d/'flat.json', start)
    world = cli('world-plan', 'flat.json', 'flat')['world']
    key = cli('locate', world, '--id', SIGN, '--save', 'sign')['zone']
    original = cli('world-pack', world, 'initial', key)['pack']
    cli('try-edit', 'sign', json.dumps(BLUE), 'blue')
    kept = cli('accept', 'blue', original, 'adopted')
    raised = cli('land', 'flat.json', '--expand')
    raised['land']['terrain'][2][2] += 1
    save(d/'next.json', raised)
    result = cli('rebuild', kept['record'], 'next.json', 'next', '--follow-ground')
    proof, = result['ground']
    assert proof['id'] == SIGN and proof['deltaY'] == 1 and proof['oldY'] != 0
    assert result['ok'] and rows(read(d/result['pack']))[SIGN]['params']['color'] == BLUE['color']
    print('OK  grounded child and all ancestor poses', SIGN)


def interleaved(d, world):
    """A and B came from different rounds. Regenerate B alone."""
    init(d)
    cli = lambda *args: json.loads(run(*args, cwd=d))
    if world:
        source = plan()
        source['zones'][0]['width'] = 9
        source['zones'].append(dict(id='other', width=9, depth=8, position=[9, 0, 0]))
        save(d / 'base.json', source)
        origin = cli('world-plan', 'base.json', 'start')['world']
        first, second = SIGN, SIGN.replace('/a/', '/b/')
        field, v1, v2, outside = 'color', BLUE['color'], RED, [3, 4, 5]
    else:
        origin = 'examples/luggage.json'
        first, second = 'pair/r0c1/boss', 'pair/r0c0/boss'
        field, v1, v2, outside = 'sides', 20, 28, 22
    for key, value, name in [(first, v1, 'a'), (second, v2, 'b'), (first, v2, 'c')]:
        zone = 'other' if key == second else 'old'
        pack = (cli('world-pack', origin, name+'-pack', zone) if world
                else cli('pack', origin, name+'-pack'))['pack']
        cli('locate', origin, '--id', key, '--save', name+'.pick')
        patch = BLUE if world and name == 'a' else {field: value}
        cli('try-edit', name+'.pick', json.dumps(patch), name+'-work')
        adopted = cli('accept', name+'-work', pack, name)
        origin = adopted['copy']
    inputs = 'plan' if world else 'copy'
    current = read(d / adopted[inputs])
    edit = next(x for x in current['edits'] if x['id'] == second)
    current['edits'].remove(edit)
    save(d / 'partial.json', current)
    replay = cli('rebuild', adopted['record'], 'partial.json', 'recovered')
    assert replay['complete'] and replay['verifiedFields'] == (4 if world else 2)
    assert read(d / replay[inputs]) == read(d / adopted[inputs])
    compare(d, replay['pack'], adopted['pack'])
    edit['params'][field] = outside
    current['edits'].append(edit)
    save(d / 'outside.json', current)
    blocked = cli('rebuild', adopted['record'], 'outside.json', 'conflicted')
    assert not blocked['ok'] and blocked['conflicts'] == 1
    assert blocked['issues'][0]['id'] == second and blocked['issues'][0]['field'] == field
    assert read(d / blocked[inputs]) == current
    assert not (d / 'conflicted/record.json').exists()
    if world:
        current['scene'][0]['slots'][0]['position'][0] = 5
        save(d / 'moved.json', current)
        moved = cli('rebuild', adopted['record'], 'moved.json', 'moved')
        assert any(x['id'] == first and x['kind'] == 'moved' for x in moved['issues'])
    print('OK  independent replay and third-party conflict', first, second)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--keep', type=Path)
    keep = parser.parse_args().keep
    subprocess.run(['moon', 'build', '--target', 'native', '--debug'], cwd=ROOT, check=True)
    with TemporaryDirectory() as tmp:
        folder = keep.resolve() if keep else Path(tmp)
        if keep:
            folder.mkdir()
        init(folder)
        recipe(folder)
        world(folder)
        interleaved(folder / 'pair', False)
        interleaved(folder / 'zones', True)
        nested_ground(folder / 'nested')
