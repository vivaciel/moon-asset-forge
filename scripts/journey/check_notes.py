"""只读核对回顾页的反馈。只有 keep 要求保留原对象。"""
import argparse
from collections import defaultdict
from itertools import product
import json
import math
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from build import check, load_pack, name, numbers, within  # noqa: E402 (import local helper after bytecode setup)


def read(file):
    def unique(items):
        obj = dict(items)
        check(len(obj) == len(items), f'{file} 包含重复字段')
        return obj
    return json.loads(file.read_bytes(), object_pairs_hook=unique)


def transform(row, point):
    # 与 pack 的 XYZW 约定相同，先缩放再旋转，最后平移。
    x, y, z, w = row['rotation']
    a, b, c = (s * p for s, p in zip(row['scale'], point))
    u, v, t = 2*(y*c-z*b), 2*(z*a-x*c), 2*(x*b-y*a)
    rotated = [a+w*u+y*t-z*v, b+w*v+z*u-x*t, c+w*t+x*v-y*u]
    return [r + d for r, d in zip(rotated, row['position'])]


class Snapshot:
    def __init__(self, file):
        # 不在两个目录间共用原型表。同名网格也要各自读文件、比较内容。
        self.meshes = {}
        data, self.revision = load_pack(file, self.meshes)
        self.zone = data['zone'] or {}
        self.materials = data['materials']
        self.rows = {r['id']: r for r in data['nodes']}
        self.children = defaultdict(list)
        for key, row in self.rows.items():
            self.children[row.get('parent')].append(key)

    def branch(self, key):
        yield key
        for child in self.children.get(key, []):
            yield from self.branch(child)

    def chain(self, key):
        while key is not None:
            row = self.rows[key]
            yield row
            key = row.get('parent')
        if self.zone:
            yield self.zone

    def hit(self, root, point):
        # 与回顾页一样，检查本地包围盒八角经祖先和分区变换后的世界范围。
        mesh = self.meshes.get(self.rows[root].get('mesh'))
        check(mesh, f'{root} 在原稿中没有可点选的网格')
        xyz = mesh['positions']
        axes = [xyz[i::3] for i in range(3)]
        corners = list(product(*[(min(v), max(v)) for v in axes]))
        for row in self.chain(root):
            corners = [transform(row, p) for p in corners]
        nearest = [min(max(p, min(axis)), max(axis)) for p, axis in zip(point, zip(*corners))]
        return math.dist(point, nearest) <= .001


def pose(row):
    return tuple(row.get(k) for k in ('position', 'rotation', 'scale'))


def changes(old, new, root):
    if old.zone.get('id') != new.zone.get('id'):
        return {'zone': '分区不匹配'}
    if root not in new.rows:
        return {'missing': root}
    # 各类只列第一个实例，方便按 ID 查找。不因兄弟节点或表的顺序变化而失败。
    diff = {}
    if pose(old.zone) != pose(new.zone):
        diff['zoneTransform'] = old.zone['id']
    for row in old.chain(old.rows[root].get('parent')):
        if row is old.zone:
            break
        key = row['id']
        other = new.rows.get(key)
        if not other or row.get('parent') != other.get('parent') or pose(row) != pose(other):
            diff['ancestor'] = key
            break
    previous, current = set(old.branch(root)), set(new.branch(root))
    if previous - current:
        diff['removed'] = min(previous - current)
    if current - previous:
        diff['added'] = min(current - previous)
    for key in sorted(previous & current):
        a, b = old.rows[key], new.rows[key]
        if a.get('parent') != b.get('parent') or pose(a) != pose(b):
            diff.setdefault('transform', key)
        if a['asset'] != b['asset']:
            diff.setdefault('asset', key)
        if bool(a.get('mesh')) != bool(b.get('mesh')):
            diff.setdefault('mesh', key)
        elif a.get('mesh'):
            left, right = old.meshes[a['mesh']], new.meshes[b['mesh']]
            for part in ('positions', 'indices', 'normals', 'colors'):
                if left[part] != right[part]:
                    diff.setdefault(part, key)
            if (a['material'] != b['material'] or
                    old.materials[a['material']] != new.materials[b['material']]):
                diff.setdefault('material', key)
    return diff


