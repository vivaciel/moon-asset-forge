"""Interleave two native CLIs against identical recipes, compare all emitted files."""
import argparse
import json
from pathlib import Path
import shutil
from statistics import median
import subprocess
from tempfile import TemporaryDirectory
from time import perf_counter_ns

from scale import FORGE, ROOT, forge, metrics, plan


def execute(binary, args):
    start = perf_counter_ns()
    run = subprocess.run([binary, *args], cwd=ROOT, capture_output=True)
    ms = (perf_counter_ns() - start) / 1e6
    if run.returncode:
        raise RuntimeError((run.stdout + run.stderr).decode())
    return json.loads(run.stdout), round(ms, 3)


def identical(left, right):
    def files(path):
        return {f.relative_to(path) for f in path.rglob('*') if f.is_file()}
    names = files(left)
    if names != files(right):
        raise ValueError(f'file set differs in {right}')
    for name in names:
        if (left/name).read_bytes() != (right/name).read_bytes():
            raise ValueError(f'content differs in {right/name}')


def compare(root, name, job, baseline, runs, work):
    # A fresh process and independent directory for every measurement.
    # For a warm run, prefill only the reusable files, outside the timer.
    case = root / name
    case.mkdir()
    preview = job[0] == 'focus-preview'

    def run(binary, path, warm=False):
        output = path / 'preview' if preview else path
        if preview:
            path.mkdir()
            for f in ('context.json', 'edit.json'):
                shutil.copyfile(work/f, path/f)
        if warm:
            shutil.copytree(reference / 'meshes', output / 'meshes')
        args = [path if arg is None else arg for arg in job]
        info, ms = execute(binary, args)
        if not preview:
            assert info['created'] == (0 if warm else info['prototypes'])
        return output, info, ms

    # Prime both executables and keep one baseline for byte comparisons.
    reference, _, _ = run(baseline, case / 'reference')
    check, info, _ = run(FORGE, case / 'check')
    identical(reference, check)
    _, stats = metrics(reference)
    assert info['encoded'] + info['reused'] == stats['drawable']
    result = dict(**stats, encoded=info['encoded'], reused=info['reused'])
    for mode in ('fresh', 'warm'):
        samples = [[], []]
        for i in range(runs):
            for j in (i % 2, 1 - i % 2):
                with TemporaryDirectory(dir=case) as folder:
                    path, report, ms = run((baseline, FORGE)[j], Path(folder)/'run', mode == 'warm')
                    identical(reference, path)
                    if j:
                        assert report['encoded'] == info['encoded'] and report['reused'] == info['reused']
                    samples[j].append(ms)
        result[mode] = dict(before=samples[0], after=samples[1],
                            medianMs=[round(median(t), 2) for t in samples])
    return result


def check_edit(directory, work, baseline):
    # Outside the timer, adopt just the seat, then replay without a project index.
    copy = forge('focus-apply', work)['copy']
    original = directory / 'four/check'
    adopted = directory / 'adopted'
    forge('pack', copy, adopted)
    a, b = [json.loads((p/'pack.json').read_bytes()) for p in (original, adopted)]
    assert a.keys() == b.keys()
    assert all(a[k] == b[k] for k in a if k not in ('instances', 'meshes'))
    assert len(a['instances']) == len(b['instances'])
    changes = [(x, y) for x, y in zip(a['instances'], b['instances']) if x != y]
    [(before, after)] = changes
    assert before['id'] == 'district/r3c3/seaTable/left/seat'
    assert before['mesh'] != after['mesh']
    assert dict(before, params=dict(before['params'], color=[91,162,188]), mesh=after['mesh']) == after
    assert len(b['meshes']) == len(a['meshes']) + 1
    for key, filename in a['meshes'].items():
        assert filename == b['meshes'][key]
        assert (original/filename).read_bytes() == (adopted/filename).read_bytes()
    frozen = directory / 'frozen.json'
    frozen.write_bytes(subprocess.check_output([FORGE, 'freeze', copy], cwd=ROOT))
    for binary, name in [(baseline, 'before'), (FORGE, 'after')]:
        subprocess.run([binary, 'pack', frozen.name, name], cwd=directory,
                       check=True, stdout=subprocess.DEVNULL)
        identical(adopted, directory/name)
    print('Frozen packs identical, unchanged nodes:', len(a['instances']) - 1)


def bench(args, directory):
    doc, _, near, _, _ = plan()
    area = directory / 'area.json'
    area.write_text(json.dumps(dict(doc, refine=near)))
    assert forge('overview', area)['refined'] == 4
    work = directory / 'work'
    forge('focus', area, 'district/r3c3', work)
    (work/'edit.json').write_text('{"seaTable/left/seat":{"color":[91,162,188]}}')
    jobs = {
        'four': ['pack', area, None],
        'seat': ['focus-preview', None, 'seaTable/left/seat'],
        'street': ['world-pack', 'worlds/avenue.json', None, 'b00', 'worlds/style.json'],
        'luggage': ['pack', 'examples/luggage.json', None, 'worlds/lacquer.json'],
        'yard': ['pack', 'examples/courtyard.json', None],
        'vegetation': ['pack', 'examples/vegetation.json', None],
    }
    if args.studies:
        town = args.studies.resolve() / 'tide/s4'
        jobs['town'] = ['pack', town/'recipe.json', None, town/'style.json']
        jobs['station'] = ['pack', args.studies.resolve()/'transfer/recipe.json', None]
    results = {}
    for name, job in jobs.items():
        result = compare(directory, name, job, args.baseline.resolve(), args.runs, work)
        results[name] = result
        print(name, result['drawable'], 'drawable,', result['encoded'], 'encoded, fresh/warm ms:',
              result['fresh']['medianMs'], result['warm']['medianMs'], flush=True)
    check_edit(directory, work, args.baseline.resolve())
    (directory/'results.json').write_text(json.dumps(results, indent=2) + '\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('baseline', type=Path)
    parser.add_argument('--studies', type=Path, help='directory containing tide/s4 and transfer recipes')
    parser.add_argument('--runs', type=int, default=6, help='even number of samples per mode and binary')
    parser.add_argument('--keep', type=Path, help='new directory for one pair per case and results.json')
    options = parser.parse_args()
    if options.runs < 2 or options.runs % 2:
        parser.error('--runs should be positive and even')
    if options.keep:
        options.keep.mkdir()
        bench(options, options.keep.resolve())
    else:
        with TemporaryDirectory() as temp:
            bench(options, Path(temp))
