// node scripts/inspector/pbr_test.mjs
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {forgeSurfaces,makeSurfaceMaps} from './pbr.mjs';

for(const key of ['','Metal','toString','__proto__',null,{}])
  assert.throws(()=>makeSurfaceMaps(key),/Unknown surface/);
for(const size of [0,-4,1.5,'256',NaN,Infinity,1025])
  assert.throws(()=>makeSurfaceMaps('steel',size),/integer/);

// The step through a wrapped edge must be comparable to other texel
// steps. Allow one level of quantisation on almost flat normals.
function checkSeams(data,size,stride,id){
  let all=0,seam=0;
  for(let line=0;line<size;line++){
    for(let pos=0;pos<size;pos++){
      const start=line*size/stride;
      const i=4*(start+pos*stride),j=4*(start+(pos+1)%size*stride);
      for(let c=0;c<4;c++){
        const step=Math.abs(data[i+c]-data[j+c]);
        all+=step;
        if(pos===size-1)seam+=step;
      }
    }
  }
  assert.ok(seam<=2*all/size+4*size,id+' tile seam');
}
// A 3x sample grid contains the exact centres of the smaller one.
function checkScale(id,size,settings){
  const low=makeSurfaceMaps(id,size,settings),high=makeSurfaceMaps(id,3*size,settings);
  for(const key of ['color','orm'])for(let k=0;k<low[key].length;k++){
    const x=(k>>2)%size,y=Math.floor((k>>2)/size),index=(3*y+1)*3*size+3*x+1;
    assert.equal(low[key][k],high[key][4*index+k%4]);
  }
}
const tiles={};
for(const [id,info] of Object.entries(forgeSurfaces)){
  assert.ok(info.label&&info.meters>0);
  const tile=tiles[id]=makeSurfaceMaps(id);
  assert.deepEqual(makeSurfaceMaps(id,256),tile);
  for(const map of Object.values(tile)){
    assert.ok(map instanceof Uint8Array);
    assert.equal(map.length,256*256*4);
    for(const axis of [1,256])checkSeams(map,256,axis,id);
  }
  const {normal,orm,color}=tile;
  for(let k=0;k<normal.length;k+=4){
    const n=Math.hypot(normal[k]-127.5,normal[k+1]-127.5,normal[k+2]-127.5);
    assert.ok(Math.abs(n-127.5)<.87&&normal[k+2]>127);
    assert.equal(normal[k+3],255);
    assert.equal(orm[k+3],255);
    if(id!=='chippedPaint'&&id!=='paintedMetal')assert.equal(color[k+3],255);
    if(id==='steel'||id==='sheetMetal')assert.ok(orm[k+2]>190);
    else if(id==='paintedMetal')assert.ok(Math.abs(orm[k+2]-.975*(255-color[k+3]))<=1);
    else if(id!=='oxidizedSteel')assert.equal(orm[k+2],0);
  }
  checkScale(id,64);
}
const {concrete:dry,wetConcrete:wet,chippedPaint:paint}=tiles;
assert.equal(forgeSurfaces.concrete.meters,forgeSurfaces.wetConcrete.meters);
let pools=0,unchanged=0,bare=0;
for(let k=0;k<dry.orm.length;k+=4){
  if(wet.orm[k+1]<28){
    assert.ok(wet.color[k]<dry.color[k]);
    assert.equal(wet.normal[k+2],255);
    pools++;
  }
  if(wet.orm[k+1]===dry.orm[k+1]&&wet.color[k]===dry.color[k])unchanged++;
  if(paint.color[k+3]===0)bare++;
}
const area=256*256;
assert.ok(pools>.1*area&&pools<.4*area);
assert.ok(unchanged>.15*area);
assert.ok(bare>.03*area&&bare<.3*area);
console.log('PBR textures OK');

for(const n of [true,-1,1.01,null,NaN,Infinity])
  assert.throws(()=>makeSurfaceMaps('steel',32,n),/weathering/);
for(const id of ['concrete','chippedPaint','steel','wetConcrete','glass']){
  const aged=makeSurfaceMaps(id,256,.8);
  if(id==='wetConcrete'||id==='glass')assert.deepEqual(aged,tiles[id]);
  else assert.notDeepEqual(aged,tiles[id]);
}
for(const id of ['curtainWall','apartments']){
  const tile=tiles[id];
  // Both wall and glazing present. The upper cap samples opaque trim.
  assert.ok(tile.orm[1]>96);
  let panes=0;
  for(let i=1;i<tile.orm.length;i+=4)panes+=tile.orm[i]<76;
  assert.ok(panes>area*.13&&panes<area*.75);
}
console.log('Facade tiles, weathering boundaries and unchanged wet slab OK');

