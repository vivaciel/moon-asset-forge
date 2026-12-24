"""Verify saved selections, isolated proposals, explicit adoption and full pack checks."""
import argparse
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save
from scope_test import snapshot


def lamp(d):
    source, labels, pick = d / 'lamp.json', d / 'labels.json', d / 'pick.json'
    work = d / 'trial'
    source.write_bytes((ROOT / 'examples/lamp-row.json').read_bytes())
    old = source.read_bytes()
    key = 'row/r0c1/shaft'
    story = {'labels': {key: '中灯柱'}}
    save(labels, story)
    found = json.loads(run('locate', source, '中灯柱', '--labels', labels, '--save', pick))
    assert found['hits'][0]['edit'] == {'height': .32}
    original_pick = pick.read_bytes()
    change = '{"height":0.49}'
    trial = ['try-edit', pick, change, work]
    save(labels, {'labels': {**story['labels'], 'row/r0c0/shaft': '中灯柱'}})
    run(*trial, error='stale')
    save(labels, story)
    save(source, dict(read(source), seed=1250))
    run(*trial, error='stale')
    source.write_bytes(old)
    wrong = read(pick)
    wrong['hit']['asset'] = 'wrong'
    save(pick, wrong)
    run(*trial, error='stale')
    pick.write_bytes(original_pick)
    for patch in ['{}', '{"color":[-1,0,0]}', '{"height":1.8}', '{"height":0.4,"height":0.5}']:
        run('try-edit', pick, patch, work, error='error:')
    assert not work.exists() and pick.read_bytes() == original_pick
    result = json.loads(run(*trial))
    assert result['status'] == 'expand' and result['scope'] == 'row/r0c1'
    assert result['changed'] == 4 and [x['id'] for x in result['changes'] if x['direct']] == [key]
    assert read(work / 'edit.json') == {'shaft': {'height': .49}}
    assert not (work / 'result.json').exists()
    preview = snapshot(work)
    run(*trial, error='already exists')
    run('try-edit', pick, '{"height":-2}', d / 'invalid', error='error:')
    assert preview == snapshot(work)
    round_dir = d / 'round'
    run('focus-review', work, round_dir)
    run('focus-apply', round_dir)
    pack = d / 'base/pack.json'
    run('pack', source, pack.parent)
    args = ['check-edit', round_dir, pack]
    # Reject a changed adopted copy, then a wrong original mesh, without writing evidence.
    copy = round_dir / 'result.json'
    saved = copy.read_bytes()
    copy.write_bytes(old)
    run(*args, error='copy differs')
    copy.write_bytes(saved)
    proto = pack.parent / next(iter(read(pack)['meshes'].values()))
    raw = proto.read_bytes()
    proto.write_bytes(b'{}')
    run(*args, error='prototype content mismatch')
    assert not (round_dir / 'verified').exists()
    proto.write_bytes(raw)
    report = json.loads(run(*args))
    assert report['unchanged'] == 11 and report['changed'] == 4 and report['meshChanges'] == 1
    assert json.loads(run(*args)) == report
    out = Path(report['pack'])
    manifest = out.read_bytes()
    out.write_bytes(b'{}')
    run(*args, error='pack differs')
    assert out.read_bytes() == b'{}'
    out.write_bytes(manifest)
    assert pick.read_bytes() == original_pick and source.read_bytes() == old
    assert preview == snapshot(work)
    print('OK  stale names, seed, asset, failed edits, protected preview, expansion and copy/mesh mismatch')


def district(d):
    world, template = d / 'world.json', d / 'block.json'
    for file in (world, template):
        file.write_bytes((ROOT / 'worlds/district' / file.name).read_bytes())
    original = world.read_bytes(), template.read_bytes()
    pick, work, copy = d / 'sign.json', d / 'sign', d / 'candidate.json'
    east = ['--zone', 'east0']
    hits = json.loads(run('locate', world, '招牌', *east))['hits']
    selected, = [h['id'] for h in hits if h['edited']]
    detail = json.loads(run('locate', world, *east, '--id', selected, '--save', pick))
    color = [31, 88, 80]
    assert detail['hits'][0]['edit'] == {'color': color}
    trial = json.loads(run('try-edit', pick, '{"segments":2}', work))
    assert trial['zone'] == 'east0' and trial['status'] == 'keep'
    assert trial['changed'] == 1 and trial['edit'] == {'.': {'segments': 2}}
    assert not copy.exists() and not (d / 'world.focus.json').exists()
    run('focus-apply', work, copy)
    packs = d / 'orig'
    for zone in ('east0', 'west0'):
        run('world-pack', world, packs, zone)
    run('check-edit', work, packs / 'pack-west0.json', '--copy', copy, error='pack differs')
    initial = packs / 'pack-east0.json'
    report = json.loads(run('check-edit', work, initial, '--copy', copy))
    assert report['changed'] == report['meshChanges'] == 1 and report['zone'] == 'east0'
    assert report['changes'][0]['params'] == {'segments': [1, 2]}
    assert rows(read(Path(report['pack'])))[selected]['params']['color'] == color
    for doc, folder in [(world, d / 'before'), (copy, d / 'after')]:
        run('world', doc, folder)
    for zone in read(world)['zones']:
        name = zone['id']
        a, b = [d / side / name / 'layout.json' for side in ('before', 'after')]
        if name == 'east0':
            before, after = rows(read(a)), rows(read(b))
            before[selected]['params']['segments'] = 2
            assert before == after
        else:
            assert a.read_bytes() == b.read_bytes()
    assert original == (world.read_bytes(), template.read_bytes())
    save(d / 'sign-result.json', report)
    print('OK  retained sign colour, rejected wrong zone, one changed row and 23 identical zone layouts')


def verify(d):
    lamp(d)
    district(d)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--keep', type=Path)
    args = parser.parse_args()
    subprocess.run(['moon', 'build', '--target', 'native', '--debug'], cwd=ROOT, check=True)
    if args.keep:
        args.keep.mkdir()
        verify(args.keep)
    else:
        with TemporaryDirectory() as tmp:
            verify(Path(tmp))
