"""Register an unfamiliar component and rule in a disposable copy only."""
from pathlib import Path
import json
import shutil
import subprocess
from tempfile import TemporaryDirectory

ROOT=Path(__file__).resolve().parents[2]
FIX=Path(__file__).resolve().parent/'fixture'

def exercise(tmp):
    for pattern in ['*.mbt','moon.*']:
        for path in ROOT.glob(pattern):
            shutil.copy2(path,tmp)
    for folder in ['library','recipe','project','cmd','courtyard','examples','.mooncakes']:
        if (ROOT/folder).is_dir():
            shutil.copytree(ROOT/folder,tmp/folder)
    def run(*args,cwd=tmp):
        return subprocess.check_output(args,cwd=cwd,text=True,timeout=90)
    project=tmp/'project'
    shutil.copyfile(FIX/'caps.mbt.in',project/'caps.mbt')
    shutil.copyfile(FIX/'lab.json',project/'lab.json')
    entry=project/'catalog.mbt'
    original=entry.read_text()
    assert original.count('  book\n')==1
    entry.write_text(original.replace('  book\n','  register_caps(book)\n  book\n'))
    run('moon','build','--target','native','--debug')
    exe=tmp/'_build/native/debug/build/cmd/forge/forge.exe'
    hits={json.loads(line)['id'] for line in run(exe,'list','试装').splitlines()}
    assert {'field/cap@1','field/stagger@1','lab:pair@1'}<=hits
    minimal=tmp/'test.json'
    minimal.write_text(json.dumps(json.loads(run(exe,'show','field/stagger@1'))['example']))
    run(exe,'check',minimal)
    dest=ROOT/'out/review'
    dest.mkdir(parents=True,exist_ok=True)
    for key in ['buttons','caps']:
        src=FIX/(key+'.json')
        run(exe,'build',src,tmp/'assembled')
        minimal.write_text(run(exe,'freeze',src))
        run(exe,'build',minimal,tmp/'offline',cwd=dest)
        for name in ['layout.json','scene.obj']:
            assert (tmp/'assembled'/name).read_bytes()==(tmp/'offline'/name).read_bytes()
        shutil.copyfile(tmp/'assembled/scene.obj',dest/(key+'.obj'))
    edit=json.loads(run(exe,'find',src,'rack/pad1/post'))['edit']
    edit['params']={'height':0.233}
    data=json.loads(src.read_text())
    data['edits'].append(edit)
    minimal.write_text(json.dumps(data))
    run(exe,'build',minimal,tmp/'revised')
    def rows(folder):
        return {i['id']:i for i in json.loads((tmp/folder/'layout.json').read_text())['instances']}
    a,b=rows('assembled'),rows('revised')
    assert a.keys()==b.keys()
    assert {k for k in b if b[k]!=a[k]}=={'rack/pad1','rack/pad1/head','rack/pad1/post'}
    assert abs(b['rack/pad1']['sockets']['tip']['position'][1]-.713)<1e-8
    assert abs(b['rack/pad1/head']['position'][1]-.233)<1e-8
    print('OK component + rule, freeze, 17 unaffected nodes, exported',dest)

if __name__=='__main__':
    with TemporaryDirectory() as d:
        exercise(Path(d))
