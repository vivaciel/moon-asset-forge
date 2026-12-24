"""Bundle forge pack files into an offline inspection page. No scene-specific assets."""
import argparse
import hashlib
import json
from pathlib import Path
import tarfile

HERE = Path(__file__).resolve().parent
THREE_HASH = 'd8fb8a21fbad612ef248dae2c87d817d468fd57f062e5cf9f90570ae7a5778a6'

def read(path):
    return json.loads(path.read_text(encoding='utf-8'))

def program(path):
    if hashlib.sha256(path.read_bytes()).hexdigest() != THREE_HASH:
        raise ValueError("expected the npm archive for three@0.174.0")
    with tarfile.open(path, 'r:gz') as tf:
        return [tf.extractfile('package/' + name).read().decode() for name in (
            'build/three.core.min.js', 'build/three.module.min.js',
            'examples/jsm/controls/OrbitControls.js', 'LICENSE')]

def bundle(inputs, options, engine):
    meshes, packs, ids = {}, [], set()
    for file in inputs:
        data = read(file)
        if data.get('packVersion') != 1 or data['rotation'] != 'XYZW' or data['unit'] != 'm':
            raise ValueError(f'{file}: unsupported pack')
        zone = (data.get('zone') or {}).get('id', '')
        if zone in ids:
            raise ValueError(f'duplicate zone {zone}')
        ids.add(zone)
        for key, name in data['meshes'].items():
            src = (file.parent/name).resolve()
            if file.parent.resolve() not in src.parents or src.suffix != '.json':
                raise ValueError(f'{file}: unexpected prototype path')
            geometry = read(src)
            if key in meshes and meshes[key] != geometry:
                raise ValueError(f'{file}: conflicting mesh {key}')
            meshes[key] = geometry
        for row in data['instances']:
            if row.get('mesh') and row['mesh'] not in data['meshes']:
                raise ValueError(f"{row['id']}: missing mesh")
        packs.append(dict(zone=data.get('zone'), nodes=data['instances'], materials=data['materials']))
    page = (HERE/'inspect.html').read_text()
    js = (HERE/'inspect.mjs').read_text()
    payload = json.dumps([packs, meshes, options, engine], ensure_ascii=False, separators=(',',':'))
    return page.replace('/* INSPECT */', js).replace('/* PAYLOAD */', payload.replace('<',r'\u003c'))

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('packs',nargs='+',type=Path)
    p.add_argument('--three',required=True,type=Path,help='three-0.174.0.tgz')
    cameras = p.add_mutually_exclusive_group()
    cameras.add_argument('--views',type=Path,help='optional camera and surface settings')
    cameras.add_argument('--model',action='store_true',help='frame one isolated pack from four angles without fog')
    p.add_argument('-o','--output',type=Path,required=True)
    a = p.parse_args()
    if a.output.suffix != '.html':
        p.error('output must be .html')
    if a.model and len(a.packs)!=1:
        p.error('--model requires a single pack')
    options=read(a.views) if a.views else {}
    if a.model:
        options={'model':True,'fog':False}
    page=bundle(a.packs,options,program(a.three))
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(page, encoding='utf-8')
    print(a.output,len(page.encode('utf-8')),'bytes')

if __name__=='__main__':
    main()
