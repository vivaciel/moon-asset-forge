// Real Three.js scene graph, instrument the GPU-only environment capture.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {forgeSkylight} from './skylight.mjs';

const archive=process.argv[2]||process.env.FORGE_THREE||'out/review/three-0.174.0.tgz';
const code=execFileSync('python3',['-B','-c',
  'import sys; sys.path.insert(0,sys.argv[1]); import preview_pack; print(preview_pack.program(preview_pack.Path(sys.argv[2]))[0])',
  fileURLToPath(new URL('.',import.meta.url)),archive]);
let maps=0,captures=0;
const T={...await import('data:text/javascript;base64,'+code.toString('base64')),
  PMREMGenerator:class {
    fromScene(scene,sigma,near,far,{position}){
      assert.equal(scene.environment,null);
      if(position)assert.deepEqual(position.toArray(),[2,3,4]);
      maps++;captures++;
      return {texture:{},dispose(){maps--}};
    }
    dispose(){assert.equal(maps,0)}
  }};
const world=new T.Scene(),gl={shadowMap:{}},camera=new T.PerspectiveCamera();
const dome=new T.Mesh(new T.SphereGeometry(),new T.ShaderMaterial());
const hemi=new T.HemisphereLight(),sun=new T.DirectionalLight();
const center=new T.Vector3(),span=12;
world.add(dome,hemi,sun,sun.target);
world.environment=new T.Texture();
world.fog=new T.FogExp2(0x226688,.1);
dome.position.set(-4,2,3);
function batch(material,count){
  const geo=new T.BoxGeometry();geo.computeBoundingBox();
  const mesh=new T.InstancedMesh(geo,new T.MeshStandardMaterial(),count);
  mesh.userData.items=Array.from({length:count},(_,i)=>({
    row:{material},pose:new T.Matrix4().makeTranslation(count-i,1,0)}));
  world.add(mesh);
  return mesh;
}
const lamps=batch('bulbs',9),panes=batch('windowLight',10);
const renderables=[lamps,panes],src=panes.material.onBeforeCompile;
const fog=world.fog,sky=dome.material,env=world.environment;
const points=()=>world.children.filter(it=>it.isPointLight);
for(const overrides of [{},{lights:[]},{lights:[{position:[6,7,8],intensity:53}],reflectionProbe:[2,3,4]}]){
  const options={...overrides,finishes:{bulbs:'lamp'},shadowFocus:{center:[2,1,3],radius:6}};
  const stage=forgeSkylight(T,{world,gl,camera,dome,sun,hemi,center,span,options,renderables});
  assert.throws(()=>stage.set('constructor'),/lighting/);
  stage.set('day');
  assert.equal(sun.shadow.camera.right,6);
  assert.deepEqual(sun.target.position.toArray(),[2,1,3]);
  assert.equal(gl.shadowMap.needsUpdate,true);
  assert.equal(maps,1);
  assert.deepEqual(points().map(it=>it.position.x),overrides.lights?.map(l=>l.position[0])??[1,2,3,4]);
  assert.ok(points().every(it=>it.intensity===0));
  const shader={vertexShader:'#include <project_vertex>',fragmentShader:'#include <emissivemap_fragment>',uniforms:{}};
  panes.material.onBeforeCompile(shader);
  assert.match(shader.fragmentShader,/room<emissive.r/);
  const level=panes.material.emissive;
  assert.equal(level.r,0);
  stage.set('dusk');
  const dusk=level.r;
  assert.ok(dusk>0&&lamps.material.emissive.r>0);
  stage.set('night');
  assert.equal(level.r,.16);
  assert.ok(dusk<level.r&&level.r<1);
  const lampShader={fragmentShader:'#include <emissivemap_fragment>'};
  lamps.material.onBeforeCompile(lampShader);
  assert.match(lampShader.fragmentShader,/diffuseColor.rgb/);
  assert.ok(points().every(it=>it.intensity===(overrides.lights?53:14)));
  const before=captures;
  stage.set('night');
  assert.equal(captures,before);
  const oldLamp=lamps.material;
  lamps.material=new T.MeshStandardMaterial();
  stage.set('night');
  assert.equal(oldLamp.emissive.r,0);
  assert.ok(lamps.material.emissive.r>0);
  assert.equal(maps,1);
  stage.set(null);
  assert.equal(maps,0);
  assert.equal(world.environment,env);
  assert.equal(world.fog,fog);
  assert.equal(dome.material,sky);
  assert.deepEqual(dome.position.toArray(),[-4,2,3]);
  assert.equal(lamps.material.emissive.r,0);
  assert.equal(panes.material.onBeforeCompile,src);
  assert.equal(points().length,0);
  assert.deepEqual(sun.target.position.toArray(),[0,0,0]);
  assert.equal(sun.shadow.camera.right,5);
  stage.set('dusk');
  stage.dispose();
}
// Local edits on a numerical scene must not upgrade unedited lights. A
// full-scene change reuses the same materials, including the old cache keys.
const options={finishes:{bulbs:'lamp'},windowDensity:.32,lights:[]};
const stage=forgeSkylight(T,{world,gl,camera,dome,sun,hemi,center,span,options,renderables});
function variant(weathering){
  stage.set(null);
  options.weathering=weathering;
  stage.set('dusk');
  assert.equal(panes.material.emissive.r,.32*.31);
  stage.set('night');
  assert.equal(panes.material.emissive.r,.32);
  return renderables.map(({material})=>{
    const shader={vertexShader:'#include <project_vertex>',
      fragmentShader:'#include <emissivemap_fragment>\n#include <opaque_fragment>'};
    material.onBeforeCompile(shader);
    return {key:material.customProgramCacheKey(),...shader};
  });
}
const old=variant(.54);
const modern=variant({age:.4,spots:.35});
assert.match(modern[0].fragmentShader,/nearLamp/);
assert.match(modern[1].fragmentShader,/drape/);
for(let i=0;i<2;i++)assert.notEqual(old[i].key,modern[i].key);
assert.deepEqual(variant({legacy:.54,slots:{stone:{age:.1}}}),old);
assert.deepEqual(variant(undefined),old);
assert.deepEqual(variant({}),modern);
stage.dispose();
console.log('Skylight periods, fixtures, window occupancy, shadows and probe restoration passed.');
