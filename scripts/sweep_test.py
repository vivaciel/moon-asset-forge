"""Sweep a versioned section on different guides. Read OBJ and pack without the SDK."""
from collections import Counter
from copy import deepcopy
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory

from focus import read, rows, run, save

PROFILE = [[-.1,-.05],[.1,-.05],[.1,.065],[.075,.065],
           [.075,.035],[-.075,.035],[-.075,.065],[-.1,.065]]
BANDS = ["body","rim","rim","rim","face","rim","rim","rim"]


def triangles(doc, folder, name):
    source = read(folder / doc['meshes'][rows(doc)[name]['mesh']])
    pos, indices = source['positions'], source['indices']
    assert all(c == 1 for c in source['colors'])
    for i in range(0, len(indices), 3):
        yield tuple(tuple(pos[3*j:3*j+3]) for j in indices[i:i+3])


def volume(faces):
    edges = Counter()
    result = 0
    for a,b,c in faces:
        x,y,z = a
        p,q,r = b
        u,v,w = c
        result += x*(q*w-r*v) + y*(r*u-p*w) + z*(p*v-q*u)
        for edge in ((a,b),(b,c),(c,a)):
            edges[edge] += 1
    # Opposite edge pairs exactly once, even where a material seam crosses a cap.
    assert all(a != b and n == edges[b,a] == 1 for (a,b),n in edges.items())
    assert result > 0
    return result / 6


