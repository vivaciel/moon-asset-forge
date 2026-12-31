// node scripts/inspector/lod_test.mjs [three-0.174.0.tgz]
// Use the viewer's verified Three.js core directly, without a browser or npm install.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';

const archive = process.argv[2] || process.env.FORGE_THREE || 'out/review/three-0.174.0.tgz';
const core = execFileSync('python3', ['-B', '-c',
  'import sys; sys.path.insert(0,sys.argv[1]); import preview_pack; print(preview_pack.program(preview_pack.Path(sys.argv[2]))[0])',
  fileURLToPath(new URL('.', import.meta.url)), archive]);
const T = await import('data:text/javascript;base64,' + core.toString('base64'));
const src = readFileSync(new URL('lod.mjs', import.meta.url), 'utf8');
const {plantDetail} = await import('data:text/javascript,' + encodeURIComponent(src + '\nexport {plantDetail};'));

const lod=plantDetail(T),world=new T.Scene();
const eye=new T.PerspectiveCamera(90,1,.01,2000);
function add(geo,kind,source,params,n=1){
  geo.computeBoundingBox();
  const original=new T.InstancedMesh(geo,new T.MeshStandardMaterial(),n);
  original.userData.kind=kind;
  original.material.userData.nature='metal';
  original.userData.items=Array.from({length:n},(_,i)=>{
    // Off-screen patches still cast shadows. Keep row order for picking.
    const pose=new T.Matrix4().makeTranslation(i===1?0:i*3,0,0);
    original.setMatrixAt(i,pose);
    return {source,row:{params},pose};
  });
  world.add(original);
  lod.install(world,[original]);
  const mesh=world.children.at(-1);
  assert.notEqual(mesh,original);
  assert.equal(mesh.instanceMatrix.count,n);
  return {mesh,original};
}
const grass=new T.BufferGeometry();
const attribute=(data,size)=>new T.Float32BufferAttribute(data,size);
grass.setAttribute('position',attribute([-.1,0,0,.1,0,0,.8,.5,0,.9,.5,0,2,1,0],3));
grass.setAttribute('color',attribute(new Float32Array(15).fill(1),3));
grass.setAttribute('blade',attribute([0,.5,0,0,0,.5,0,0,0,.5,0,.5,0,.5,0,.5,0,.5,0,1],4));
grass.setIndex([0,1,3,0,3,2,2,3,1,2,1,0,2,3,4,4,3,2]);
lod.roots(grass,[[0],[1],[2],[3],[4]],new T.Vector3(),0);
assert.ok(grass.attributes.foldRoot.getX(2)<0);
assert.ok(grass.attributes.foldRoot.getX(3)>0);
const {mesh,original}=add(grass,'meadow','forge/grass@1.1.0',{length:1},18);
const tree=new T.BufferGeometry();
tree.setAttribute('position',attribute(new Float32Array(33),3));
tree.setIndex([0,1,2,3,4,5,3,5,6,7,8,9,7,9,10]);
tree.userData.solidCount=3;
const oak=add(tree,'grove','forge/tree@1.5.0',{height:5}).mesh;
function seek(z){
  eye.position.z=z;
  lod.update(eye,800);
  return [mesh.geometry.drawRange.count,oak.geometry.drawRange.count,
    ...mesh.geometry.attributes.lodFold.array];
}
const near=seek(2);
assert.deepEqual(near.slice(0,4),[Infinity,Infinity,0,0]);
mesh.onBeforeRender();
assert.ok(mesh.count>=2&&mesh.count<18);
mesh.onAfterRender();
assert.equal(mesh.count,18);
assert.equal(grass.index.count,18);
assert.equal(mesh.geometry.index.count,9);
// Attach a grain offset after installing the LOD proxy. Off-screen rows
// move to the back in reverse order. Their saved offsets must move too.
const shift=new T.InstancedBufferAttribute(new Float32Array(18*2),2);
for(let j=0;j<18;j++)shift.setXY(j,j,j+1);
grass.setAttribute('finishShift',shift);
assert.deepEqual(seek(2),near);
assert.notEqual(mesh.geometry.attributes.finishShift,shift);
assert.equal(mesh.geometry.attributes.finishShift.getX(17),mesh.userData.visibleCount);
const mid=seek(10);
assert.ok(mid[2]>0&&mid[2]<1&&mid[3]===0);
oak.onBeforeShadow();
assert.equal(oak.geometry.drawRange.count,3);
oak.onAfterShadow();
assert.equal(oak.geometry.drawRange.count,mid[1]);
const far=seek(200);
assert.deepEqual(mesh.geometry.attributes.finishShift.array,shift.array);
assert.deepEqual(far.slice(0,4),[3,3,1,1]);
assert.deepEqual(seek(10),mid);
assert.deepEqual(seek(2),near);
original.material.wireframe=true;
seek(200);
assert.ok(original.visible&&!mesh.visible);
original.material.wireframe=false;
assert.deepEqual(seek(200),far);
assert.ok(!original.visible&&mesh.visible);
assert.equal(lod.capture(()=>original.visible&&!mesh.visible),true);
assert.ok(!original.visible&&mesh.visible);
assert.throws(()=>lod.capture(()=>{throw Error('probe')}),/probe/);
assert.ok(!original.visible&&mesh.visible);
assert.equal(lod.update(eye,800),false);
eye.fov=2;
eye.updateProjectionMatrix();
assert.equal(seek(200)[0],Infinity);

