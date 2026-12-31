import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {validateWeathering,resolveWeathering,changeWeathering,finishOffset} from './finish_options.mjs';

// Both offline entry points must reject typos before writing an output.
const valid=[{paths:{'街/窗':{grainDirection:.5,cracks:0,groove:1,damp:.3}}},{legacy:0,paths:{杯:{glaze:.8,crazing:.3}}},{power:.2,transmission:.5,slots:{玻璃:{transmission:0},灯:{power:0}}},{gloss:1,slots:{亮面:{gloss:0}}},{legacy:0,slots:{钢:{gloss:.75}}},{detail:.45},{legacy:0,slots:{钢:{detail:1}}},0,1,.54,{},{age:0},{spots:1},{age:.2,slots:{rail:{spots:0}}},
  {legacy:0,slots:{框:{},把手:{age:.25}}}];
const invalid=[{paths:[]},{paths:{' ':{}}},{paths:{杯:{glaze:1.01}}},{paths:{木:{groove:'0'}}},{paths:{木:{slots:{}}}},{power:1.2},{transmission:-1},{legacy:0,power:1},{slots:{窗:{transmission:true}}},{gloss:-.1},{gloss:true},{legacy:0,gloss:0},{slots:{a:{gloss:1.01}}},{detail:1.1},{legacy:0,detail:0},{slots:{a:{detail:'1'}}},true,[],null,'',-1,1.1,{years:0},{age:null},{spots:'0'},
  {slots:[]},{slots:{' ':{}}},{slots:{a:1}},{legacy:1,age:.5},
  ...[true,1.01,-.1,'1',{}].map(spots=>({slots:{框:{spots}}})),
  {slots:{框:{legacy:.21}}},{slots:{框:{spot:1}}}];
for(const v of valid)validateWeathering(v);
for(const v of invalid)assert.throws(()=>validateWeathering(v),/weathering/);
execFileSync('python3',['-B','-c',`
import json,sys
sys.path.insert(0,sys.argv[1])
from preview_pack import validate_weathering
valid,invalid=json.load(sys.stdin)
for item in valid: validate_weathering(item)
for item in invalid:
    try: validate_weathering(item)
    except ValueError as e: assert 'weathering' in str(e)
    else: raise AssertionError(item)
`,fileURLToPath(new URL('.',import.meta.url))],{input:JSON.stringify([valid,invalid])});

assert.deepEqual(resolveWeathering({}),{age:.4,spots:.35});
assert.equal(resolveWeathering(undefined,'paint'),0);
const lamp=changeWeathering({power:.7,transmission:.85},'内灯',{power:0});
assert.equal(resolveWeathering(lamp,'内灯').power,0);
assert.equal(resolveWeathering(lamp,'窗').power,.7);
assert.equal(resolveWeathering(changeWeathering(lamp,'窗',{transmission:0}),'窗').transmission,0);
const shine=changeWeathering({detail:.4,gloss:.82},'旧管',{gloss:0});
assert.deepEqual(resolveWeathering(shine,'旧管'),{age:.4,spots:.35,detail:.4});
assert.equal(resolveWeathering(shine,'裸板').gloss,.82);
assert.equal(resolveWeathering(changeWeathering(shine,'旧管',null),'旧管').gloss,.82);
const close=changeWeathering({age:.2,detail:.8},'钢',{detail:0});
assert.deepEqual(resolveWeathering(close,'钢'),{age:.2,spots:.35});
assert.equal(resolveWeathering(close,'墙').detail,.8);
assert.equal(resolveWeathering(changeWeathering(close,'钢',null),'钢').detail,.8);
const one=changeWeathering(.54,'red',{spots:.12});
assert.equal(resolveWeathering(one,'blue'),.54);
assert.deepEqual(resolveWeathering(one,'red'),{age:.54,spots:.12});
assert.equal(changeWeathering(one,'red',null),.54);
const both=changeWeathering(one,undefined,{age:.83,spots:.26});
assert.deepEqual(resolveWeathering(both,'red'),{age:.83,spots:.12});
assert.deepEqual(resolveWeathering(both,'blue'),{age:.83,spots:.26});
assert.deepEqual(resolveWeathering(changeWeathering(both,'red',null),'red'),{age:.83,spots:.26});
assert.deepEqual(one,{legacy:.54,slots:{red:{spots:.12}}});
const hostile=changeWeathering(both,'__proto__',{age:0});
assert.deepEqual(resolveWeathering(hostile,'__proto__'),{age:0,spots:.26});
assert.deepEqual(resolveWeathering(hostile,'toString'),{age:.83,spots:.26});
assert.equal({}.age,undefined);
const pieces=Array.from({length:512},(_,i)=>'trim/'+i);
const offsets=pieces.map(k=>finishOffset('steel',k));
assert.equal(new Set(offsets.map(String)).size,16);
for(const id of ['wetConcrete','apartments','curtainWall'])
  for(const k of pieces)assert.deepEqual(finishOffset(id,k),[0,0]);
