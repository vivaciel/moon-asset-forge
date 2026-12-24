"""把若干次真实的 forge pack 做成一页离线的三维回顾。"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
INSPECTOR = HERE.parent / 'inspector'
sys.dont_write_bytecode = True
sys.path.insert(0, str(INSPECTOR))
from preview_pack import program, read  # noqa: E402 (import local helper after bytecode setup)


def check(condition, message):
    if not condition:
        raise ValueError(message)


def name(value):
    check(isinstance(value, str) and value.strip(), '需要非空名称或 ID')
    return value


def within(parent, relative):
    path = Path(name(relative))
    resolved = (parent / path).resolve()
    check(not path.is_absolute() and parent.resolve() in resolved.parents
          and resolved.suffix == '.json', f'需要目录内的相对 JSON 路径 {path}')
    return resolved


def numbers(values, length):
    return (isinstance(values, list) and len(values) == length and
            all(type(n) in (float, int) and math.isfinite(n) for n in values))


def load_pack(file, sources):
    raw = file.read_bytes()
    data = json.loads(raw)
    check(data['packVersion'] == 1 and data['rotation'] == 'XYZW'
          and data['unit'] == 'm' and data['up'] == '+Y'
          and data['handedness'] == 'right', f'不支持的 pack {file}')
    # 清单已绑定键、路径及数量。用固定 32 字节摘要分隔各份输入，
    # 即使原型已缓存，每稿也核对自己目录内的文件。
    revision = hashlib.sha256(b'forge.journey.pack.v2\0')
    revision.update(hashlib.sha256(raw).digest())
    for key, filename in sorted(data['meshes'].items()):
        mesh_raw = within(file.parent, filename).read_bytes()
        revision.update(hashlib.sha256(mesh_raw).digest())
        mesh = json.loads(mesh_raw)
        if key in sources:
            check(mesh == sources[key], f'同名网格内容有别 {key}')
            continue
        size = len(mesh['positions'])
        index = mesh['indices']
        check(size and size % 3 == 0 and index and len(index) % 3 == 0 and
              all(type(i) is int and 0 <= i < size // 3 for i in index) and
              all(numbers(mesh[k], size) for k in ('positions', 'normals', 'colors')),
              f'网格数据无效 {key}')
        sources[key] = {k: mesh[k] for k in ('positions', 'normals', 'colors', 'indices')}
    for key, material in data['materials'].items():
        color = material['baseColor']
        values = [material['roughness'], material['metallic']]
        check(numbers(color, 3) and numbers(values, 2) and
              all(0 <= v <= 1 for v in color + values), f'{key} 材质无效')
    rows = []
    ids = set()
    zone = data.get('zone')
    if zone is not None:
        name(zone['id'])
    for row in ([zone] if zone else []) + data['instances']:
        check(numbers(row['position'], 3) and numbers(row['rotation'], 4) and
              numbers(row['scale'], 3), f'变换无效 {file}')
        if zone is not None and row is zone:
            continue
        key = name(row['id'])
        name(row['asset'])
        check(key not in ids, f'实例 ID 重复 {key}')
        ids.add(key)
        check(not row.get('external'), f'请交付含本地网格的 pack，外部资源 {key} 无法加载')
        if row.get('mesh'):
            check(row['mesh'] in data['meshes'] and row['material'] in data['materials'],
                  f'网格或材质缺失 {key}')
        rows.append({k: row[k] for k in ('id', 'asset', 'parent', 'position', 'rotation',
                                        'scale', 'mesh', 'material') if k in row})
    parents = {r['id']: r.get('parent') for r in rows}
    for key in parents:
        depth = 0
        while key is not None:
            check(key in ids and depth <= 64, f'层级无效 {key}')
            key = parents[key]
            depth += 1
    check(any(r.get('mesh') for r in rows), f'没有可显示的网格 {file}')
    return dict(zone=zone, nodes=rows, materials=data['materials']), revision.hexdigest()


def load_story(file):
    story = read(file)
    title = name(story['title'])
    project = name(story.get('project', title))
    stages, packs, sources, ids = [], [], {}, set()
    for stage in story['stages']:
        key = name(stage['id'])
        check(key not in ids, f'稿次 ID 重复 {key}')
        ids.add(key)
        pack, revision = load_pack(within(file.parent, stage['pack']), sources)
        stages.append(dict(id=key, title=name(stage['title']), summary=name(stage['summary']),
                           revision=revision))
        packs.append(pack)
    views = story['views']
    check(stages and views, '至少需要一稿和一个机位')
    for view in views:
        check(name(view['name']) and numbers(view['eye'], 3) and numbers(view['target'], 3)
              and view['eye'] != view['target'] and numbers([view.get('fov', 43)], 1)
              and 1 < view.get('fov', 43) < 170,
              '机位参数无效')
    for key in ('labels', 'finishes'):
        check(isinstance(story.get(key, {}), dict) and
              all(isinstance(v, str) for v in story.get(key, {}).values()), f'{key} 应为字符串映射')
    return (dict(title=title, project=project, stages=stages, views=views,
                 labels=story.get('labels', {}), finishes=story.get('finishes', {})), packs, sources)


def render_source():
    # 共享场景初始化、实例分批与照明，边界由检查器的成对注释声明。
    js = (INSPECTOR / 'inspect.mjs').read_text(encoding='utf-8')
    template = (HERE / 'render.mjs').read_text(encoding='utf-8')
    for tag in ('init', 'batches', 'light'):
        start, end = f'// <forge:{tag}>', f'// </forge:{tag}>'
        check(js.count(start) == js.count(end) == 1 and js.index(start) < js.index(end),
              f'请检查 inspect.mjs 的共享区段 {tag}')
        section = js.partition(start)[2].partition(end)[0]
        template = template.replace('/* ' + tag.upper() + ' */', section)
    return template.replace('/* LOOK */', (HERE / 'berry.glsl').read_text(encoding='utf-8'))


def build(file, three, output):
    check(output.suffix == '.html', '输出请用 .html')
    story, packs, sources = load_story(file)
    data = json.dumps([story, packs, sources, program(three)], allow_nan=False,
                      ensure_ascii=False, separators=(',', ':')).replace('<', r'\u003c')
    html = (HERE / 'index.html').read_text(encoding='utf-8')
    app = (HERE / 'app.mjs').read_text(encoding='utf-8')
    html = html.replace('/* APP */', render_source() + '\n' + app).replace('/* DATA */', data)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(html, encoding='utf-8')
    print(output, len(story['stages']), '稿', len(sources), '份原型', output.stat().st_size, 'bytes')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('story', type=Path)
    parser.add_argument('--three', type=Path, required=True, help='three-0.174.0.tgz')
    parser.add_argument('-o', '--output', type=Path, required=True)
    args = parser.parse_args()
    try:
        build(args.story, args.three, args.output)
    except (ValueError, KeyError, TypeError, OSError, OverflowError, AttributeError, RecursionError) as exc:
        parser.error(str(exc))