def verify(d):
    def call(*args):
        return json.loads(run(*args, cwd=d))

    for name in ('截面','扫掠','放样'):
        assert call('search', name)['hits'][0]['id'] == 'forge/sweep@1'
    sample = call('show', 'forge/sweep@1', '--example')
    save(d/'minimal.json', sample)
    assert call('check','minimal.json')['triangles'] == 68

    (d/'project').mkdir()
    second = [[u*.75,v*1.5] for u,v in PROFILE]
    levels = [dict(at=0,profile='lip'),dict(at=1,profile='lip')]
    base = dict(profiles=dict(lip=PROFILE,tall=second),stations=levels,
                bands=BANDS,steps=4,path=[[0,0,0],[0,0,2]])
    save(d/'project/trim.json', dict(assets=[dict(id='mould',source='forge/sweep@1',params=base)]))
    cubic = dict(bezier=True,steps=16,path=[[0,0,0],[0,0,1],[.4,.15,1],[.4,.15,2]],
                 stations=[levels[0],dict(at=.37,profile='tall',scale=1.25),
                           dict(at=1,profile='lip',scale=.63)])
    doc = dict(format=1,seed=11,assets=[dict(id='straight',ref='trim:mould@1'),
                                      dict(id='curved',ref='trim:mould@1',params=cubic)],
               scene=[dict(id='a',asset='straight'),dict(id='b',asset='curved',position=[1,0,0],yaw=45)])
    save(d/'two.json',doc)
    frozen = call('freeze','two.json')
    save(d/'frozen.json', frozen)
    style = dict(slots={'face': dict(material='jade'),'rim': dict(material='metal')},
                 materials={'jade':dict(baseColor=[.4,.9,.7],roughness=.65),
                            'metal':dict(baseColor=[.9,.65,.15],roughness=.2,metallic=1),
                            'paint':dict(baseColor=[.9,.65,.15],roughness=.9,metallic=0)})
    save(d/'base.json',style)
    style['paths'] = {'b/rim':dict(material='paint')}
    save(d/'after.json',style)
    for name in ('base','after'):
        call('pack','two.json',name,name+'.json')
    a,b = [read(d/name/'pack.json') for name in ('base','after')]
    assert a['meshes']==b['meshes'] and len(a['meshes'])==6
    for file in a['meshes'].values():
        assert (d/'base'/file).read_bytes() == (d/'after'/file).read_bytes()
    assert rows(a)['b/face']['material']==rows(b)['b/face']['material']=='jade'
    assert rows(a)['a/rim']['material']==rows(a)['b/rim']['material']=='metal'
    assert rows(b)['b/rim']['material']=='paint'
    expected = deepcopy(a)
    rows(expected)['b/rim']['material']='paint'
    assert expected==b
    assert b['materials']['paint']['roughness']==.9 and b['materials']['metal']['metallic']==1
    print('OK  independent material on b/rim, unchanged b/face, 7 untouched rows and 6 identical meshes')
    total = 0
    for part, samples in (('a',4),('b',17)):
        faces = [triangle for name in ('body','rim','face')
                 for triangle in triangles(a,d/'base',part+'/'+name)]
        assert len(faces) == samples*16+12
        total += len(faces)
        vol = volume(faces)
        if part=='a':
            assert abs(vol - (.2*.115-.15*.03)*2)<1e-12
        print('OK ',part,len(faces),'triangles, closed, volume',vol)
    # Only the named surface edit should switch its prototype.
    tinted = dict(doc, edits=[dict(id='b/rim',asset='forge/sweep-band@1',params=dict(color=[0,55,88]))])
    save(d/'tint.json',tinted)
    call('pack','tint.json','tint','base.json')
    other = rows(read(d/'tint/pack.json'))
    assert [key for key,item in rows(a).items() if item != other[key]] == ['b/rim']
    tinted['edits'][0]['params'] = dict(steps=8)
    save(d/'seam.json',tinted)
    run('check','seam.json',cwd=d,error='keep seams closed')
    assert read(d/'two.json') == doc
    (d/'project/trim.json').unlink()
    call('pack','frozen.json','copy','base.json')
    assert read(d/'copy/pack.json')==a
    call('build','frozen.json','obj')
    assert sum(line.startswith('f ') for line in (d/'obj/scene.obj').read_text().splitlines())==total
    print('OK  local tint, prevented split seam, OBJ and frozen replay')

    cases = [
        (dict(path=[[0,0,0],[0,0,0]]),'segment'),
        (dict(path=[[0,0,0],[0,0,1],[0,0,.3]]),'reversal'),
        (dict(path=[[0,0,0],[0,0,.01],[.01,0,.01]]),'folds'),
        (dict(path=[[0,0,0],[0,0,1],[0,0,0]]),'open path'),
        (dict(up=[0,0,1]),'parallel'),
        (dict(profiles=dict(main=[[0,0],[1,1],[1,0],[0,1]])),'self-intersecting'),
        (dict(profiles=dict(main=list(reversed(PROFILE)))),'counterclockwise'),
        (dict(profiles=dict(main=[[1,1],[1,1],[2,2]])),'duplicate'),
        (dict(bezier=True),'control points'),
        (dict(stations=levels),'missing profile'),
        (dict(stations=[dict(at=.1,profile='main'),dict(at=1,profile='main')]),'increase'),
        (dict(profiles=dict(lip=PROFILE,tall=[[0,0],[1,0],[0,1]]),stations=cubic['stations']),'matching'),
        (dict(bands=['face']),'one name'),
        (dict(bands=['r/m']*4),'slash'),
        (dict(path=[[0,0,i] for i in range(10)],steps=256),'budget'),
        (dict(profiles=dict(a=[[0,0],[1,0],[1,1],[0,1]],b=[[1,1],[0,1],[0,0],[1,0]]),
              stations=[dict(at=0,profile='a'),dict(at=1,profile='b')],steps=1),'loft'),
    ]
    for params, reason in cases:
        sample['assets'][0]['params'] = params
        save(d/'bad.json', sample)
        run('layout','bad.json','invalid',cwd=d,error=reason)
        assert not (d/'invalid').exists()
    print('OK ',len(cases),'layout rejections before drawing')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--keep',type=Path)
    dest = parser.parse_args().keep
    if dest:
        dest.mkdir()
        verify(dest.resolve())
    else:
        with TemporaryDirectory() as tmp:
            verify(Path(tmp))