// Use the viewer's real batching code. Swapping the only slot in the
// scene must not give a prop blade attributes or strip them from grass.
const viewer=readFileSync(new URL('inspect.mjs', import.meta.url),'utf8');
const batches=viewer.split('// <forge:batches>')[1].split('// <forge:light>')[0];
const build=new Function('T','plantDetail','packs','sources','options',`
  const model=false, daylight=false, world=new T.Scene(), matrix=()=>new T.Matrix4();
  const v=(...a)=>new T.Vector3(...a), prototypes=new Map(), buckets=new Map(), materials=new Map(), unresolved=new Map();
  ${readFileSync(new URL('wind.mjs',import.meta.url),'utf8')}
  ${batches}
  return world.children;
`);
const sources={tree:'forge/tree@1.5.0',grass:'forge/grass@1.1.0',prop:'forge/box@1'};
const nodes=Object.keys(sources).map(id=>({id,asset:id,mesh:'shared',material:'paint'}));
const paint={baseColor:[.25,.6,.81],roughness:.45,metallic:.1};
const shared={positions:grass.attributes.position.array,normals:new Float32Array(15),
  colors:grass.attributes.color.array,indices:Array.from(grass.index.array)};
for(const surface of [undefined,'metal','snow']){
  const meshes=build(T,plantDetail,[{nodes,sources,materials:{paint}}],{shared},
    {prints:true,finishes:{paint:surface}});
  assert.equal(meshes.length,5); // Three original pick targets plus two LOD views.
  const [treeView,field,prop]=meshes;
  assert.ok(treeView.geometry.hasAttribute('crownY')&&field.geometry.hasAttribute('blade'));
  assert.ok(!prop.geometry.hasAttribute('blade')&&!prop.geometry.hasAttribute('crownY'));
  assert.equal(prop.customDepthMaterial,undefined);
  assert.equal(new Set(meshes.map(m=>m.material.customProgramCacheKey())).size,3);
  for(const [i,mesh] of meshes.slice(3).entries()){
    assert.ok(mesh.geometry.hasAttribute('lodFold'));
    assert.equal(mesh.material,meshes[i].material);
    assert.equal(mesh.material.userData.nature,surface);
    assert.equal(mesh.material.userData.layered,false);
    assert.equal(mesh.material.roughness,paint.roughness);
    const shader=()=>({uniforms:{},vertexShader:'#include <begin_vertex>\n#include <project_vertex>',
      fragmentShader:'#include <normal_fragment_maps>\n#include <opaque_fragment>'});
    const lit=shader(),depth=shader();
    mesh.material.onBeforeCompile(lit);
    mesh.customDepthMaterial.onBeforeCompile(depth);
    assert.ok(lit.uniforms.windTime&&lit.uniforms.windTime===depth.uniforms.windTime);
    assert.match(lit.vertexShader,/lodFold/);
    assert.doesNotMatch(lit.fragmentShader,/vec3 meadow=|vec3 sunlit=/);
    if(surface==='metal')assert.match(lit.fragmentShader,/choice=5\./);
    if(surface==='snow')assert.match(lit.fragmentShader,/vec3 powder=/);
  }
}
console.log('PASS vegetation LOD, shadows, FOV, wireframe and reversible camera');