// Numeric weathering and the omitted option are snapshots of the original
// nine surfaces. Include the maps used for normals, not just average colour.
for(const [wear,expected] of [
  [0,'e4c7cdafea782b8d1c175fff476e0c0305b2d89e9c2e8d0f8350e57bd23d9673'],
  [.65,'5bd248d33fd761f3887beedfff84d2b61ffd77f69965a016d9fa9b1e91ee399b'],
]){
  const hash=createHash('sha256');
  for(const id of ['concrete','wetConcrete','chippedPaint','steel','glass','fabric','rubber','apartments','curtainWall']){
    const {color,orm,normal}=makeSurfaceMaps(id,256,wear);
    hash.update(color).update(orm).update(normal);
  }
  assert.equal(hash.digest('hex'),expected);
}
for(const invalid of [[],{}, {age:1},{spots:0},{age:0,spots:0,extra:1},
  {age:0,spots:0,gloss:undefined},{age:0,spots:0,gloss:1,extra:1},
  {age:0,spots:0,detail:undefined},{age:0,spots:0,detail:1,extra:0},
  ...[null,-.1,1.1,'1',false,NaN,Infinity].flatMap(x=>[{age:x,spots:0},{age:0,spots:x},{age:0,spots:0,detail:x},{age:0,spots:0,gloss:x}])])
  assert.throws(()=>makeSurfaceMaps('glass',64,invalid),/weathering/);

const tune={age:.4,spots:.35};
const originalMaps=createHash('sha256');
for(const [id,baseline] of Object.entries(tiles)){
  const fresh=makeSurfaceMaps(id,256,{age:0,spots:0});
  const aged=makeSurfaceMaps(id,256,{age:1,spots:0});
  const spotted=makeSurfaceMaps(id,256,{age:0,spots:1});
  const both=makeSurfaceMaps(id,256,{age:1,spots:1});
  const sample=makeSurfaceMaps(id,256,tune);
  assert.deepEqual(sample,makeSurfaceMaps(id,256,tune));
  if(!['clearGlass','interior','lightStrip','timber','ceramic'].includes(id))originalMaps.update(sample.color).update(sample.orm).update(sample.normal);
  assert.deepEqual(sample,makeSurfaceMaps(id,256,{...tune,detail:0}));
  for(const tile of [fresh,aged,spotted,both,sample]){
    for(const map of Object.values(tile))for(const axis of [1,256])checkSeams(map,256,axis,id);
    if(id==='wetConcrete'||forgeSurfaces[id].bays){
      const slab=id==='wetConcrete',threshold=slab?128:76;
      for(let k=0;k<4*area;k+=4){
        const protectedTexel=baseline.orm[k+1]<threshold;
        assert.equal(tile.orm[k+1]<threshold,protectedTexel);
        if(slab&&protectedTexel)for(const map of ['color','orm','normal']){
          for(let c=k;c<k+4;c++)assert.equal(tile[map][c],baseline[map][c]);
        }
      }
      if(!slab)assert.deepEqual(tile.normal,baseline.normal);
    }
  }
  let finish=0,local=0,paintArea=0,edges=0;
  for(let k=0;k<4*area;k+=4){
    finish+=fresh.color[k]!==aged.color[k];
    local+=fresh.color[k]!==spotted.color[k];
    if(id==='chippedPaint'||id==='paintedMetal'){
      assert.equal(fresh.color[k+3],255);
      assert.equal(aged.color[k+3],255);
      assert.equal(spotted.color[k+3],both.color[k+3]);
      assert.ok(sample.color[k+3]>=both.color[k+3]);
      const bare=sample.color[k+3]<128;
      paintArea+=bare;
      if(id==='paintedMetal'){
        assert.equal(aged.orm[k+2],0);
        if(sample.color[k+3]===0){
          assert.ok(sample.orm[k+2]>220);
          assert.ok(sample.color[k+2]>sample.color[k]);
        }
      }
      edges+=bare!==(sample.color[(k+1024)%(4*area)+3]<128);
      edges+=bare!==(sample.color[k-k%1024+(k+4)%1024+3]<128);
    }
  }
  assert.ok(finish>.5*area&&local>.05*area,id+' responds to both controls');
  // Clustered flaking has less boundary per exposed area than the old flecks.
  if(id==='chippedPaint')assert.ok(paintArea>.03*area&&paintArea<.12*area&&edges<.6*paintArea);
  if(id==='paintedMetal')assert.ok(paintArea>.01*area&&paintArea<.08*area);
}
assert.equal(originalMaps.digest('hex'),'39a2342e38a00358e5a8b6d4aa5cfb3db680c265e04b79792ba862ba7fd57376');
console.log('Legacy bytes, independent age and spots, seams, flakes, reflections and pane masks OK');

