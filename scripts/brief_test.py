"""The detailed payload is authoritative. Reducing stdout must not change files."""
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from focus import ROOT, read, rows, run, save


def test(d):
    source = 'examples/luggage.json'
    style = 'worlds/lacquer.json'
    key = 'pair/r0c1/boss'
    profile = [[round(i / 47, 6), round(1 - i / 100, 6), 0] for i in range(48)]
    patch = dict(sides=20, profile=profile)
    save(d / 'patch.json', patch)
    run('pack', source, d / 'original', style)
    run('locate', source, '--id', key, '--save', d / 'initial')
    short, full = [], []

    def check(name, *args):
        detail = d / (name + '.txt')
        raw = run(*args, '--brief', detail)
        a, b = json.loads(raw), read(detail)
        assert a['details'] == str(detail)
        for field in ('status', 'scope', 'changed', 'unchanged', 'next', 'omitted',
                      'unchecked', 'conflicts', 'warnings', 'uncheckedAspects'):
            assert a.get(field) == b.get(field)
        assert '0.021277' not in raw
        short.append(a)
        full.append(b)
        return a, b

    run('try-edit', d / 'initial', '@' + str(d / 'patch.json'), d / 'bad',
        '--brief', d / 'patch.json', error='already exists')
    assert not (d / 'bad').exists()
    alias = str(d) + '/./collision.json'
    collision = d / 'collision.json'
    run('locate', source, '--id', key, '--save', collision, '--brief', alias, error='already exists')
    run('try-edit', d / 'initial', '{"sides":21}', collision, '--brief', alias, error='already exists')
    assert not collision.exists()
    work = d / 'work'
    a, b = check('try', 'try-edit', d / 'initial', '@' + str(d / 'patch.json'), work)
    stamp = a['edit']['.']['profile']
    assert stamp['rows'] == 48 and stamp['hash'] and b['edit']['.'] == patch
    run('focus-apply', work, alias, '--brief', collision, error='already exists')
    assert not collision.exists()
    a, _ = check('apply', 'focus-apply', work)
    copy = a['copy']
    assert a['edits'][0]['params']['profile'] == stamp
    a, b = check('verify', 'check-edit', work, d / 'original/pack.json', style)
    assert b == json.loads(run('check-edit', work, d / 'original/pack.json', style))
    assert a['unchanged'] == 65 and a['changes'][0]['params']['profile'][1] == stamp
    a, _ = check('select', 'locate', copy, '--id', key, '--save', d / 'pick')
    assert a['hits'][0]['params']['profile'] == stamp
    a, _ = check('take', 'take', d / 'pick', d / 'intent', '--work', work)
    assert a['edit']['.']['profile'] == stamp
    left = 'pair/r0c0/boss'
    a, b = check('reuse', 'reuse', d / 'intent', d / 'test', '--style', style, '--ids', left)
    assert a['impact']['unchanged'] == 65 and a['applied'] == 1
    assert rows(read(Path(b['pack'])))[left]['params']['profile'] == profile
    path = d / 'lib.json'
    args = ['collect', 'project/cafe.json', 'saved', 'coralChair']
    result = json.loads(run(*args, '--out', path))
    assert read(path) == json.loads(run(*args)) and result['assets'] > 1
    run(*args, '--out', path, error='already exists')
    print('OK  six concise replies, complete detail, 48-point patch file, 65 unchanged, new library only')


if __name__ == '__main__':
    subprocess.run(['moon', 'build', '--target', 'native', '--debug'], cwd=ROOT, check=True)
    with TemporaryDirectory() as folder:
        test(Path(folder))
