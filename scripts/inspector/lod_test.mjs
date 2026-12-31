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
  original.material.userData.nature=kind;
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
const mid=seek(10);
assert.ok(mid[2]>0&&mid[2]<1&&mid[3]===0);
oak.onBeforeShadow();
assert.equal(oak.geometry.drawRange.count,3);
oak.onAfterShadow();
assert.equal(oak.geometry.drawRange.count,mid[1]);
const far=seek(200);
assert.deepEqual(far.slice(0,4),[3,3,1,1]);
assert.deepEqual(seek(10),mid);
assert.deepEqual(seek(2),near);
original.material.wireframe=true;
seek(200);
assert.ok(original.visible&&!mesh.visible);
original.material.wireframe=false;
assert.deepEqual(seek(200),far);
assert.ok(!original.visible&&mesh.visible);
assert.equal(lod.update(eye,800),false);
eye.fov=2;
eye.updateProjectionMatrix();
assert.equal(seek(200)[0],Infinity);
console.log('PASS vegetation LOD, shadows, FOV, wireframe and reversible camera');
