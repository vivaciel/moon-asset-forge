"""Stress the published recipe, independently of the MoonBit implementation."""
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from time import perf_counter

ROOT = Path(__file__).resolve().parents[2]
CLI = ROOT / '_build/native/debug/build/cmd/forge/forge.exe'
EXAMPLE = ROOT / 'worlds/harbor'

def run(*args):
    result = subprocess.run([CLI, *args], cwd=ROOT, capture_output=True, text=True, timeout=90)
    assert result.returncode == 0, (args, result.stdout[:400], result.stderr[:400])
    return json.loads(result.stdout)

def read(path):
    return json.loads(path.read_bytes())

def write(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False), encoding='utf-8')

def digest(path):
    return sha256(path.read_bytes()).digest()

def table(path):
    return {i['id']: i for i in read(path)['instances']}

def verify(tmp):
    src = tmp/'shore.json'
    src.write_bytes((EXAMPLE/'shore.json').read_bytes())
    target = tmp/'world.json'
    world = read(EXAMPLE/'world.json')
    east, west = world['zones'][:2]
    # Match the six original placement layers plus the road markings on both banks.
    world['zones'] = [
        dict(zone, id=bank+str(i), position=[(i+flip)*16,0,flip*32], edits=[])
        for i in range(64)
        for bank,zone,flip in [('east',east,0),('west',west,1)]
    ]
    write(target,world)
    out = tmp/'all'
    start=perf_counter()
    report=run('world',target,out)
    elapsed=perf_counter()-start
    assert report['zones']==128 and report['instances']>20000
    print('all', report['zones'], report['instances'], 'seconds', round(elapsed,3),
          'bytes',sum(f.stat().st_size for f in out.rglob('*.json')))
    signatures, streets, mix = {}, [[],[]], Counter()
    for zone in read(out/'index.json')['zones']:
        key=zone['id']
        path=out/zone['layout']
        assert not zone['warnings'], zone
        signatures[key]=digest(path)
        flipped=key.startswith('west')
        local=table(path)
        assert len(local)==zone['instances']
        for k,row in local.items():
            if row['parent'] is not None:
                continue
            if k.startswith(('shops/','streetTrees/')):
                mix[row['asset']]+=1
            if row['asset']=='dash':
                x,_,z=row['position']
                world_z=zone['position'][2]+(-z if flipped else z)
                assert abs(world_z-(24.1 if flipped else 7.9))<1e-7
                streets[flipped].append(zone['position'][0]+(-x if flipped else x))
    for positions in streets:
        assert len(positions)==640
        assert all(abs(x-0.8-i*1.6)<1e-7 for i,x in enumerate(sorted(positions)))
    assert len(mix)==6,mix
    print('mix',dict(mix))
    start=perf_counter()
    run('world',target,tmp/'one','west0')
    print('single seconds', round(perf_counter()-start,3))
    assert digest(tmp/'one/west0/layout.json')==signatures['west0']
    hit=run('world-find',target,'west0','lights/mark2/light/r0c0/shaft')['instance']
    patch=hit['edit']
    patch['params']={'height':2.31}
    world['zones'][1]['edits']=[patch]
    world['zones'].reverse()
    write(target,world)
    revised=tmp/'revised'
    run('world',target,revised)
    assert [k for k,v in signatures.items() if digest(revised/k/'layout.json')!=v]==['west0']
    before,after=(table(folder/'west0/layout.json') for folder in [out,revised])
    assert before.keys()==after.keys()
    delta=[k for k in before if before[k]!=after[k]]
    assert patch['id'] in delta and all(k.startswith('lights/mark2/') for k in delta),delta
    print('unchanged zones',len(signatures)-1,'changed nodes',delta)
    world['zones'][0]['recipe']='absent.json'
    write(target,world)
    run('world',target,tmp/'one','west0')
    assert digest(tmp/'one/west0/layout.json')==digest(revised/'west0/layout.json')
    # A shared finish change updates the family, but does not reset a local lamp color.
    style=EXAMPLE/'style.json'
    packs=tmp/'test'
    source=EXAMPLE/'world.json'
    for key in ['east0','west0']:
        run('world-pack',source,packs,key,style)
    def meshes(key):
        return set(read(packs/f'pack-{key}.json')['meshes'])
    shared=meshes('east0') & meshes('west0')
    assert shared
    old=table(packs/'pack-east0.json')
    doc=read(src)
    next(a for a in doc['assets'] if a['id']=='paver')['params']['bevel']=0.022
    write(src,doc)
    write(target,read(source))
    run('world-pack',target,packs,'east0',style)
    new=table(packs/'pack-east0.json')
    changed={k for k in old if old[k].get('mesh')!=new[k].get('mesh')}
    assert len(changed)==480 and all(k.startswith('promenade/') for k in changed)
    lamp='lights/mark1/light/r0c0/glass'
    assert new[lamp]==old[lamp] and new[lamp]['params']['color']==[226,85,48]
    print('shared prototypes',len(shared),'new pavers',len(changed),'red lamp preserved')

if __name__=='__main__':
    with TemporaryDirectory() as name:
        verify(Path(name))
