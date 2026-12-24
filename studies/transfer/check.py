"""Check independent reuse, a single edit, and optional provenance against the town."""

import argparse
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'out/transfer'
FORGE = ROOT / '_build/native/debug/build/cmd/forge/forge.exe'


def forge(*args):
    return subprocess.check_output([FORGE, *args], cwd=ROOT)


def audit(*paths):
    return json.loads(
        subprocess.check_output([sys.executable, ROOT / 'scripts/reuse.py', *paths], cwd=ROOT)
    )


def station(temp):
    source = OUT / 'recipe.json'
    snapshot = temp / 'standalone.json'
    snapshot.write_bytes(forge('freeze', source))
    subprocess.run([FORGE, 'build', snapshot, 'rebuilt'], cwd=temp, check=True)
    for file in ['scene.obj', 'layout.json']:
        assert (OUT / file).read_bytes() == (temp / 'rebuilt' / file).read_bytes()

    doc = json.loads(source.read_bytes())
    hit = json.loads(forge('find', source, '--id', 'wind/tip1'))
    edit = hit['edit']
    color = [35, 150, 137]
    assert hit['params']['color'] != color
    edit['params']['color'] = color
    doc.setdefault('edits', []).append(edit)
    copy = temp / 'teal.json'
    copy.write_text(json.dumps(doc))
    forge('build', copy, temp / 'changed')
    before = json.loads((OUT / 'layout.json').read_bytes())['instances']
    after = json.loads((temp / 'changed/layout.json').read_bytes())['instances']
    next(row for row in before if row['id'] == hit['id'])['params']['color'] = color
    assert before == after
    assert (OUT / 'scene.obj').read_bytes() != (temp / 'changed/scene.obj').read_bytes()
    directory = temp / 'layers'
    data = audit(source, '--layers', OUT / 'story.json', directory)
    assert data['refDrawables'] == sum(x['drawable'] for x in data['refs'].values()) == 366
    assert data['refs']['tide:wheel@1']['drawable'] == 34
    assert data['refs']['tide:bridgeDeck@1']['drawable'] == 26
    assert data['refs']['atlas:plate@1'] == dict(roots=3, drawable=300)
    assert data['instances'] == 670 and data['drawable'] == 652
    assert (directory / 'pack.json').read_bytes() == (OUT / 'pack.json').read_bytes()
    local = json.loads((directory / 'local.json').read_bytes())['instances']
    kept = {row['id'] for row in local}
    assert all(row['parent'] in kept or row['parent'] is None for row in local)
    assert not {'wind', 'crossing', 'wind/tip1'} & kept
    assert 'observatory' in kept and sum(bool(row.get('mesh')) for row in local) == 652 - 366
    # A frozen recipe retains geometry but no longer records its original reference aliases.
    bad = subprocess.run(
        [sys.executable, ROOT / 'scripts/reuse.py', snapshot, '--layers', OUT / 'story.json', temp / 'bad'],
        cwd=ROOT, capture_output=True,
    )
    assert bad.returncode and b'comparison needs both' in bad.stderr and not (temp / 'bad').exists()
    print('OK  standalone replay, one rotor tip changed, references counted once')


def compare_catalog():
    town = ROOT / 'out/tide/s4'
    source = town / 'recipe.json'
    data = audit(source, town / 'style.json')
    assert (data['refKinds'], data['refRoots'], data['refDrawables']) == (14, 32, 1274)
    assert (data['drawable'], data['uniqueMeshes']) == (3325, 342)
    assert not data['declaredUnused']
    # Use a fresh namespace to exercise duplicate protection without removing the real library.
    extract = json.loads(
        forge('collect', source, 'tideCheck', 'wheel', 'bridgeDeck', 'windmill', 'beaconTower', 'coffee')
    )
    assert extract['namespace'] == 'tideCheck'
    extract['namespace'] = 'tide'
    assert extract == json.loads((ROOT / 'project/tide.json').read_bytes())
    print('OK  registered library matches the selected groups and their dependencies')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--with-town', action='store_true')
    args = parser.parse_args()
    with TemporaryDirectory() as tmp:
        station(Path(tmp))
    if args.with_town:
        compare_catalog()
