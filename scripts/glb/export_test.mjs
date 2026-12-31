// Real, independently decoded Forge exports. Run after the native debug build.
import assert from 'node:assert/strict';
import { spawnSync,execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
import { existsSync,mkdtempSync,readFileSync,rmSync,writeFileSync } from 'node:fs';
import { inflateSync } from 'node:zlib';
import { forgeSurfaces,makeSurfaceMaps } from '../inspector/pbr.mjs';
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
  const same=trial('paint-grain',{detail:.85,slots:{blue:{detail:0}}});
  assert.equal(same.doc.textures.length,3);
  for(const slot of slots)finishes[slot]='steel';
  const metals=trial('fine-grain',{detail:.85,slots:{blue:{detail:0}}});
  assert.equal(metals.doc.textures.length,6);
  const normals=metals.doc.materials.map(m=>metals.png(m.normalTexture));
  assert(normals[0].equals(normals[2])&&!normals[0].equals(normals[1]));
  const polished=trial('polished',{gloss:.87,slots:{blue:{gloss:0}}});
  const [polish,plain,also]=polished.doc.materials.map(m=>m.pbrMetallicRoughness);
  assert.equal(polished.doc.textures.length,6);
  assert.deepEqual(polish,also);
  assert(polished.png(polish.baseColorTexture).equals(polished.png(plain.baseColorTexture)));
  assert(!polished.png(polish.metallicRoughnessTexture).equals(polished.png(plain.metallicRoughnessTexture)));
  for(const slot of slots)finishes[slot]='chippedPaint';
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

function metalCopies(pack) {
  // Same prototype, slot and colour. Only the exact target may change.
  const instances=['左','右','中','右侧','底','顶'].map((part,i)=>({...pack.instances[1],
    parent:null,id:'板/'+part,position:[i*.25,0,0]}));
  const materials={default:{...pack.materials.default,baseColor:[1,0,1]}};
  const finishes={default:'sheetMetal'};
  const finishPaths={'板/左':'oxidizedSteel','板/右':'paintedMetal','板/中':'base',
    '板/底':'chippedPaint','板/顶':'paintedMetal','板':'base'};
  save('brick/metal.json',{...pack,instances,materials});
  save('views.json',{finishes,finishPaths});
  const {doc}=build('brick/metal.json','metal.glb');
  const prim=doc.nodes.map(n=>doc.meshes[n.mesh].primitives[0]);
  assert.deepEqual(prim.map(p=>doc.materials[p.material].extras?.forgeSurface),
    ['oxidizedSteel','paintedMetal',undefined,'sheetMetal','chippedPaint','paintedMetal']);
  assert.equal(doc.nodes[1].mesh,doc.nodes[5].mesh);
  assert.equal(prim[1].attributes.POSITION,prim[4].attributes.POSITION);
  assert.equal(prim[1].attributes.COLOR_0,undefined);
  assert.equal(prim[2].attributes.TEXCOORD_0,undefined);
  assert.deepEqual(doc.materials[prim[2].material].pbrMetallicRoughness.baseColorFactor,[1,0,1,1]);
  assert.equal(doc.textures.length,12);

  const zone={id:'港',position:[10,0,0],rotation:[0,0,0,1],scale:[1,1,1]};
  const wear={age:.72,spots:1,detail:.79};
  save('brick/metal.json',{...pack,instances,materials,zone});
  save('views.json',{finishes,finishPaths:{...finishPaths,'港/板/左':'paintedMetal','城/板/中':'base'},
    weathering:{slots:{default:wear,paintedMetal:{spots:0}}},facadeVariation:.5});
  const scoped=build('brick/metal.json','zone.glb');
  assert.match(scoped.report.warnings.join(),/facadeVariation/);
  const missed=scoped.report.warnings.filter(s=>s.includes('finishPaths'));
  assert.equal(missed.length,1);
  assert.match(missed[0],/7 条/);
  const [paint,sheet]=scoped.doc.materials;
  assert.equal(paint.extras.forgeSurface,'paintedMetal');
  assert.equal(sheet.extras.forgeSurface,'sheetMetal');
  assert.equal(scoped.doc.materials.length,2);
  assert(scoped.doc.nodes.slice(2).every(n=>scoped.doc.meshes[n.mesh].primitives[0].material===1));

  // Decode the single, unfiltered IDAT from binary.mjs. Green is zero on
  // the authored coat, unchanged on bare metal, and alpha is opaque on both.
  function decode(texture) {
    const png=scoped.png(texture);
    const rows=inflateSync(png.subarray(41,41+png.readUInt32BE(33)));
    return rows.filter((_,i)=>i%(256*4+1)!==0);
  }
  const {color,orm}=makeSurfaceMaps('paintedMetal',256,wear);
  assert(decode(paint.pbrMetallicRoughness.metallicRoughnessTexture).equals(orm));
  const baked=decode(paint.pbrMetallicRoughness.baseColorTexture);
  for(const coverage of [0,255]) {
    const alpha=color.findIndex((v,i)=>i%4===3&&v===coverage);
    assert(alpha>=0);
    assert.equal(baked[alpha],255);
    assert.equal(baked[alpha-2],coverage?0:color[alpha-2]);
  }
}

try {
  const forge=(...args)=>execFileSync('_build/native/debug/build/cmd/forge/forge.exe',args,{cwd});
  forge('pack','examples/weave.json',path('brick'));
  const original=read('brick/pack.json');
  forge('pack','examples/glazing.json',path('display'),'worlds/glazing.json');
  save('views.json',{weathering:{slots:{clearGlass:{transmission:.8},lightStrip:{power:.4}}}});
  const display=build('display/pack.json','display.glb');
  const byFinish=key=>display.doc.materials.find(m=>m.extras?.forgeSurface===key);
  const pane=byFinish('clearGlass');
  assert.equal(pane.alphaMode,'BLEND');
  assert(Math.abs(pane.pbrMetallicRoughness.baseColorFactor[3]-.252)<1e-6);
  const [red,green,blue]=byFinish('lightStrip').emissiveFactor;
  assert(Math.abs(red-.4)<1e-6&&red>green&&green>blue&&blue>0);
  assert.equal(byFinish('interior').alphaMode,undefined);
  assert.match(display.report.warnings.join(),/局部照明/);
  save('views.json',{weathering:{power:0,transmission:0}});
  const dark=build('display/pack.json','dark.glb').doc.materials;
  assert.deepEqual(dark.find(m=>m.name==='lightStrip').emissiveFactor,[0,0,0]);
  assert.equal(dark.find(m=>m.name==='clearGlass').pbrMetallicRoughness.baseColorFactor[3],1);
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
  save('views.json',{finishes:{default:'wetConcrete'},finishPaths:{},facadeVariation:0});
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
  for(const weathering of [null,{gloss:1.1},{slots:{paint:{gloss:false}}},{age:true},{legacy:0,age:.4},{slots:{paint:{spots:-1}}},{slots:{paint:{spot:0}}}]) {
    save('views.json',{weathering});
    build('brick/pack.json','bad.glb',/weathering/);
    assert(!existsSync(path('bad.glb')));
  }
  for(const finishPaths of [null,[],{' ':'steel'},{a:'lamp'},{a:'toString'},{a:12}]) {
    save('views.json',{finishPaths});
    build('brick/pack.json','bad.glb',/finishPaths/);
    assert(!existsSync(path('bad.glb')));
  }
  save('views.json',{facadeVariation:2});
  build('brick/pack.json','bad.glb',/facadeVariation/);
  // The same slot, prototype and UV phase may still have distinct local
  // settings. No hidden edit should change the source geometry.
  const copies=Array.from({length:32},(_,i)=>({...original.instances[1],id:'件'+i,parent:null}));
  save('brick/pair.json',{...original,instances:copies});
  for(const [name,key] of [['timber','grainDirection'],['ceramic','glaze'],['fabric','transmission']]){
    const paths=Object.fromEntries(copies.map((r,i)=>[r.id,{[key]:i%2?.85:0}]));
    save('views.json',{finishes:{default:name},weathering:{paths}});
    const v=build('brick/pair.json',name+'.glb');
    assert.equal(v.report.materials,2);
    assert.equal(v.report.textures,name==='fabric'?3:6);
    assert.equal(new Set(v.doc.meshes.map(m=>m.primitives[0].attributes.POSITION)).size,1);
    for(const [i,n] of v.doc.nodes.entries()){
      const prim=v.doc.meshes[n.mesh].primitives[0];
      assert.equal(prim.material,i%2);
    }
    if(name==='fabric'){
      assert.equal(v.doc.materials[1].extras.clothTransmission,.85);
      assert.equal(v.doc.materials[1].alphaMode,'BLEND');
      assert.equal(v.doc.materials[0].alphaMode,undefined);
      assert.match(v.report.warnings.join(),/织物透光/);
    }
  }
  save('vessel.json',{parts:{小罐:{profile:[[0,.65],[.55,1],[1,.5]],radius:.112,height:.26,sides:32,bore:.35}}});
  forge('pack',path('vessel.json'),path('vessel'));
  save('views.json',{finishes:{default:'ceramic'},weathering:{crazing:.6}});
  const vessel=build('vessel/pack.json','vessel.glb');
  const va=vessel.doc.meshes[0].primitives[0].attributes;
  const vesselUV=vessel.vec(va.TEXCOORD_0,2*vessel.doc.accessors[va.TEXCOORD_0].count);
  const horiz=vesselUV.filter((x,i)=>i%2===0);
  assert(Math.max(...horiz)-Math.min(...horiz)>=3-1e-5);
  assert.equal(vessel.report.textures,3);
  save('views.json',{weathering:{paths:{旧件:{glaze:.9}}},finishes:{旧槽:'timber'}});
  const stale=build('brick/pack.json','stale.glb').report.warnings.join();
  assert.match(stale,/旧件/);assert.match(stale,/旧槽/);
  weatheredCopies(original);
  metalCopies(original);
  forge('pack','examples/luggage.json',path('case'),'worlds/lacquer.json');
  save('views.json',{finishes:{paint:'chippedPaint',gold:'steel',jade:'lamp',hide:'base'}});
  const cases=build('case/pack.json','case.glb');
  assert.equal(cases.doc.materials.filter(m=>m.name==='paint').length,2);
  assert.equal(cases.report.textures,7);
  assert.match(cases.report.warnings.join(),/lamp/);
  const lamp=read('case/pack.json').instances.find(row=>row.material==='jade');
  save('views.json',{...read('views.json'),finishPaths:{[lamp.id]:'paintedMetal'}});
  const protectedCase=build('case/pack.json','protected.glb');
  assert.match(protectedCase.report.warnings.join(),/finishPaths/);
  assert.deepEqual(readFileSync(path('case.glb')),readFileSync(path('protected.glb')));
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
  console.log('OK GLB: transforms, reuse, linear colours, metres, paint, metals, exact paths, weathering, UV phases, replay and failures');
} finally {rmSync(tmp,{recursive:true,force:true});}