for(const id of ['sheetMetal','paintedMetal','oxidizedSteel']){
  for(const age of [0,.7,1])assert.deepEqual(makeSurfaceMaps(id,64,age),
    makeSurfaceMaps(id,64,{age,spots:.35}));
}
const sheet=makeSurfaceMaps('sheetMetal',256,tune);
const zinc=makeSurfaceMaps('steel',256,tune);
const oxide=makeSurfaceMaps('oxidizedSteel',256,tune);
let along=0,across=0,nx=0,ny=0,softness=0,rust=0,metal=0;
for(let k=0;k<4*area;k+=4){
  const rough=sheet.orm[k+1];
  along+=Math.abs(rough-sheet.orm[k-k%1024+(k+4)%1024+1]);
  across+=Math.abs(rough-sheet.orm[(k+1024)%(4*area)+1]);
  nx+=Math.abs(sheet.normal[k]-127.5);
  ny+=Math.abs(sheet.normal[k+1]-127.5);
  softness+=rough-zinc.orm[k+1];
  if(oxide.orm[k+2]<20){
    rust++;
    assert.ok(oxide.color[k]>oxide.color[k+2]+50&&oxide.orm[k+1]>160);
  }
  if(oxide.orm[k+2]>190)metal++;
}
assert.ok(across>4*along&&ny>1.8*nx&&softness>15*area);
assert.ok(rust>.1*area&&metal>.35*area);
console.log('Directional sheet, enamel coverage and exposed metal/oxide OK');

// Detail is shared by the GLB and the editor. It cannot uncover new paint
// chips, rust through intact zinc, change pane masks or disturb water.
for(const [id,info] of Object.entries(forgeSurfaces)){
  const settings={...tune,detail:1};
  const plain=makeSurfaceMaps(id,256,tune),fine=makeSurfaceMaps(id,256,settings);
  if(!info.detail){
    assert.deepEqual(plain,fine,id);
    continue;
  }
  for(const map of Object.values(fine))for(const axis of [1,256])checkSeams(map,256,axis,id);
  let changed=0,rough=0,smoother=0,bump=0;
  for(let k=0;k<4*area;k+=4){
    assert.equal(fine.color[k+3],plain.color[k+3]);
    assert.equal(fine.orm[k+2],plain.orm[k+2]);
    const delta=fine.orm[k+1]-plain.orm[k+1];
    rough+=delta>6;smoother+=delta< -6;
    bump+=fine.normal[k]!==plain.normal[k]||fine.normal[k+1]!==plain.normal[k+1];
    changed+=Math.abs(fine.color[k]-plain.color[k])>=4;
    if(id==='apartments'&&plain.orm[k+1]<76)
      for(let c=0;c<3;c++)assert.equal(fine.color[k+c],plain.color[k+c]);
  }
  assert.ok(changed>.08*area,id+' visible texture');
  if(id==='apartments'){
    assert.deepEqual(fine.normal,plain.normal);
    assert.deepEqual(fine.orm,plain.orm);
  }else{
    assert.ok(bump>.07*area,id+' surface relief');
    if(id!=='concrete')assert.ok(rough>.08*area&&smoother>.08*area,id+' varied reflection');
  }
  checkScale(id,32,settings);
}
console.log('Close-up texture, stable coverage, scale, seams and protected finishes OK');

// A shared global value is safe for mixed finishes. Never brighten a
// rust patch, replace intact paint with metal, or change the chipped edges.
const polishedMeans={};
for(const [id,info] of Object.entries(forgeSurfaces)){
  const wear={age:.54,spots:.71,detail:.62};
  const a=makeSurfaceMaps(id,128,wear);
  assert.deepEqual(a,makeSurfaceMaps(id,128,{...wear,gloss:0}));
  const b=makeSurfaceMaps(id,128,{...wear,gloss:.5});
  const c=makeSurfaceMaps(id,128,{...wear,gloss:1});
  if(!info.gloss){
    assert.deepEqual(a,c,id);
    continue;
  }
  checkScale(id,32,{...wear,gloss:1});
  assert.deepEqual(a.color,c.color);
  assert.deepEqual(a.normal,c.normal);
  let sharper=0,protectedRust=0,total=0,exposed=0;
  for(let k=0;k<a.orm.length;k+=4){
    for(const j of [0,2,3])assert.equal(a.orm[k+j],c.orm[k+j]);
    assert.ok(a.orm[k+1]>=b.orm[k+1]&&b.orm[k+1]>=c.orm[k+1]);
    if(id!=='paintedMetal'&&a.orm[k+2]<36){
      assert.equal(a.orm[k+1],c.orm[k+1]);
      protectedRust++;
    }
    if(a.orm[k+2]>207){total+=c.orm[k+1];exposed++}
    if(a.orm[k+1]-c.orm[k+1]>18)sharper++;
  }
  if(id==='oxidizedSteel')assert.ok(protectedRust>1024);
  assert.ok(sharper>1024,id+' highlight');
  if(exposed)polishedMeans[id]=total/exposed;
}
assert.ok(polishedMeans.sheetMetal+12<polishedMeans.steel);
console.log('Gloss only changes roughness, preserving oxide, tint, paint and non-metals');
