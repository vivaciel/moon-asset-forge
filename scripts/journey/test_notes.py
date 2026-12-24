"""用真实的 pack 测试手记。可额外传入莓铃湾的 story.json。"""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
FORGE = ROOT / '_build/native/debug/build/cmd/forge/forge.exe'


def save(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False), encoding='utf8')


def read(path):
    return json.loads(path.read_bytes())


def revision(path):
    raw = path.read_bytes()
    files = json.loads(raw)['meshes']
    parts = [hashlib.sha256(raw).digest()]
    parts.extend(hashlib.sha256((path.parent/files[k]).read_bytes()).digest() for k in sorted(files))
    return hashlib.sha256(b'forge.journey.pack.v2\0' + b''.join(parts)).hexdigest()


def check(story, feedback, *args, ok=True):
    process = subprocess.run([sys.executable, HERE/'check_notes.py', story,
                              *([feedback] if feedback else []), *args],
                             capture_output=True, text=True, timeout=30)
    assert process.returncode == (0 if ok else 1), (process.stdout, process.stderr)
    result = json.loads(process.stdout)
    assert result['ok'] is ok, result
    return result


def cases(d):
    world, story, notes = d/'world.json', d/'story.json', d/'feedback.json'
    data = read(ROOT/'examples/luggage.json')
    zone = dict(id='pier', recipe='case.json', width=3, depth=1.4, position=[3,0,4], yaw=90)
    save(world, dict(format=1, seed=467, zones=[zone]))
    stages = []
    for key in ('one', 'two', 'three'):
        if key == 'two':
            data['scene'].append(dict(id='extra', asset='decoration', position=[.2,0,1.1]))
            data['assets'].append(dict(id='decoration', source='forge/block@1',
                                       params=dict(size=[.1,.1,.1])))
        if key == 'three':
            data['edits'][0]['params']['color'] = [0, 60, 160]
        save(d/'case.json', data)
        subprocess.run([FORGE, 'world-pack', world, d/key, 'pier'], cwd=ROOT, check=True,
                       stdout=subprocess.DEVNULL)
        stages.append(dict(id=key, pack=key+'/pack-pier.json', title=key, summary=key))
    save(story, dict(project='test', title='展柜', stages=stages,
                     views=[dict(name='正面', eye=[3,1,6], target=[3,0,2])]))
    original = d/'one/pack-pier.json'
    body = 'pair/r0c1/body'
    note = dict(stage='one', revision=revision(original), id=body, zone='pier',
                point=[3.72,.25,2.061], intent='keep', text='',
                camera=dict(eye=[6,1,2], target=[3.4,.25,2.061], fov=40, aspect=1.25))
    doc = dict(format=1, title='展柜', project='test', stage='two', notes=[note])
    assert check(story, None)['notes'] == []
    save(notes, dict(doc, notes=[]))
    assert check(story, notes)['notes'] == []
    save(notes, doc)
    assert check(story, notes, '--to', 'two')['notes'][0]['status'] == 'kept'
    assert check(story, notes, ok=False)['notes'][0]['changes']['colors'] == body
    for kind in ['like', 'build', 'comment']:
        save(notes, dict(doc, notes=[dict(note, intent=kind, text='想在这里开店')]))
        hint = check(story, notes)['notes'][0]
        assert hint['status'] == 'hint' and hint['point'] == note['point'] and hint['text'] == '想在这里开店'
    save(notes, dict(doc, project='other'))
    assert 'project' in check(story, notes, ok=False)['error']
    for patch in (dict(revision='stale'), dict(id='missing'), dict(zone='wrong'),
                  dict(stage='old'), dict(point=[0,0,0]), dict(intent='unknown'),
                  dict(camera={'eye': []}), dict(intent='build', text='')):
        save(notes, dict(doc, notes=[dict(note, **patch)]))
        assert check(story, notes, ok=False)['notes'][0]['status'] == 'invalid'
    print('OK  no feedback, rotated zone, extra object, colour change, hints, wrong project or stale source')

    save(notes, doc)
    shutil.copytree(original.parent, d/'next')
    pack = d/'next'/original.name
    def expect(data, reason):
        save(pack, data)
        report = check(story, notes, '--pack', pack, ok=False)
        assert reason in report['notes'][0]['changes'], report

    for key, reason in [(body, 'transform'), ('pair/r0c1', 'ancestor'), (None, 'zoneTransform')]:
        data = read(original)
        row = data['zone'] if key is None else next(r for r in data['instances'] if r['id'] == key)
        row['position'][0] += .25
        expect(data, reason)
    data = read(original)
    data['instances'] = [r for r in data['instances'] if r['id'] != body]
    expect(data, 'missing')
    data = read(original)
    part = next(r for r in data['instances'] if r['id'] == body)
    data['instances'].append(dict(part, id='other-path', parent=body))
    expect(data, 'added')
    data = read(original)
    data['materials'][part['material']]['baseColor'][0] = .5
    expect(data, 'material')
    data = read(original)
    mesh = data['meshes'][part['mesh']]
    geometry = read(original.parent/mesh)
    for channel in ('colors', 'positions', 'normals', 'indices'):
        altered = read(original.parent/mesh)
        if channel == 'indices':
            altered[channel][:2] = reversed(altered[channel][:2])
        else:
            altered[channel][0] += .001
        save(pack.parent/mesh, altered)
        expect(data, channel)
    save(pack.parent/mesh, geometry)
    data['meshes']['alias'] = mesh
    for row in data['instances']:
        if row.get('mesh') == part['mesh']:
            row['mesh'] = 'alias'
    save(pack, data)
    assert check(story, notes, '--pack', pack)['notes'][0]['status'] == 'kept'
    # 子件不以父 ID 开头。只改子件时也应保留层级约束。
    second = d/'two/pack-pier.json'
    data = read(second)
    child = next(r for r in data['instances'] if r['id'] == 'extra')
    child['parent'] = body
    save(second, data)
    save(notes, dict(doc, notes=[dict(note, stage='two', revision=revision(second))]))
    child['scale'] = [2, 2, 2]
    save(pack, data)
    shutil.copytree(second.parent/'meshes', pack.parent/'meshes', dirs_exist_ok=True)
    expect(data, 'transform')
    assert revision(original) == note['revision'] and read(original.parent/mesh) == geometry
    print('OK  missing, moved, ancestor, zone, descendant, material, same-key mesh changes, equivalent alias')

    # 即使目标和原稿共用一份网格，也能识别手记写下后被替换的单个颜色值。
    save(notes, doc)
    assert check(story, notes, '--to', 'one')['notes'][0]['status'] == 'kept'
    manifest = original.read_bytes()
    source = original.parent/mesh
    raw = source.read_bytes()
    start = raw.index(b'[', raw.index(b'"colors"')) + 1
    end = raw.index(b',', start)
    value = b'0.25' if geometry['colors'][0] != .25 else b'0.5'
    source.write_bytes(raw[:start] + value + raw[end:])
    assert original.read_bytes() == manifest and revision(original) != note['revision']
    stale = check(story, notes, '--to', 'one', ok=False)['notes'][0]
    assert stale['status'] == 'invalid' and 'revision' in stale['error']
    source.write_bytes(raw)
    assert check(story, notes, '--to', 'one')['notes'][0]['status'] == 'kept'
    print('OK  a single source vertex colour change invalidates notes even against the same stage')


def tide(d, story):
    data = read(story)
    stages = {s['id']: story.parent/s['pack'] for s in data['stages']}
    note = dict(stage='s3', revision=revision(stages['s3']), id='avenue/mark1',
                intent='keep', point=[10,2,1.5], text='')
    lens = dict(note, id='beacon/lens', point=[-15,10.35,-4])
    path = d/'tide-notes.json'
    save(path, dict(format=1, project=data['project'], title=data['title'], stage='s3',
                    notes=[lens, dict(note, intent='like'), note]))
    result = check(story, path, '--to', 's4', ok=False)
    assert [r['status'] for r in result['notes']] == ['kept', 'hint', 'blocked'], result
    assert 'positions' in result['notes'][2]['changes']
    print(json.dumps(result, ensure_ascii=False))


if __name__ == '__main__':
    subprocess.run(['moon', 'build', '--target', 'native', '--debug'], cwd=ROOT, check=True)
    with TemporaryDirectory() as directory:
        cases(Path(directory))
        if len(sys.argv) > 1:
            tide(Path(directory), Path(sys.argv[1]))