def validate(note, source):
    check(note.get('revision') == source.revision, 'revision 过期，请回到原稿复核')
    check(('zone' in note) == bool(source.zone) and note.get('zone') == source.zone.get('id'),
          'zone 与原稿分区不符')
    key = name(note['id'])
    check(key in source.rows, f'原稿找不到实例 {key}')
    intent, text = note['intent'], note['text']
    check(intent in ('keep', 'like', 'comment', 'build'), '未知 intent')
    check(isinstance(text, str) and len(text.encode('utf-16-le')) <= 1000, 'text 过长或无效')
    check(intent in ('keep', 'like') or text.strip(), '意见或建造请求需要文字')
    check(numbers(note['point'], 3) and source.hit(key, note['point']), 'point 在原稿对象范围外')
    if 'camera' in note:
        c = note['camera']
        check(numbers(c['eye'], 3) and numbers(c['target'], 3) and c['eye'] != c['target']
              and numbers([c['fov'], c['aspect']], 2) and 1 < c['fov'] < 170
              and c['aspect'] > 0, 'camera 无效')


def review(story_path, feedback=None, to=None, pack=None):
    story = read(story_path)
    project = name(story.get('project', story.get('title')))
    stages = {}
    for stage in story['stages']:
        key = name(stage['id'])
        check(key not in stages, f'重复稿次 {key}')
        stages[key] = stage['pack']
    check(stages, '没有稿次')
    target = to if to is not None else next(reversed(stages))
    check(target in stages, f'未知目标稿次 {target}')
    result = dict(ok=True, project=project, to=str(pack) if pack else target, notes=[])
    if feedback is None:
        return result
    check(feedback.stat().st_size <= 8*1024*1024, '反馈文件超过 8 MiB')
    doc = read(feedback)
    check(type(doc['format']) is int and doc['format'] == 1, '不支持的反馈格式')
    check(doc['project'] == project, 'project 与当前项目不符')
    check(doc['stage'] in stages, '导出时所在的稿次不存在')
    check(isinstance(doc['notes'], list) and len(doc['notes']) <= 1000, 'notes 需要至多 1000 条的数组')
    if not doc['notes']:
        return result

    cache = {}
    def snapshot(stage):
        check(stage in stages, f'未知来源稿次 {stage}')
        if stage not in cache:
            cache[stage] = Snapshot(within(story_path.parent, stages[stage]))
        return cache[stage]

    candidate = Snapshot(pack) if pack else snapshot(target)
    for i, note in enumerate(doc['notes']):
        item = {'index': i}
        result['notes'].append(item)
        try:
            check(isinstance(note, dict), '每条反馈需要一个对象')
            item.update({k: note[k] for k in ('stage', 'id', 'zone', 'intent')
                         if isinstance(note.get(k), str)})
            source = snapshot(note['stage'])
            validate(note, source)
            item.update(point=note['point'], text=note['text'])
            diff = changes(source, candidate, note['id'])
            if diff:
                item['changes'] = diff
            if note['intent'] != 'keep':
                item['status'] = 'hint'
            elif diff:
                result['ok'] = False
                item['status'] = 'blocked'
            else:
                item['status'] = 'kept'
        except INPUT_ERRORS as exc:
            result['ok'] = False
            item.update(status='invalid', error=str(exc))
    return result


INPUT_ERRORS = (OSError, ValueError, TypeError, KeyError, AttributeError, OverflowError, RecursionError)

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('story', type=Path)
    parser.add_argument('feedback', nargs='?', type=Path)
    target = parser.add_mutually_exclusive_group()
    target.add_argument('--to', help='目标稿次 ID，默认末稿')
    target.add_argument('--pack', type=Path, help='另选待采用的本地 pack.json')
    args = parser.parse_args()
    try:
        report = review(args.story, args.feedback, args.to, args.pack)
    except INPUT_ERRORS as error:
        report = dict(ok=False, error=str(error))
    print(json.dumps(report, ensure_ascii=False, allow_nan=False, separators=(',', ':')))
    sys.exit(0 if report['ok'] else 1)
