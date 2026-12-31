"""Exercise the extracted Node file. No third-party modules or live GitHub needed."""
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
import zipfile
import zlib

from build import build, ROOT, REVISION


def png(path, size):
    raw = path.read_bytes()
    assert raw.startswith(b'\x89PNG\r\n\x1a\n')
    offset = 8
    while offset < len(raw):
        length, tag = struct.unpack_from(">I4s", raw, offset)
        payload = raw[offset+8:offset+8+length]
        assert zlib.crc32(tag+payload) == struct.unpack_from(">I", raw, offset+8+length)[0]
        if tag == b'IHDR':
            assert struct.unpack_from(">II", payload) == size
        if tag == b'IDAT':
            pixels = zlib.decompress(payload)
            assert len(pixels) == (3*size[0]+1)*size[1]
            assert len(set(pixels)) > 8
        offset += length+12
    assert tag == b'IEND'
    return pixels


def exercise(tmp):
    build(tmp)
    work = tmp / '空 目录'
    work.mkdir()
    with zipfile.ZipFile(tmp / 'MoonAssetForge-portable.zip') as package:
        package.extract('forge.mjs', work)
        package.extract('examples/read_pack.py', tmp)
    node = shutil.which('node')
    assert node
    # Use a local transport fixture and record every attempted request.
    fake = tmp / 'offline.mjs'
    fake.write_text("""
import fs from 'node:fs';
globalThis.fetch = async (url, options) => {
  const base = 'https://raw.githubusercontent.com/vivaciel/moon-asset-forge/' + process.env.PIN + '/';
  if (!url.startsWith(base) || options.redirect !== 'error') throw Error('untrusted URL');
  const path = url.slice(base.length);
  fs.appendFileSync(process.env.LOG, path+'\\n');
  if (process.env.FAIL === 'network') throw Error('unavailable');
  const data = fs.readFileSync(process.env.ROOT + '/' + path);
  if (process.env.FAIL === 'bad') data[0] ^= 1;
  return new Response(data);
};
""")
    log = tmp / 'requests'
    log.touch()

    def run(*args, cwd=work, offline=False, error=None, fail=''):
        env = dict(PATH=str(tmp/'empty'), HOME=str(tmp), ROOT=str(ROOT), LOG=str(log), PIN=REVISION,
                   LANG='en_US.UTF-8', FORGE_OFFLINE=str(int(offline)), FAIL=fail)
        p = subprocess.run([node, '--import', fake.as_uri(), work/'forge.mjs', *args],
                           cwd=cwd, env=env, capture_output=True, text=True, timeout=45)
        if error:
            assert p.returncode and error in p.stdout+p.stderr, (args, p)
            return
        assert p.returncode == 0, (args, p)
        return json.loads(p.stdout)

    def requests(*expected):
        assert log.read_text().splitlines() == list(expected), log.read_text()
        log.write_text('')

    def read(path):
        return json.loads((work / path).read_bytes())

    index = run('search')
    looks = run('search', '画风', offline=True)
    assert looks['gallery'].endswith('/docs/looks/README.md')
    assert 'gallery' not in run('search','画风','古风',offline=True)
    assert len(looks['hits']) == 3 and looks['otherLooks']['pixel@1'] == '像素绘本'
    assert '分层剪影' in index['画风']
    assert '自然写实' in index['画风'] and run('search','写实',offline=True)['hits'][0]['id']=='real@1'
    assert {h['id'] for h in run('search','画风','古风',offline=True)['hits']} == {'wash@1','mineral@1'}
    assert run('search','提高完成度',offline=True)['hits'][0]['next'] == ['search','--in','画风']
    requests()
    assert '随便看看' in run()['library'] and index['next'] == ['search','随便看看']
    assert len(index['工具']) == len(index['资产']) == 4
    assert index['工具']['从零起形'] == ['自由起形', '剪影', '弯线']
    assert index['资产']['自然植被'] == ['树', '草地', '岩石']
    assert run('search','自然植被')['more'] == ['松树', '行道树', '松树 换色']
    assert {h['section'] for h in run(*index['next'])['hits']} in (
        {'工具','资产','画风'}, {'工具','资产','渲染'})
    scoped = run('search','资产','随便看看')['hits']
    assert len({h['id'] for h in scoped if h['section'] == '资产'}) == 3
    run('search','随便看看','--out','bad.json',error='只浏览')
    assert list(work.iterdir()) == [work/'forge.mjs']
    scene = run('search','白墙黛瓦之间挂着布匹，路旁有松树，三渲二',offline=True)
    assert set(scene['suggestions']) == {'资产','工具','渲染'}
    assert any(t['id']=='挂布' for t in scene['suggestions']['工具'])
    run('search','百叶窗','--out','窗.json','--render','ink@1',offline=True)
    run('locate','窗.json','--id','窗/右','--params','{"yaw":35}','--out','新窗.json',offline=True)
    run('pack','新窗.json','窗包',offline=True)
    run('build','新窗.json','写实底色','--art','real@1',offline=True)
    assert read('写实底色/preview.json')['art']['id']=='real@1'
    decoded = subprocess.check_output([sys.executable, tmp/'examples/read_pack.py', '窗包/pack.json','84'],cwd=work)
    assert json.loads(decoded)['id']=='窗/右/上'
    run('build','窗','远近','--compare','窗','--mist','0.75','--keep','窗/右',offline=True)
    assert read('远近/preview.json')['comparison']=='looks'
    run('build','窗','重看','--like','远近',offline=True)
    assert read('重看/preview.json')['keep']==['窗/右']
    assert png(work/'窗/preview.png',(1200,900)) != png(work/'重看/preview.png',(1200,900))
    run('build','窗','失效','--like','窗','--keep','窗/右边','--mist','0.5',error='找不到')
    run('build','窗','越界','--mist','-1',error='--mist')
    with (work/'窗/scene.obj').open('a') as f:
        f.write('# changed\n')
    run('build','窗','旧归属','--like','远近',error='--keep')
    requests()
    requests()

    gallery = tmp/'gallery'
    gallery.mkdir()
    def sheet(topic, count, **options):
        page = run('search',topic,'--preview',cwd=gallery,**options)
        assert page['leftToRight'] == [h['id'] for h in page['hits'] if 'skipped' not in h]
        png(gallery/page['preview'], (404*count-4,300))
        return page
    plants = sheet('自然植被',3,offline=True)
    assert plants['leftToRight'] == ['forge/tree@1.5.0','forge/grass@1.1.0','forge/rock@1']
    assert sheet('铺满草地',1,offline=True)['leftToRight'] == ['land.grass']
    run('search','铺草','--out','草坪.json','--preview',offline=True)
    assert read('草坪.json')['land']['grass'] is True
    png(work/'草坪/preview.png',(1200,900))
    run('search','沿路种树','--out','路树.json',offline=True)
    assert run('check','路树.json',offline=True)['instances'] >= 2
    partial = sheet('机械装饰',1,offline=True)
    assert '离线缺少' in partial['hits'][0]['skipped']
    assert run('search','画风','--preview',cwd=gallery,offline=True)['preview'] is None
    requests()
    assert sheet('自然植被',3) == plants
    requests()
    sheet('画风',3)
    requests('art/cel@1.json','art/dusk@1.json','art/mini@1.json')
    sheet('从零起形',3)
    assert list(gallery.iterdir()) == [gallery/'.forge-cache']
    # A project's render script can coexist with the embedded cards.
    (gallery/'render').write_text('#!/bin/sh\n')
    sheet('渲染',3,offline=True)
    assert run('guide','--short','render/ink@1.json',cwd=gallery)['effect']
    run('search','从零起形','--out','起形.json','--preview','--render','ink@1',cwd=gallery)
    assert json.loads((gallery/'起形.json').read_bytes()) == run('search','自由起形')['example']
    png(gallery/'起形/preview.png', (1200,900))
    (gallery/'render').unlink()
    (gallery/'render').mkdir()
    assert not run('search','--in','渲染',cwd=gallery)['hits']
    run('build','起形.json','blocked','--render','ink@1',cwd=gallery,error='missing profile')
    requests()

    for query in [('双砖','铺满'), ('餐椅','环排'), ('路灯','沿路'), ('松树','砌墙'),
                  ('松树','林地'), ('树','林地'), ('双砖',), ('咖啡馆',), ('给树林换个颜色',),
                  ('海蓝坐垫',), ('--in','画风'), ('--in','渲染'), ('--full','双砖')]:
        assert run('search', *query) == run('search', *query, cwd=ROOT), query
    run('search','不存在的画面','--out','bad.json','--art','dusk@1',error='没有命中')
    run('search','提高完成度','--out','bad.json',error='首项')
    assert not (work/'bad.json').exists()
    run('search','贴合','--out','板.json')
    run('search','叠放','--out','帽.json')
    joined = run('show','@帽.json','--into','板.json','--at','底板.top')
    assert len(joined['scene']) == 3 and joined['scene'][-1]['at'] == '底板.top'
    assert joined['assets'][-1]['children'][1]['at'] == '底座.top'
    run('show','@帽.json','--into','板.json','--at','缺件.top',error='未找到目标单件')
    run('search','摆一圈','--with','@帽.json','--out','环.json')
    run('search','一圈螺丝','--out','螺丝.json')
    ring, sample = read('环.json'), read('螺丝.json')
    assert ring['parts'] == read('帽.json')['parts'] == sample['parts']
    assert ring['repeat']['rule'] == sample['repeat']['rule'] == 'forge/ring@1.0.0'
    assert ring['repeat']['params']['count'] == sample['repeat']['params']['count'] == 6
    run('search','包边','--out','带.json')
    update = run('locate','带.json','--id','主线','--params',
                 '{"path":[[-1,0],[0,0.37],[1,0]]}','--out','弯.json')
    assert '亮条' in update['following']
    assert read('弯.json')['parts']['亮条'] == read('带.json')['parts']['亮条']
    run('locate','带.json','--id','亮条','--params','{"range":[0.8,0.2]}',
        '--out','bad.json',error='range')
    # Keep only the rear exceptions, even when the generator moves the front.
    run('search','双面','--out','牌.json')
    plate = read('牌.json')['parts']
    run('locate','牌.json','--id','背字','--params','{"width":0.04}','--out','改牌.json')
    assert read('改牌.json')['parts'] == dict(plate,背字=dict(plate['背字'],width=.04))
    moved = run('locate','牌.json','--id','正字','--params',
                '{"position":[0,0.05,0.12]}','--out','换位.json')
    assert moved['following'] == ['背字']
    run('reapply','改牌.json','换位.json','拼牌.json','--base','牌.json')
    assert read('拼牌.json')['parts']['背字'] == read('改牌.json')['parts']['背字']
    sides = {r['id']:r for r in run('show','@拼牌.json')['scene']}
    assert sides['背条']['at'] == '底牌.back'
    assert sides['背字']['position'] == [0,.05,-.12] and sides['背字']['yaw'] == 180
    repaint = run('locate','牌.json','--id','正字','--params',
                  '{"color":"#FF3300"}','--out','换色.json')
    assert '背字' not in repaint.get('following', [])
    other = dict(plate,新字=plate['正字'],背字=dict(plate['背字'],back='新字'))
    (work/'换字.json').write_text(json.dumps({'parts':other}))
    run('reapply','改牌.json','换字.json','bad.json','--base','牌.json',error='造型来源')
    # Reflect the middle of an extrusion, including a different rear thickness.
    face = dict(outline=[[0,0],[1,0],[0,1]],depth=.2,align='drawing',position=[0,0,.3])
    (work/'片.json').write_text(json.dumps({'parts':{'B':dict(back='A',depth=.1),'A':face}}))
    sides = {r['id']:r for r in run('show','@片.json')['scene']}
    assert abs(sides['B']['position'][2]+.45) < 1e-9
    (work/'断链.json').write_text('{"parts":{"A":{"back":"B"},"B":{"back":"A"}}}')
    run('check','断链.json',error='.back')
    # Keep the retouched lens while the script moves it and adds a part.
    lens = dict(profile='sphere',radius=.214,height=.212,color='#ADFFFF',align='center')
    (work/'原.json').write_text(json.dumps({'parts':{'镜片':lens}}))
    edit = run('locate','原.json','--id','镜片','--params',
               '{"color":"#FF3C67","radius":0.19}','--out','红.json')
    other = {'底座':{'size':[1,.1,1]},'镜片':dict(lens,position=[0,.25,0])}
    (work/'新生成稿.json').write_text(json.dumps({'parts':other}))
    assert run(*edit['reapply'])['reapplied'] == ['镜片']
    assert read('合稿.json')['parts'] == dict(other,镜片=dict(other['镜片'],color='#FF3C67',radius=.19))
    other['镜片']['radius'] = .23
    (work/'冲突.json').write_text(json.dumps({'parts':other}))
    run('reapply','红.json','冲突.json','bad.json','--base','原.json',error='镜片.radius')
    assert not (work/'bad.json').exists()
    run(*run()['next'])
    png(work/'草稿/preview.png', (1200,900))
    assert read('草稿.json') == run('search','自由起形')['example']
    run('search','树','林地','--out','林.json','--preview')
    assert run('check','林.json')['instances'] == 6
    run('search','剪影','--out','林.json','--preview',error='already exists')
    run('show','vegetation:pine@1',offline=True,error='离线缺少')
    assert not (work/'.forge-cache').exists()
    requests()
    run('search','松树','林地','--out','松.json','--art','dusk@1','--render','ink@1')
    requests('art/dusk@1.json','examples/vegetation.json')
    run('build','松.json','重放','--render','ink@1','--art','dusk@1',offline=True)
    run('build',work/'松.json',tmp/'完整','--render','ink@1','--art','dusk@1',cwd=ROOT,offline=True)
    for file in ['scene.obj','layout.json','preview.png']:
        assert (work/'松'/file).read_bytes() == (work/'重放'/file).read_bytes() == (tmp/'完整'/file).read_bytes()
    assert run('guide','--short','art/dusk@1.json',offline=True)['focus']
    assert not run('build','松','光','--compare','松','--render','relief@1')['rebuilt']
    png(work/'光/preview.png', (1800,675))
    assert read('光/preview.json')['comparison'] == 'looks'
    assert read('光/preview.json')['camera'] == read('松/preview.json')['camera']
    assert 'occlusion' not in read('光/preview.json')
    run('build','光','再次试光','--art','none')
    assert read('再次试光/preview.json')['art'] is None
    requests()
    # Change just the look, retaining one OBJ and its saved camera.
    before = (work/'松/scene.obj').read_bytes()
    names = 'cel mineral mini noir pixel silhouette wash'.split()
    images = set()
    for name in names:
        assert not run('build','松',name,'--like','松','--art',name+'@1')['rebuilt']
        item = read(name+'/preview.json')
        assert item['camera'] == read('松/preview.json')['camera']
        assert item['art']['id'] == name+'@1' and item['render'] is None
        images.add((work/name/'preview.png').read_bytes())
    requests(*(f'art/{name}@1.json' for name in names))
    assert len(images) == len(names) and (work/'松/scene.obj').read_bytes()==before
    run('build','松','再看','--like','pixel',offline=True)
    assert (work/'再看/preview.png').read_bytes() == (work/'pixel/preview.png').read_bytes()
    run('build','松','纯色','--like','pixel','--render','none',offline=True)
    assert read('纯色/preview.json')['paletteOnly'] and (work/'纯色/preview.png').read_bytes() not in images
    run('build','松','纯色重放','--like','纯色',offline=True)
    assert (work/'纯色重放/preview.png').read_bytes() == (work/'纯色/preview.png').read_bytes()
    run('build','松','换光','--like','pixel','--render','flat@1',offline=True)
    assert read('换光/preview.json')['render']['id']=='flat@1'
    bad = read('pixel/preview.json')['art']
    bad['print']['pixel'] = 0
    (work/'bad-art.json').write_text(json.dumps(bad))
    run('build','松','无效画风','--art','bad-art.json',error='art.print')
    assert not (work/'无效画风/preview.png').exists()
    requests()
    run('search','咖啡馆','--out','店.json','--preview')
    requests('scenes/cafe@1.json','examples/cafe.json','project/cafe.json')
    run('place','sea-seat@1','-','椅子')
    assert run('style','林.json','autumn@1','换色',offline=True)['changed'] == 6
    requests('shelf/sea-seat@1.json')
    run('show','paths:panel@1','--out','路.json')
    requests('project/paths.json','examples/weave.json')
    assert run('check','路.json',offline=True)['instances'] == 19
    run('guide','--short','art/apricot@1.json',fail='bad',error='校验失败')
    run('guide','--short','art/apricot@1.json',fail='network',error='GitHub 读取失败')
    requests('art/apricot@1.json','art/apricot@1.json')
    # Existing local art and recipes win even after a successful cache hit.
    (work/'art').mkdir()
    local = json.loads((ROOT/'art/dusk@1.json').read_bytes())
    local['focus'] = '本地'
    (work/'art/dusk@1.json').write_text(json.dumps(local))
    assert run('guide','--short','art/dusk@1.json')['focus'] == '本地'
    (work/'project').mkdir()
    (work/'project/own.json').write_text(json.dumps(dict(namespace='vegetation',
        assets=[dict(id='pine',source='forge/block@1',params={'size':[3,2,1]})])))
    assert run('show','vegetation:pine@1')['footprint']['size'] == [3,2,1]
    (work/'project/own.json').unlink()
    mark = dict(outline=[[0,0],[.4,0],[.2,.3]],depth=.03,at=[0,.8,0])
    doc = dict(parts=dict(wall={'size':[2,2,1]},mark_1=mark))
    (work/'背面.json').write_text(json.dumps(doc))
    blocked = run('build','背面.json','遮住','--preview','--eye','0','0','1')
    assert blocked['occlusion']['examples'] == [dict(id='mark_1',behind='wall',count=1)]
    mark['at'] = 'wall.front'
    (work/'正面.json').write_text(json.dumps(doc))
    assert 'occlusion' not in run('build','正面.json','露出','--compare','遮住')
    assert read('露出/preview.json')['camera'] == read('遮住/preview.json')['camera']
    run('build','林.json','坏机位','--eye','0','0','0',error='已保留')
    assert (work/'坏机位/scene.obj').is_file() and not (work/'坏机位/preview.png').exists()
    cached = next(p for p in (work/'.forge-cache').glob('*.json') if p.read_bytes()==(ROOT/'examples/vegetation.json').read_bytes())
    cached.write_bytes(b'x'*cached.stat().st_size)
    run('build','松.json','损坏',error='校验失败')
    assert not (work/'损坏').exists()
    cached.unlink()
    cached.symlink_to(ROOT/'examples/vegetation.json')
    run('check','松.json',error='缓存无效')
    requests()
    print('Portable OK: isolated Node, parity, lazy files, cache, offline replay, local overrides, previews and failures')


if __name__ == '__main__':
    with TemporaryDirectory() as scratch:
        exercise(Path(scratch))
