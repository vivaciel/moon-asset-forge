"""用真实配方导出两稿，检查单页可离线读取和无效输入。"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from build import build, load_story  # noqa: E402 (import local helper after bytecode setup)


def verify(root, forge, three):
    story = root / 'story.json'
    page = root / 'index.html'
    stages = []
    for key, flags in [('rough', ['--draft']), ('detail', [])]:
        subprocess.run([forge, 'pack', 'examples/cafe.json', root / key, *flags], check=True)
        stages.append(dict(id=key, pack=f'{key}/pack.json', title='一稿', summary='看窗边的椅子'))
    title = '</script><script>bad()</script>'
    data = dict(title=title, stages=stages, views=[
        dict(name='全景', eye=[5, 7, 10], target=[0, .45, 0]),
        dict(name='进店', eye=[0, 1.43, 3.1], target=[-1.8, .8, -1], fov=60),
    ])

    def write():
        story.write_text(json.dumps(data), encoding='utf-8')

    write()
    build(story, three, page)
    html = page.read_text(encoding='utf-8')
    assert title not in html and str(root.resolve()) not in html
    body = html.split('id="data" type="application/json">')[1].split('</script>')[0]
    options, packs, sources, engine = json.loads(body)
    assert options['title'] == options['project'] == title
    assert len(packs) == 2 and len(sources) > 0 and 'MIT License' in engine[3]
    pack = root / stages[0]['pack']
    raw = json.loads(pack.read_bytes())
    files = [pack] + [pack.parent / raw['meshes'][k] for k in sorted(raw['meshes'])]
    digests = b''.join(hashlib.sha256(f.read_bytes()).digest() for f in files)
    revision = hashlib.sha256(b'forge.journey.pack.v2\0' + digests).hexdigest()
    assert options['stages'][0]['revision'] == revision
    old = files[1].read_bytes()
    files[1].write_bytes(old + b' ')
    assert load_story(story)[0]['stages'][0]['revision'] != revision
    files[1].write_bytes(old)

    def reject(reason):
        write()
        try:
            load_story(story)
        except ValueError as exc:
            assert reason in str(exc), exc
        else:
            raise AssertionError(f'没有拒绝 {reason}')

    stages[1]['id'] = 'rough'
    reject('稿次 ID 重复')
    stages[1]['id'] = 'detail'
    for path in (str(pack.resolve()), '../outside.json'):
        stages[0]['pack'] = path
        reject('相对 JSON 路径')
    stages[0]['pack'] = 'rough/pack.json'
    data['views'][0]['fov'] = 180
    reject('机位参数无效')
    data['views'][0]['fov'] = 43
    raw = json.loads(pack.read_bytes())
    key = next(iter(raw['meshes']))
    raw['meshes'][key] = '../story.json'
    pack.write_text(json.dumps(raw), encoding='utf-8')
    reject('相对 JSON 路径')
    print('通过两稿打包、原稿指纹、许可、文本转义与五个失败用例')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--forge', type=Path, default=Path('_build/native/debug/build/cmd/forge/forge.exe'))
    parser.add_argument('--three', type=Path, required=True)
    args = parser.parse_args()
    out = Path('out/journey')
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as folder:
        verify(Path(folder), args.forge, args.three)
