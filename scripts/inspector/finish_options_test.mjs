import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {validateWeathering,resolveWeathering,changeWeathering,finishOffset} from './finish_options.mjs';

// Both offline entry points must reject typos before writing an output.
const valid=[0,1,.54,{},{age:0},{spots:1},{age:.2,slots:{rail:{spots:0}}},
  {legacy:0,slots:{框:{},把手:{age:.25}}}];
const invalid=[true,[],null,'',-1,1.1,{years:0},{age:null},{spots:'0'},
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
