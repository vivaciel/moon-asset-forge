// node scripts/inspector/timber_ceramic_test.mjs
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {forgeSurfaces,makeSurfaceMaps} from './pbr.mjs';

const base={age:.36,spots:.25};
const wood=fields=>makeSurfaceMaps('timber',256,{...base,...fields});
const clay=fields=>makeSurfaceMaps('ceramic',256,{...base,...fields});
const controls={
  timber:['grainDirection','groove','cracks','damp'],
  ceramic:['glaze','crazing'],
  fabric:['transmission']
};
for(const [id,keys] of Object.entries(controls)){
  const defaults={...base};
  for(const key of keys){
    defaults[key]=forgeSurfaces[id][key];
    for(const invalid of [-.01,1.01,null,undefined,'1',true,NaN,Infinity])
      assert.throws(()=>makeSurfaceMaps(id,32,{...base,[key]:invalid}),/weathering/);
  }
  assert.deepEqual(makeSurfaceMaps(id,64,base),makeSurfaceMaps(id,64,defaults));
}
assert.equal(forgeSurfaces.fabric.transmission,0);

function mean(data,offset,fn=x=>x){
  let sum=0;
  for(let k=offset;k<data.length;k+=4)sum+=fn(data[k],k);
  return sum/(data.length/4);
}
const relief=t=>mean(t.normal,0,(x,k)=>Math.abs(x-127.5)+Math.abs(t.normal[k+1]-127.5));
const darker=(a,b)=>mean(a.color,0,(x,k)=>x-b.color[k]>8);
// A periodic, non-axial texture must also join along both edges.
function difference(t,dx,dy){
  let sum=0,seam=0,count=0;
  for(let y=0;y<256;y++)for(let x=0;x<256;x++){
    const i=256*y+x,j=256*((y+dy)&255)+((x+dx)&255);
    const delta=Math.abs(t.color[4*i]-t.color[4*j]);
    sum+=delta;
    if(x+dx>255||y+dy>255||y+dy<0){seam+=delta;count++}
  }
  assert.ok(seam/count<=2*sum/65536+1,'visible tile seam');
  return sum/65536;
}
const flat=wood({grainDirection:0}),vertical=wood({grainDirection:.5});
assert.deepEqual(flat,wood({grainDirection:1}));
assert.ok(difference(flat,0,1)>2*difference(flat,1,0));
assert.ok(difference(vertical,1,0)>2*difference(vertical,0,1));
for(const d of [.13,.25,.41,.75]){
  const board=wood({grainDirection:d,groove:.7,cracks:.4,damp:.2});
  difference(board,0,1);difference(board,1,0);
  const sign=d>.5?-1:1;
  assert.ok(difference(board,1,sign)<difference(board,1,-sign));
}
const smooth=wood({groove:0}),cut=wood({groove:1});
assert.ok(relief(cut)>2*relief(smooth)&&mean(cut.orm,0)<mean(smooth.orm,0));
const dry=wood({damp:0}),wet=wood({damp:1});
assert.ok(mean(wet.color,0)<mean(dry.color,0)-20&&mean(wet.orm,1)<mean(dry.orm,1)-20);
assert.deepEqual(wet.normal,dry.normal);
const checks=darker(wood({cracks:0}),wood({cracks:1}));
assert.ok(checks>.01&&checks<.08,'splits confined to the grain');
// Even a small board cut from a relatively clean part of the tile should
// show a difference when the author adjusts the amount of spotting.
const sample=spots=>wood({age:.15,spots,grainDirection:.15,groove:.15,cracks:.15,damp:.15}).color;
const clean=sample(.15),marked=sample(.85);
for(let y=0;y<256;y+=32)for(let x=0;x<256;x+=32){
  let changed=0;
  for(let j=y;j<y+32;j++)for(let i=x;i<x+32;i++){
    const p=4*(j*256+i);
    if(clean[p]-marked[p]>1)changed++;
  }
  assert.ok(changed>10,'fine spots on a small timber offcut');
}

const matte=clay({glaze:0}),glazed=clay({glaze:1});
assert.ok(mean(matte.orm,1)>mean(glazed.orm,1)+120&&relief(matte)>relief(glazed)*2);
const open=clay({glaze:1,crazing:1}),lines=darker(glazed,open);
assert.ok(lines>.05&&lines<.3&&relief(open)>relief(glazed));
difference(open,0,1);difference(open,1,0);
assert.deepEqual(wood(),wood({glaze:1,crazing:1,transmission:.9}));
assert.deepEqual(clay(),clay({grainDirection:.4,cracks:1,groove:1,damp:1}));

// Snapshot all fifteen existing surfaces, including the shared crystal
// implementation. Fabric transmission and other new controls are not baked.
const legacy=createHash('sha256');
const extra=Object.fromEntries(Object.values(controls).flat().map(k=>[k,.81]));
for(const id of ['concrete','wetConcrete','chippedPaint','steel','sheetMetal','paintedMetal',
  'oxidizedSteel','glass','fabric','rubber','apartments','curtainWall','clearGlass','interior','lightStrip']){
  for(const wear of [0,.64,{age:.27,spots:.44,gloss:.65,detail:.51,...extra}]){
    const tile=makeSurfaceMaps(id,64,wear);
    legacy.update(tile.color).update(tile.normal).update(tile.orm);
  }
}
assert.equal(legacy.digest('hex'),'ca7dd48ebcc3543fc945c1d104e2bd27bf2d43609af31bd4bc0ab94465b2bf06');
console.log('Timber direction, relief, cracks, moisture, ceramic glaze, crazing and legacy PBR maps OK');