console.log('Finish settings, per-axis inheritance, stable UV phases and Python / JS rejection OK');

import {forgeSurfaces} from './pbr.mjs';
import {finishPath,finishGroups,reviewFinishes,validateFinishPaths,validateFacadeVariation} from './finish_options.mjs';
const pack={zone:{id:'巷'},instances:[
  {id:'左/窗框1',material:'concrete',mesh:'a'},
  {id:'右/窗框2',material:'concrete',mesh:'a'},
  {id:'窗框3',material:'steel',mesh:'b'},
  {id:'玻璃',material:'default',mesh:'c'},
  {id:'座',material:'default',mesh:'c'},
  {id:'机箱',material:'steel',mesh:'d'},
  {id:'灯',material:'lamp',mesh:'e'},
  {id:'树',material:'default',asset:'tree',mesh:'f'},
  {id:'杆',material:'default'},
  {id:'河',material:'river',mesh:'g'}],
  assets:[{id:'tree',source:'forge/tree@1.5.0'}]};
const options={river:'water'};
const groups=finishGroups([pack,{...pack,zone:null}],options,forgeSurfaces);
assert.equal(groups.length,10);
assert.deepEqual(groups[0].paths,['巷/左/窗框1','巷/右/窗框2']);
assert.equal(finishPath(null,'左/窗框1'),'左/窗框1');
assert.equal(finishPath('巷','右/窗框2'),'巷/右/窗框2');
const review=reviewFinishes(groups,options,{'巷/左/窗框1':'base'});
assert.equal(review.length,8);
assert.deepEqual(review.find(g=>g.zone&&g.name==='窗框').paths,['巷/右/窗框2']);
assert.equal(review.find(g=>g.name==='玻璃').suggested,'glass');
assert.equal(review.find(g=>g.name==='机箱').suggested,'sheetMetal');
assert.equal(review.find(g=>g.name==='座').suggested,undefined);
assert.equal(reviewFinishes(groups,{default:'base',concrete:'steel',steel:'paintedMetal'}).length,0);
const good=[{}, {finishPaths:{'巷/左/窗框1':'base'},facadeVariation:0},
  {finishPaths:Object.fromEntries(Object.keys(forgeSurfaces).map(k=>[k,k])),facadeVariation:1}];
const bad=[...[true,-1,1.01,null,{}].map(facadeVariation=>({facadeVariation})),
  ...[null,'x',[],{' ':'base'},{x:null},{x:'lamp'},{x:'toString'},{x:'silk'}].map(finishPaths=>({finishPaths}))];
function validate(o){validateFinishPaths(o.finishPaths,forgeSurfaces);validateFacadeVariation(o.facadeVariation)}
for(const o of good)validate(o);
for(const o of bad)assert.throws(()=>validate(o),/finishPaths|facadeVariation/);
execFileSync('python3',['-B','-c',`
import sys,json
sys.path.insert(0,sys.argv[1])
from preview_pack import validate_finish_edits
good,bad=json.load(sys.stdin)
for o in good: validate_finish_edits(o)
for o in bad:
    try: validate_finish_edits(o)
    except ValueError: pass
    else: raise AssertionError(o)
`,fileURLToPath(new URL('.',import.meta.url))],{input:JSON.stringify([good,bad])});
console.log('OK  same names across slots and zones, overrides, special surfaces and input rejection');

import {finishKey,mergeWeathering,wrapTurns} from './finish_options.mjs';
const prior={age:.2,spots:.3,slots:{木:{groove:.75},灯:{power:.8}},paths:{'村/甲':{age:0,cracks:.7}}};
const merged=mergeWeathering(prior,{slots:{木:{damp:.4}},paths:{'村/甲':{grainDirection:.5}}});
assert.deepEqual(resolveWeathering(merged,'木','村/甲'),
  {age:0,spots:.3,cracks:.7,grainDirection:.5,damp:.4,groove:.75});
assert.deepEqual(resolveWeathering(merged,'木','村/乙'),{age:.2,spots:.3,groove:.75,damp:.4});
assert.equal(resolveWeathering(merged,'灯').power,.8);
assert.equal(prior.paths['村/甲'].grainDirection,undefined);
assert.equal(resolveWeathering(changeWeathering(merged,'木',null,'村/甲'),'木','村/甲').age,.2);
const old=mergeWeathering(.4,{paths:{'甲':{glaze:0}}});
assert.equal(resolveWeathering(old,'s','乙'),.4);
assert.equal(changeWeathering(old,'s',null,'甲'),.4);
assert.equal(wrapTurns('ceramic','forge/lathe@1.0.0',{radius:.112}),3);
assert.equal(wrapTurns('timber','forge/lathe@1.0.0',{radius:.112}),0);
assert.equal(finishKey('steel',{age:.4,spots:.2,glaze:1}),finishKey('steel',{age:.4,spots:.2}));
assert.notEqual(finishKey('ceramic',{age:.4,spots:.2,glaze:1}),finishKey('ceramic',{age:.4,spots:.2}));
console.log('OK  localized pin inheritance, partial imports and material map identity');
