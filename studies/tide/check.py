"""在 make.py 的导出结果上检查跨稿稳定性、冻结、单件改稿及失败样例。"""
from filecmp import cmp
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'out/tide'
FORGE = ROOT / '_build/native/debug/build/cmd/forge/forge.exe'
TREE, SEAT = 'avenue/mark1', 'cafe/seaTable/left/seat'


def run(*args):
    return subprocess.check_output([FORGE, *args], cwd=ROOT)


def nodes(path):
    rows = json.loads(path.read_bytes())['instances']
    result = {row['id']: row for row in rows}
    assert len(rows) == len(result), path
    return result


def stages():
    previous = {}
    for key in ['s1', 's2', 's3', 's4']:
        current = nodes(OUT / key / 'pack.json')
        assert previous.keys() < current.keys()
        changed = {k for k, old in previous.items() if old != current[k]}
        assert changed == ({TREE} if key == 's4' else set()), changed
        if changed:
            old = previous[TREE]
            new = current[TREE]
            assert old['mesh'] != new['mesh']
            assert new == dict(old, params=dict(old['params'], height=2.34, taper=.59), mesh=new['mesh'])
        print(key, len(current), 'nodes, modified', sorted(changed))
        previous = current


def refinement(tmp):
    original = OUT / 's4'
    recipe = original / 'recipe.json'
    locked = tmp / 'frozen.json'
    locked.write_bytes(run('freeze', recipe))
    run('build', locked, tmp / 'copy')
    for file in ['layout.json', 'scene.obj']:
        assert cmp(original / file, tmp / 'copy' / file, shallow=False), file
    work = tmp / 'seat'
    run('focus', recipe, 'cafe/seaTable', work)
    color = [91, 162, 188]
    (work / 'edit.json').write_text(json.dumps({'left/seat': {'color': color}}))
    run('focus-preview', work, 'left/seat')
    run('focus-apply', work)
    run('build', work / 'result.json', work / 'full')
    expected = nodes(original / 'layout.json')
    assert expected[SEAT]['params']['color'] != color
    expected[SEAT]['params']['color'] = color
    assert expected == nodes(work / 'full/layout.json')
    bad = json.loads(recipe.read_bytes())
    edit = next(rule for rule in bad['edits'] if rule['id'] == TREE)
    edit['params']['radius'] = .55
    test = tmp / 'bad.json'
    test.write_text(json.dumps(bad))
    failed = subprocess.run([FORGE, 'check', test], cwd=ROOT, capture_output=True)
    assert failed.returncode and b'radius' in failed.stdout + failed.stderr
    print('PASS: frozen layout + OBJ, one changed seat, incompatible tree radius rejected')


if __name__ == '__main__':
    stages()
    with TemporaryDirectory(dir=OUT) as tmp:
        refinement(Path(tmp))
