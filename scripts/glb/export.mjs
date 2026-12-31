// Convert one local Forge pack to a self-contained, static glTF 2.0 scene.
// The pack is already pivot-relative. Do not subtract asset anchors again.
import { readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { dirname, resolve, relative, sep } from 'node:path';
import { parseArgs } from 'node:util';
import { forgeSurfaces, makeSurfaceMaps } from '../inspector/pbr.mjs';
import { validateWeathering, resolveWeathering, finishKey, finishWarnings, wrapTurns, finishOffset, finishPath, finishGroups,
  validateFinishPaths, validateFacadeVariation } from '../inspector/finish_options.mjs';
import { binary } from './binary.mjs';

const read=path=>JSON.parse(readFileSync(path,'utf8'));
const linear=c=>c<=.04045?c/12.92:((c+.055)/1.055)**2.4;
const srgb=c=>c<=.0031308?12.92*c:1.055*c**(1/2.4)-.055;
const unit=c=>Number.isFinite(c)&&c>=0&&c<=1;
const vector=(a,n)=>Array.isArray(a)&&a.length===n&&a.every(x=>Number.isFinite(x)&&Number.isFinite(Math.fround(x)));
const check=(ok,message)=>{ if(!ok) throw Error(message); };
const cross=([x,y,z],[a,b,c])=>[y*c-z*b,z*a-x*c,x*b-y*a];
const triple=(a,i)=>[a[3*i],a[3*i+1],a[3*i+2]];

// Split a smooth vertex only where adjacent faces use different projections.
// +X -> (-Z,Y), +Y -> (X,-Z), +Z -> (X,Y). Negative faces reverse U.
function project({positions:p,normals:n,colors:c,indices:ix},surface,turns) {
  const {meters,bays}=surface;
  const seen=new Map(), positions=[], normals=[], colors=[], indices=[], uv=[], tangents=[];
  for(let i=0;i<ix.length;i+=3) {
    const origin=triple(p,ix[i]);
    const edge=j=>triple(p,ix[i+j]).map((v,k)=>v-origin[k]);
    const face=cross(edge(1),edge(2)), magnitude=face.map(Math.abs);
    const axis=magnitude[1]>=Math.max(magnitude[0],magnitude[2])?1:magnitude[0]>=magnitude[2]?0:2;
    check(magnitude[axis]>0,'退化的三角形，无法投影');
    const sign=Math.sign(face[axis]);
    const wrap=turns&&Math.hypot(face[0],face[2])>1e-5*magnitude[1];
    const V=!wrap&&axis===1?[0,0,-1]:[0,1,0];
    const start=wrap?-Math.atan2(origin[2],origin[0])/(2*Math.PI):0;
    for(let j=0;j<3;j++) {
      const old=ix[i+j];
      const turn=wrap?-Math.atan2(p[3*old+2],p[3*old])/(2*Math.PI):0;
      const branch=Math.round(start-turn);
      const key=wrap?old+'/'+branch:6*old+2*axis+(sign<0?1:0);
      if(!seen.has(key)) {
        seen.set(key,positions.length/3);
        const P=triple(p,old), N=triple(n,old);
        positions.push(...P);
        normals.push(...N);
        colors.push(...triple(c,old));
        // The facade covers vertical walls. Horizontal caps sample a
        // single opaque trim texel with no windows.
        if(wrap)uv.push((turn+branch)*turns,P[1]/meters);
        else if(bays&&axis===1)uv.push(.5/256,.5/256);
        else uv.push(sign*(axis===0?-P[2]:P[0])/meters,(axis===1?-P[2]:P[1])/meters);
        // Increasing U lies on a line of constant V in the tangent plane.
        let t=cross(V,N);
        if(Math.hypot(...t)<1e-8) t=cross([1,0,0],N);
        const norm=Math.hypot(...t);
        tangents.push(...t.map(x=>x/norm),1);
      }
      indices.push(seen.get(key));
    }
  }
  return {positions,normals,colors,indices,uv,tangents};
}

function geometry(file,key,surface,turns) {
  const raw=read(file);
  const {positions:p,normals:n,colors:c,indices:ix}=raw;
  check(p?.length>0&&p.length%3===0&&vector(p,p.length)&&vector(n,p.length)&&
    vector(c,p.length)&&c.every(unit)&&Array.isArray(ix)&&ix.length>0&&ix.length%3===0&&
    ix.every(v=>Number.isInteger(v)&&v>=0&&3*v<p.length),key+' 网格数据无效');
  for(let i=0;i<n.length;i+=3)
    check(Math.abs(Math.hypot(n[i],n[i+1],n[i+2])-1)<1e-5,key+' 法线未归一化');
  return surface?project(raw,surface,turns):raw;
}

// glTF multiplies all vertex colours by the base texture. Bake a uniform
// paint colour into the covered area only, preserving the bare substrate.
const isPaint=id=>id==='chippedPaint'||id==='paintedMetal';
function paintTexture(source,tint) {
  const pixels=source.slice();
  for(let i=0;i<pixels.length;i+=4) {
    const coverage=source[i+3]/255;
    for(let j=0;j<3;j++)
      pixels[i+j]=Math.round(255*srgb(linear(source[i+j]/255)*(1+coverage*(tint[j]-1))));
    pixels[i+3]=255;
  }
  return pixels;
}

function assemble(path,views) {
  const root=dirname(realpathSync(path)), pack=read(path);
  check(views&&typeof views==='object'&&!Array.isArray(views),'views 应为对象');
  validateWeathering(views.weathering);
  validateFinishPaths(views.finishPaths,forgeSurfaces);
  validateFacadeVariation(views.facadeVariation);
  const finishes=views.finishes===undefined?{}:views.finishes;
  check(pack.packVersion===1&&pack.unit==='m'&&pack.rotation==='XYZW'&&
    pack.up==='+Y'&&pack.handedness==='right'&&pack.forward==='-Z','需要 Forge v1 米制右手 +Y 网格包');
  check(finishes&&typeof finishes==='object'&&!Array.isArray(finishes)&&
    Object.values(finishes).every(s=>typeof s==='string'&&s.length),'finishes 应为材质名到表面名的映射');
  const scene={asset:{version:'2.0',generator:'MoonAssetForge'},scene:0,scenes:[{nodes:[]}],
    nodes:[],meshes:[],materials:[]};
  const bin=binary(scene);
  const warnings=new Set(), textures=new Map(), mats=new Map(), meshes=new Map(), primitives=new Map();
  const paintColors=new Set();
  if(views.lighting)warnings.add('静态 GLB 只保留模型和材质，请在目标引擎中设置光照');
  if(views.facadeVariation>0)warnings.add('facadeVariation 只在实时预览中生效，静态 GLB 使用原始立面贴图');

  // A saved view can cover many zones. Only apply edits the preview
  // permits on this pack, without retaining its whole instance list.
  const eligible=new Set();
  if(views.finishPaths||views.weathering?.paths){
    for(const {paths} of finishGroups([pack],finishes,forgeSurfaces))
      for(const path of paths)eligible.add(path);
  }
  for(const note of finishWarnings([pack],views,eligible))warnings.add(note);

  // Different slots can share the same resolved surface. Embed each map
  // once and release the raw pixels unless a later paint tint needs them.
  function mapsFor(id,wear) {
    const name=typeof wear==='number'?id:id+'-'+wear.age+'-'+wear.spots+
      (forgeSurfaces[id].detail&&wear.detail?'-d'+wear.detail:'')+
      (forgeSurfaces[id].gloss&&wear.gloss?'-g'+wear.gloss:'');
    const mapKey=id+'/'+finishKey(id,wear,true);
    if(!textures.has(mapKey)) {
      const {color,normal,orm}=makeSurfaceMaps(id,256,wear);
      const tex={normal:bin.texture(name+'-normal',normal),orm:bin.texture(name+'-orm',orm)};
      if(isPaint(id)) {
        tex.color=color;
        tex.tints=new Map();
      } else tex.base=bin.texture(name+'-color',color);
      textures.set(mapKey,tex);
    }
    return textures.get(mapKey);
  }

  function material(slot,id,solid,wear) {
    const info=pack.materials[slot];
    check(Object.hasOwn(pack.materials,slot)&&vector(info.baseColor,3)&&info.baseColor.every(unit)&&
      unit(info.roughness)&&unit(info.metallic),'材质无效 '+slot);
    const factor=info.baseColor.map(linear);
    let tint;
    if(isPaint(id)) {
      if(solid) {
        const rgb=solid.map((c,k)=>linear(c)*factor[k]);
        if(paintColors.size<16||paintColors.has(rgb.join())) tint=rgb;
      }
      if(!tint) warnings.add(slot+' 多色顶点或超过 16 种漆色，裸露处也随底色着色');
    }
    const key=JSON.stringify([slot,id,tint,id==='lightStrip'?solid:null,id&&finishKey(id,wear)]);
    if(mats.has(key))return mats.get(key);
    const pbr={baseColorFactor:[...(tint?[1,1,1]:factor),1],roughnessFactor:info.roughness,metallicFactor:info.metallic};
    const entry={name:slot,pbrMetallicRoughness:pbr};
    if(id) {
      const tex=mapsFor(id,wear);
      if(tint) {
        const color=tint.join();
        paintColors.add(color);
        if(!tex.tints.has(color))tex.tints.set(color,bin.texture(slot+'-paint',paintTexture(tex.color,tint)));
        pbr.baseColorTexture=tex.tints.get(color);
      } else {
        tex.base??=bin.texture(id+'-color',paintTexture(tex.color,[1,1,1]));
        pbr.baseColorTexture=tex.base;
      }
      pbr.metallicFactor=pbr.roughnessFactor=1;
      pbr.metallicRoughnessTexture=entry.occlusionTexture=tex.orm;
      entry.normalTexture=tex.normal;
      entry.extras={forgeSurface:id};
      if(id==='fabric'&&wear.transmission>0){
        // glTF core does not model thin-sheet scattering. Keep the value
        // for custom importers and provide a double-sided alpha fallback.
        entry.extras.clothTransmission=wear.transmission;
        entry.alphaMode='BLEND';
        entry.doubleSided=true;
        pbr.baseColorFactor[3]=1-.55*wear.transmission;
        warnings.add('织物透光在 GLB 以双面透明近似，逆光散射需在目标引擎中设置');
      }
      if(id==='clearGlass'){
        entry.alphaMode='BLEND';
        pbr.baseColorFactor[3]=1-.935*(wear.transmission??forgeSurfaces.clearGlass.transmission);
      }
      if(id==='lightStrip'){
        const power=wear.power??forgeSurfaces.lightStrip.power;
        entry.emissiveFactor=(solid??[1,1,1]).map((c,i)=>linear(c)*factor[i]*power);
        warnings.add('室内灯带保留自发光，内饰的局部照明请在目标引擎中设置');
      }
    }
    const result={index:scene.materials.push(entry)-1,baked:!!tint};
    mats.set(key,result);
    return result;
  }

  // glTF stores UVs per primitive. Only the UV accessor varies for each
  // phase. All other attributes, indices and materials remain shared.
  function coordsFor(uv) {
    const variants=new Map();
    return offset=>{
      const key=offset.join();
      if(!variants.has(key)) {
        const values=offset[0]||offset[1]?uv.map((x,i)=>x+offset[i%2]):uv;
        variants.set(key,bin.accessor(values,2));
      }
      return variants.get(key);
    };
  }

  const sources=new Map((pack.assets??[]).map(a=>[a.id,a.source]));
  function mesh({id:instanceKey,mesh:name,material:slot,asset,params}) {
    const path=finishPath(pack.zone?.id,instanceKey);
    const local=eligible.has(path)?path:undefined;
    const override=local&&Object.hasOwn(views.finishPaths??{},local)?views.finishPaths[local]:undefined;
    const finish=override??(Object.hasOwn(finishes,slot)?finishes[slot]:
      (Object.hasOwn(forgeSurfaces,slot)||slot==='lamp'||slot==='windowLight'?slot:'base'));
    const id=Object.hasOwn(forgeSurfaces,finish)?finish:null;
    if(!id&&finish!=='base')warnings.add(slot+' 的 '+finish+' 不含在静态 GLB 中，保留原材质');
    const wear=id?resolveWeathering(views.weathering,slot,local):0;
    const offset=typeof wear==='number'?[0,0]:finishOffset(id,instanceKey);
    const turns=wrapTurns(id,sources.get(asset),params);
    const key=JSON.stringify([name,slot,id,offset,id&&finishKey(id,wear),turns]);
    if(meshes.has(key))return meshes.get(key);
    const surface=id?forgeSurfaces[id]:null, geoKey=JSON.stringify([name,surface?.meters,turns]);
    if(!primitives.has(geoKey)) {
      check(Object.hasOwn(pack.meshes,name),'缺少网格 '+name);
      const file=realpathSync(resolve(root,pack.meshes[name]));
      check(file.endsWith('.json')&&relative(root,file).split(sep)[0]!=='..','网格越界 '+name);
      const {positions,normals,indices,colors,uv,tangents}=geometry(file,name,surface,turns);
      const attrs={POSITION:bin.accessor(positions,3,true),NORMAL:bin.accessor(normals,3)};
      const coords=uv&&typeof views.weathering==='object'?coordsFor(uv):null;
      if(uv) {
        attrs.TEXCOORD_0=coords?coords(offset):bin.accessor(uv,2);
        attrs.TANGENT=bin.accessor(tangents,4);
      }
      const solid=colors.every((v,i)=>v===colors[i%3])?colors.slice(0,3):null;
      primitives.set(geoKey,{attrs,indices:bin.accessor(indices,1),colors,solid,coords});
    }
    const geo=primitives.get(geoKey), mat=material(slot,id,geo.solid,wear);
    const attributes={...geo.attrs};
    if(geo.coords)attributes.TEXCOORD_0=geo.coords(offset);
    if(!mat.baked) {
      geo.color??=bin.accessor(geo.colors.map(linear),3);
      attributes.COLOR_0=geo.color;
    }
    const primitive={attributes,indices:geo.indices,material:mat.index};
    const index=scene.meshes.push({name,primitives:[primitive]})-1;
    meshes.set(key,index);
    return index;
  }

  const byID=new Map(), roots=scene.scenes[0].nodes;
  function add(row) {
    const {id,position,rotation,scale,asset,seed}=row;
    check(typeof id==='string'&&id&&vector(position,3)&&vector(rotation,4)&&Math.abs(Math.hypot(...rotation)-1)<1e-5&&
      vector(scale,3)&&scale.every(v=>v>0),id+' 变换无效');
    const node={name:id,translation:position,rotation,scale,extras:{asset,seed}};
    if(row.external)throw Error(id+' 引用了外部资源 '+row.external+'，请先绑定本地网格');
    if(row.mesh)node.mesh=mesh(row);
    return scene.nodes.push(node)-1;
  }
  if(pack.zone)roots.push(add(pack.zone));
  for(const row of pack.instances) {
    check(!byID.has(row.id),'重复实例 '+row.id);
    byID.set(row.id,add(row));
  }
  for(const row of pack.instances) {
    const parent=row.parent==null?(pack.zone?roots[0]:undefined):byID.get(row.parent);
    if(row.parent==null&&!pack.zone)roots.push(byID.get(row.id));
    else {
      check(parent!==undefined,'找不到父级 '+row.parent);
      (scene.nodes[parent].children??=[]).push(byID.get(row.id));
    }
  }
  let count=0;
  const pending=[...roots];
  while(pending.length) {
    const node=scene.nodes[pending.pop()];
    count++;
    if(node.children)for(const child of node.children)pending.push(child);
  }
  check(count===scene.nodes.length,'实例存在循环引用');
  check(meshes.size,'没有可导出的网格');
  return {bytes:bin.encode(),nodes:count,meshes:meshes.size,materials:mats.size,
    textures:scene.textures?.length||0,warnings:[...warnings]};
}

try {
  const {positionals,values}=parseArgs({allowPositionals:true,
    options:{views:{type:'string'},output:{short:'o',type:'string'}}});
  check(positionals.length===1&&values.output?.endsWith('.glb'),
    'node scripts/glb/export.mjs pack.json [--views views.json] -o 新文件.glb');
  const {bytes,...report}=assemble(positionals[0],values.views?read(values.views):{});
  writeFileSync(values.output,bytes,{flag:'wx'});
  console.log(JSON.stringify({file:values.output,bytes:bytes.length,...report}));
} catch(error) {
  console.error(error.message);
  process.exitCode=1;
}
