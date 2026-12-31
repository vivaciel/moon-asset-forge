// Real, independently decoded Forge exports. Run after the native debug build.
import assert from 'node:assert/strict';
import { spawnSync,execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
import { existsSync,mkdtempSync,readFileSync,rmSync,writeFileSync } from 'node:fs';
import { forgeSurfaces } from '../inspector/pbr.mjs';
import { finishDefaults,finishOffset } from '../inspector/finish_options.mjs';
const tmp=mkdtempSync(join(tmpdir(),'forge-glb-'));
const path=name=>join(tmp,name), read=f=>JSON.parse(readFileSync(path(f)));
const save=(f,data)=>writeFileSync(path(f),JSON.stringify(data));
const cwd=fileURLToPath(new URL('../../',import.meta.url));
function build(input,output,fail) {
  const proc=spawnSync(process.execPath,['scripts/glb/export.mjs',path(input),
    '--views',path('views.json'),'-o',path(output)],{cwd,encoding:'utf8'});
  if(fail) {
    assert.notEqual(proc.status,0);
    assert.match(proc.stderr,fail);
    return;
  }
  assert.equal(proc.status,0,proc.stderr);
  const file=readFileSync(path(output));
  assert.equal(file.readUInt32LE(),0x46546c67);
  assert.equal(file.readUInt32LE(8),file.length);
  const start=20+file.readUInt32LE(12);
  const doc=JSON.parse(file.subarray(20,start));
  assert.equal(doc.buffers[0].byteLength,file.length-start-8);
  const view=i=>start+8+doc.bufferViews[i].byteOffset;
  const vec=(i,n)=>Array.from({length:n},(_,k)=>file.readFloatLE(view(doc.accessors[i].bufferView)+4*k));
  for(const image of doc.images||[])assert.equal(file.readUInt32BE(view(image.bufferView)),0x89504e47);
  const png=texture=>{
    const id=doc.images[doc.textures[texture.index].source].bufferView;
    return file.subarray(view(id),view(id)+doc.bufferViews[id].byteLength);
  };
  return {doc,vec,png,report:JSON.parse(proc.stdout)};
}

function weatheredCopies(pack) {
  // Same colour and geometry, three names, two distinct finishes. Render
  // order and zone ownership must never select a new grain pattern.
  const slots=['red','blue','alias'];
  const finishes=Object.fromEntries(slots.map(s=>[s,'chippedPaint']));
  const materials=Object.fromEntries(slots.map(s=>[s,pack.materials.default]));
  const instances=Array.from({length:96},(_,i)=>({...pack.instances[1],parent:null,
    id:'墙/砖'+i,material:slots[i%3],position:[i*.25,0,0]}));
  function trial(name,weathering,zone=null) {
    save('brick/many.json',{...pack,instances:zone?[...instances].reverse():instances,materials,zone});
    save('views.json',{finishes,weathering});
    return build('brick/many.json',name+'.glb');
  }
  const {doc,vec,png}=trial('two-finishes',{slots:{blue:{spots:.92},alias:{...finishDefaults}}});
  assert.equal(doc.materials.length,3);
  assert.equal(doc.textures.length,6);
  const [a,b,c]=doc.materials.map(m=>m.pbrMetallicRoughness);
  assert.deepEqual(a,c);
  assert(!png(a.baseColorTexture).equals(png(b.baseColorTexture)));
  assert(!png(a.metallicRoughnessTexture).equals(png(b.metallicRoughnessTexture)));
  const prim=doc.meshes.map(m=>m.primitives[0]);
  assert.equal(new Set(prim.map(p=>p.indices)).size,1);
  for(const key of ['POSITION','NORMAL','TANGENT'])
    assert.equal(new Set(prim.map(p=>p.attributes[key])).size,1);
  const variants=new Set(prim.map(p=>p.attributes.TEXCOORD_0));
  assert(variants.size>1&&variants.size<=16);
  assert(prim.length<=slots.length*variants.size);
  const legacy=trial('legacy',.54);
  const patched=trial('patch',{legacy:.54,slots:{blue:{spots:.92}}},
    {id:'新区',position:[10,0,0],rotation:[0,0,0,1],scale:[1,1,1]});
  const ref=legacy.doc.meshes[0].primitives[0].attributes.TEXCOORD_0;
  const uv=legacy.vec(ref,2);
  const old=legacy.png(legacy.doc.materials[0].pbrMetallicRoughness.baseColorTexture);
  for(const m of patched.doc.materials)
    assert.equal(old.equals(patched.png(m.pbrMetallicRoughness.baseColorTexture)),m.name!=='blue');
  for(const [i,node] of doc.nodes.entries()) {
    const shift=finishOffset('chippedPaint',node.name);
    const actual=vec(prim[node.mesh].attributes.TEXCOORD_0,2);
    assert(actual.every((x,k)=>Math.abs(x-uv[k]-shift[k])<1e-6));
    const after=patched.doc.nodes.at(-1-i);
    const attrs=patched.doc.meshes[after.mesh].primitives[0].attributes;
    assert.deepEqual(patched.vec(attrs.TEXCOORD_0,2),instances[i].material==='blue'?actual:uv);
  }
}

try {
  const forge=(...args)=>execFileSync('_build/native/debug/build/cmd/forge/forge.exe',args,{cwd});
  forge('pack','examples/weave.json',path('brick'));
  const original=read('brick/pack.json');
  save('views.json',{});
  const {doc,vec}=build('brick/pack.json','plain.glb');
  assert.equal(doc.nodes.length,original.instances.length);
  assert.equal(doc.meshes.length,Object.keys(original.meshes).length);
  assert.equal(doc.textures,undefined);
  assert.equal(doc.materials[0].pbrMetallicRoughness.roughnessFactor,.8);
  for(const [i,row] of original.instances.entries()) {
    const node=doc.nodes[i];
    assert.equal(node.name,row.id);
    assert.deepEqual(node.translation,row.position);
    assert.deepEqual(node.rotation,row.rotation);
    assert.deepEqual(node.scale,row.scale);
    if(row.parent)assert(doc.nodes.find(n=>n.name===row.parent).children.includes(i));
  }
  const brick=read('brick/'+original.meshes[original.instances[1].mesh]);
  const attrs=doc.meshes[0].primitives[0].attributes;
  const linear=((brick.colors[0]+.055)/1.055)**2.4;
  assert(Math.abs(vec(attrs.COLOR_0,1)[0]-linear)<1e-6);
  assert.deepEqual(vec(attrs.POSITION,3),brick.positions.slice(0,3).map(Math.fround));
  save('views.json',{finishes:{default:'wetConcrete'}});
  const wet=build('brick/pack.json','wet.glb');
  assert.equal(wet.report.textures,3);
  const mat=wet.doc.materials[0];
  assert.equal(mat.occlusionTexture.index,mat.pbrMetallicRoughness.metallicRoughnessTexture.index);
  const surface=wet.doc.meshes[0].primitives[0].attributes;
  assert.equal(wet.doc.accessors[surface.TANGENT].type,'VEC4');
  const uv=wet.vec(surface.TEXCOORD_0,wet.doc.accessors[surface.TEXCOORD_0].count*2);
  assert(Math.abs(Math.max(...uv)-Math.min(...uv)-.24/forgeSurfaces.wetConcrete.meters)<1e-6);
  build('brick/pack.json','wet.glb',/EEXIST/);
  build('brick/pack.json','copy.glb');
  assert.deepEqual(readFileSync(path('wet.glb')),readFileSync(path('copy.glb')));
  assert.deepEqual(read('brick/pack.json'),original);
  save('views.json',{weathering:1.2});
  build('brick/pack.json','bad.glb',/weathering/);
  save('views.json',{finishes:{default:'apartments'},weathering:.6});
  const houses=build('brick/pack.json','houses.glb');
  const houseAttrs=houses.doc.meshes[0].primitives[0].attributes;
  const coords=houses.vec(houseAttrs.TEXCOORD_0,houses.doc.accessors[houseAttrs.TEXCOORD_0].count*2);
  assert.ok(coords.some(x=>x===.5/256)&&coords.some(x=>x!==.5/256));
  assert.equal(houses.doc.materials[0].extras.forgeSurface,'apartments');
  save('views.json',{finishes:{default:'apartments'},weathering:{}});
  const fresh=build('brick/pack.json','fresh.glb');
  assert.deepEqual(fresh.vec(fresh.doc.meshes[0].primitives[0].attributes.TEXCOORD_0,coords.length),coords);
  for(const weathering of [null,{age:true},{legacy:0,age:.4},{slots:{paint:{spots:-1}}},{slots:{paint:{spot:0}}}]) {
    save('views.json',{weathering});
    build('brick/pack.json','bad.glb',/weathering/);
    assert(!existsSync(path('bad.glb')));
  }
  weatheredCopies(original);
  forge('pack','examples/luggage.json',path('case'),'worlds/lacquer.json');
  save('views.json',{finishes:{paint:'chippedPaint',gold:'steel',jade:'lamp',hide:'base'}});
  const cases=build('case/pack.json','case.glb');
  assert.equal(cases.doc.materials.filter(m=>m.name==='paint').length,2);
  assert.equal(cases.report.textures,7);
  assert.match(cases.report.warnings.join(),/lamp/);
  for(const [change,error] of [
    [row=>row.external='forest/pine',/外部资源/],
    [row=>row.parent=row.id,/循环/],
    [row=>row.scale=[1,0,1],/变换/],
    [row=>row.mesh='missing',/网格/],
    [(row,data)=>data.meshes[row.mesh]='..\/views.json',/越界/]
  ]) {
    const bad=structuredClone(original);
    change(bad.instances[1],bad);
    save('brick/bad.json',bad);
    build('brick/bad.json','bad.glb',error);
    assert(!existsSync(path('bad.glb')));
  }
  console.log('OK GLB: transforms, reuse, linear colours, metres, paint, weathering, UV phases, replay and failures');
} finally {rmSync(tmp,{recursive:true,force:true});}
