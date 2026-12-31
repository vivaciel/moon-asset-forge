// node scripts/inspector/pbr_test.mjs
import assert from 'node:assert/strict';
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
    if(id!=='chippedPaint')assert.equal(color[k+3],255);
    if(id==='steel')assert.ok(orm[k+2]>190);
    else assert.equal(orm[k+2],0);
  }
  // A 3x sample grid contains the exact centres of the smaller one.
  const low=makeSurfaceMaps(id,64),high=makeSurfaceMaps(id,192);
  for(const key of ['color','orm'])for(let k=0;k<low[key].length;k++){
    const x=(k>>2)%64,y=k>>8,index=(3*y+1)*192+3*x+1;
    assert.equal(low[key][k],high[key][4*index+k%4]);
  }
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
