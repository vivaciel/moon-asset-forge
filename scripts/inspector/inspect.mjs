const id = name => document.getElementById(name);
addEventListener('unhandledrejection',e=>{
  id('count').textContent='加载失败，请使用支持 WebGL 2 的本地浏览器';
  id('missing').textContent=e.reason?.message||String(e.reason);
});
const [packs, sources, options, [core, rendererModule, orbitModule]] = JSON.parse(id('data').textContent);
/* PRINT LOOK */
const model=options.model===true;
id('data').remove();
// <forge:init>
const daylight=options.sky==='daylight';
const moduleURL = code => URL.createObjectURL(new Blob([code], {type:'text/javascript'}));
const threeURL = moduleURL(rendererModule.replaceAll('./three.core.min.js', moduleURL(core)));
const T = await import(threeURL);
const {OrbitControls} = await import(moduleURL(orbitModule.replace("'three'", JSON.stringify(threeURL))));
const v = (x,y,z) => new T.Vector3(x,y,z);
const world = new T.Scene();
const camera = new T.PerspectiveCamera(43,1,.06,200);
const gl = new T.WebGLRenderer({antialias:true, powerPreference:'high-performance', preserveDrawingBuffer:false});
gl.setPixelRatio(Math.min(1.6,devicePixelRatio));
gl.shadowMap.enabled = true;
gl.shadowMap.type = T.PCFSoftShadowMap;
gl.shadowMap.autoUpdate = false;
gl.info.autoReset = false;
document.body.prepend(gl.domElement);
const orbit = new OrbitControls(camera,gl.domElement);
orbit.maxPolarAngle = model ? Math.PI : Math.PI*.505;
orbit.zoomToCursor = true;
orbit.screenSpacePanning = true;
const matrix = row => new T.Matrix4().compose(v(...row.position),new T.Quaternion(...row.rotation),v(...row.scale));
// </forge:init>
const prototypes = new Map(), buckets = new Map(), materials = new Map(), unresolved = new Map();
// <forge:batches>
const tieredTree='forge/tree@1.5.0';
const nature=new Map([['forge/tree@1.2.0','canopy'],['forge/tree@1.3.0','foliage'],
  ['forge/tree@1.4.0','grove'],[tieredTree,'grove'],
  ['forge/grass@1.1.0','meadow'],
  ['forge/rock@1','rock']]);
if(daylight) nature.set('forge/terrain@1','ground');
const tweaks=[
  ['wood','树干明暗',.5,1.8],['rim','叶缘疏密',0,1.5],
  ['sunspots','树下透光',0,1.45],['grassLight','草地光影',0,1.1]
];
const tuning={};
for(const [key,,min,max] of tweaks){
  const value=options.vegetation?.[key];
  tuning[key]={value:Number.isFinite(value)?T.MathUtils.clamp(value,min,max):1};
}
const bounds = new T.Box3();
let n = 0, drawn = 0;
for(const pack of packs){
  const transforms = new Map();
  const base = pack.zone ? matrix(pack.zone) : new T.Matrix4();
  const nodes = new Map(pack.nodes.map(row=>[row.id,row]));
  function locate(row,depth=0){
    if(!row || depth>64) throw Error('无效的父子层级');
    if(!transforms.has(row.id)){
      const parent = row.parent ? locate(nodes.get(row.parent),depth+1) : base;
      transforms.set(row.id, new T.Matrix4().multiplyMatrices(parent,matrix(row)));
    }
    return transforms.get(row.id);
  }
  for(const row of pack.nodes){
    n++;
    const pose=locate(row);
    if(row.external){
      const k=row.external+'@'+row.version;
      unresolved.set(k,(unresolved.get(k)||0)+1);
    }
    if(!row.mesh)continue;
    const zone=pack.zone?.id;
    const info=pack.materials[row.material];
    if(!info) throw Error('材质缺失 '+row.material);
    const source=pack.sources?.[row.asset];
    const kind=options.finishes?.[row.material] ??
      (row.material==='default' ? nature.get(source) : undefined);
    const staggered=kind==='grove'&&source===tieredTree;
    const matKey=JSON.stringify([row.material,info,kind,staggered]);
    const key=row.mesh+'|'+matKey+(row.protectInk?'|keep':'');
    if(!buckets.has(key))buckets.set(key,{matKey,info,kind,staggered,rows:[]});
    buckets.get(key).rows.push({pose,row,zone});
    drawn++;
  }
}
const fieldLight=[...buckets.values()].some(b=>b.kind==='meadow');
const srgb = ([r,g,b])=>new T.Color().setRGB(r,g,b,T.SRGBColorSpace);
// Find connected surfaces after welding the pack's split normals. For the
// 1.3–1.5 trees, side branches have <=36 positions, a leaf pair has 6,
// each crown has >=42. The one larger stem reaches the root. Shape and
// colour are independent, so the same pass works for autumn and stylised trees.
function surfaces(joins,indices,height){
  const parent=Int32Array.from({length:height.count},(_,i)=>i);
  function root(i){
    while(parent[i]!==i){parent[i]=parent[parent[i]];i=parent[i]}
    return i;
  }
  for(const ids of joins.values())for(const i of ids)parent[i]=ids[0];
  for(let i=0;i<indices.length;i+=3){
    const a=root(indices[i]);
    parent[root(indices[i+1])]=a;
    parent[root(indices[i+2])]=a;
  }
  const groups=new Map();
  for(const ids of joins.values()){
    const key=root(ids[0]);
    if(!groups.has(key))groups.set(key,[]);
    groups.get(key).push(ids);
  }
  return groups.values();
}
// Derive the root and height from each actual two-sided strip. Whole blades
// share one shadow sample, including those in scaled or rotated patches.
function grassRoots(m,groups){
  const pos=m.attributes.position;
  const base=new T.BufferAttribute(new Float32Array(pos.count*4),4);
  for(const group of groups){
    const box=new T.Box3(),foot=v(),sample=v();
    for(const [i] of group)box.expandByPoint(sample.fromBufferAttribute(pos,i));
    let count=0;
    for(const [i] of group)if(pos.getY(i)===box.min.y){
      foot.add(sample.fromBufferAttribute(pos,i));count++;
    }
    foot.multiplyScalar(1/count);
    const length=box.max.y-box.min.y;
    for(const ids of group)for(const j of ids)
      base.setXYZW(j,foot.x,foot.y+length*.49,foot.z,(pos.getY(j)-foot.y)/Math.max(.000001,length));
  }
  m.setAttribute('blade',base);
}
function crownAnchors(groups,height,xyz,masses,staggered){
  const anchors=[],pt=v();
  for(const group of groups){
    // Low boughs carry foliage below the old height cutoff. Only the
    // stem touches the ground. Keep the earlier trees' gradual transition.
    const mass=group.length>=42&&!group.some(([i])=>height.getX(i)<(staggered ? .001 : .25));
    if(mass){
      const box=new T.Box3();
      for(const [i] of group){
        anchors.push(i);
        if(masses)box.expandByPoint(pt.fromBufferAttribute(xyz,i));
      }
      if(masses)masses.push({center:box.getCenter(v()),size:box.getSize(v()).multiplyScalar(.5)});
    }
    if(!mass&&group.length!==6){
      for(const ids of group)for(const j of ids)height.setX(j,0);
    }else if(staggered){
      for(const ids of group)for(const j of ids)height.setX(j,1);
    }
  }
  return anchors;
}
// At the meeting of two crowns, blend their directions using the actual
// mesh extents. An isolated lobe keeps its own local folds.
function blendCrowns(m,joins,masses){
  const {position,normal,crownY}=m.attributes;
  const p=v(),n=v(),axis=v(),d=v();
  for(const ids of joins.values()){
    const i=ids[0];
    if(!crownY.getX(i))continue;
    p.fromBufferAttribute(position,i);
    n.fromBufferAttribute(normal,i);
    axis.set(0,0,0);
    let total=0,peak=0;
    for(const {center,size} of masses){
      d.subVectors(p,center).divide(size);
      const w=Math.max(0,1.85-d.lengthSq())**2;
      if(!w)continue;
      peak=Math.max(w,peak);
      total+=w;
      axis.addScaledVector(d.divide(size).normalize(),w);
    }
    if(axis.lengthSq()<1e-8)continue;
    const seam=Math.min(1,3.6*(total-peak)/total);
    n.lerp(axis.normalize(),.12+.72*seam).normalize();
    for(const j of ids)normal.setXYZ(j,n.x,n.y,n.z);
  }
}
// Little edge strokes follow the smooth canopy vertices. All four corners
// start at their anchor, so picking and shadow maps still use the real tree.
function leafEdges(mesh,anchors){
  const parts=mesh.attributes;
  const start=parts.position.count;
  const radius=Math.min(...mesh.boundingBox.getSize(v()).toArray())*.046;
  const corners=new Float32Array((start+4*anchors.length)*3);
  const faces=Array.from(mesh.index.array);
  for(const [key,attr] of Object.entries(parts)){
    const width=attr.itemSize;
    const data=new Float32Array((start+4*anchors.length)*width);
    data.set(attr.array);
    let offset=start*width;
    for(const id of anchors){
      for(let i=0;i<4;i++){
        data.set(attr.array.subarray(id*width,(id+1)*width),offset);
        offset+=width;
      }
    }
    mesh.setAttribute(key,new T.BufferAttribute(data,width));
  }
  for(let i=0;i<anchors.length;i++){
    const j=start+4*i;
    corners.set([-1,-1,radius,1,-1,radius,1,1,radius,-1,1,radius],3*j);
    faces.push(j,j+1,j+2,j,j+2,j+3);
  }
  mesh.userData.solidCount=mesh.index.count;
  mesh.setIndex(faces);
  mesh.setAttribute('brush',new T.BufferAttribute(corners,3));
}
function geometry(key,kind,staggered){
  const variant=staggered ? tieredTree+'/'+key :
    ['ground','canopy','foliage','grove','meadow','rock'].includes(kind) ? kind+'/'+key : key;
  if(prototypes.has(variant))return prototypes.get(variant);
  const {positions,normals,colors,indices}=sources[key];
  const m = new T.BufferGeometry();
  m.setAttribute('position',new T.Float32BufferAttribute(positions,3));
  m.setAttribute('normal',new T.Float32BufferAttribute(normals,3));
  const rgb = new T.Float32BufferAttribute(colors,3);
  const color = new T.Color();
  for(let i=0;i<rgb.count;i++){
    color.fromBufferAttribute(rgb,i).convertSRGBToLinear();
    rgb.setXYZ(i,color.r,color.g,color.b);
  }
  m.computeBoundingBox();
  // Flat-shaded pack triangles duplicate shared corners. Rejoin their
  // normals for the leafy masses, and blend colour at turf/path boundaries.
  let anchors;
  if(variant!==key){
    const joins=new Map(), xyz=m.attributes.position;
    const grove=kind==='grove',leaves=grove||kind==='canopy'||kind==='foliage', stone=kind==='rock';
    const height=new T.BufferAttribute(new Float32Array(xyz.count),1);
    for(let i=0;i<xyz.count;i++){
      height.setX(i,xyz.getY(i)/Math.max(.0001,m.boundingBox.max.y));
      if(kind==='canopy' && height.getX(i)<.36)continue;
      const at=xyz.getX(i)+','+xyz.getY(i)+','+xyz.getZ(i);
      if(!joins.has(at))joins.set(at,[]);
      joins.get(at).push(i);
    }
    const masses=grove?[]:null;
    if(kind==='foliage'||grove)anchors=crownAnchors(surfaces(joins,indices,height),height,xyz,masses,staggered);
    if(kind==='meadow')grassRoots(m,surfaces(joins,indices,height));
    const avg=v(),temp=v(),values=leaves||stone?m.attributes.normal:rgb;
    if(kind!=='meadow')for(const ids of joins.values()){
      if(kind==='foliage'&&height.getX(ids[0])===0)continue;
      if(ids.length<2)continue;
      avg.set(0,0,0);
      for(const i of ids)avg.add(temp.fromBufferAttribute(values,i));
      if(leaves||stone)avg.normalize();else avg.multiplyScalar(1/ids.length);
      for(const i of ids){
        const dir=stone ? temp.fromBufferAttribute(values,i).lerp(avg,.56).normalize() : avg;
        values.setXYZ(i,dir.x,dir.y,dir.z);
      }
    }
    if(leaves)m.setAttribute('crownY',height);
    if(grove)blendCrowns(m,joins,masses);
  }
  m.setAttribute('color',rgb);
  m.setIndex(indices);
  if(anchors)leafEdges(m,anchors);
  prototypes.set(variant,m);
  return m;
}
const noise2=`
      float rand2(vec2 uv){
        vec3 p=fract(vec3(uv.xyx)*vec3(.1031,.103,.0973));
        p+=dot(p,p.yzx+33.33);
        return fract((p.x+p.y)*p.z);
      }
      float n2(vec2 uv){
        vec2 i=floor(uv),f=fract(uv);
        f=f*f*(3.-2.*f);
        return mix(mix(rand2(i),rand2(i+vec2(1,0)),f.x),
                   mix(rand2(i+vec2(0,1)),rand2(i+vec2(1)),f.x),f.y);
      }
`;
// Optional material finishes. The caller selects by material key, not asset or scene.
function finish(material, kind){
  const grove=kind==='grove';
  const effects={
    grove:`float rise=smoothstep(.30,.42,localY);
        normal=normalize(mix(normal,viewMatrix[1].xyz,.20*rise));
        float bark=n3(p*vec3(11.,1.4,11.)+.38*fibers);
        bark=.24+.52*smoothstep(.24,.76,bark);
        diffuseColor.rgb*=mix(vec3(.87+.42*bark,1.02+.44*bark,1.1+.45*bark)*wood,vec3(1.),rise);`,
    meadow:`normal=normalize(mix(normal,viewMatrix[1].xyz,.95));
        vec2 field=p.xz*vec2(.60,1.1);
        float wind=n2(field+.32*n2(field*2.3));
        float wake=smoothstep(.32,.78,wind);
        diffuseColor.rgb*=mix(vec3(.72,.94,1.25),vec3(1.26,1.09,1.3),wake);`,
    foliage:`float rise=smoothstep(.36,.49,localY);
        normal=normalize(mix(normal,viewMatrix[1].xyz,.22*rise));
        float mark=n2(vec2((p.x+.57*p.z)*15.,p.y*2.7)+.35*fibers);
        diffuseColor.rgb*=mix(.91+.22*mark,1.,rise);`,
    canopy:`float stripe=n2(vec2((p.x+p.z*.62)*26.,p.y*2.9)+fibers*.89);
        vec3 q=vec3(p.x-.28*p.y,p.y+.32*p.x,p.z+.25*p.y);
        float leaf=n3(q*vec3(29.,46.,32.)+fibers*.68);
        float tuft=n3(p*9.+.46*leaf);
        float fleck=smoothstep(.43,.55,.47*leaf+.28*tuft+.25*fibers);
        float blade=smoothstep(.36,.49,localY);
        float edge=1.-abs(dot(normal,normalize(vViewPosition)));
        if(blade>.5 && .61*leaf+.39*grain<.26*edge+.085)discard;
        vec3 mottled=mix(vec3(.57,.76,.86),vec3(1.46,1.28,1.14),fleck);
        mottled+=vec3(.58,.46,.27)*step(.65,leaf)*smoothstep(.38,.65,tuft);
        diffuseColor.rgb*=mix(vec3(.65+.74*stripe+.11*fibers),mottled,blade);
        normal=normalize(mix(normal,viewMatrix[1].xyz,.27*blade));`,
    grass:`normal=normalize(mix(normal,viewMatrix[1].xyz,.77));
        diffuseColor.rgb*=vec3(.88+.17*fibers,1.,1.16);`,
    rock:`float bed=p.y+.14*p.x-.08*p.z+.09*n3(p*2.4)+.024*n3(p*8.);
        float strata=.5+.5*sin(47.*bed);
        float chips=step(.66,n3(p*38.))*step(.47,strata);
        float moss=smoothstep(.02,.09,diffuseColor.g-diffuseColor.r);
        diffuseColor.rgb*=.82+.16*fibers+.16*grain+.08*strata
            -.17*step(.96,strata)+.16*chips+moss*(n3(p*19.)-.57)*.59;`,
    ground:`float pigment=n2(p.xz*2.+grain*.31);
        float tile=n2(p.xz*vec2(8.,23.)+pigment);
        float stroke=step(.56,tile+.16*(grain-.5));
        diffuseColor.rgb*=mix(vec3(.61,.79,.89),vec3(1.12,1.06,1.05),pigment)+.13*stroke+.08*(grain-.5);
        diffuseColor.rgb+=vec3(.105,.092,.057)*step(.77,tile)*step(.5,grain);`,
    glaze:'diffuseColor.rgb *= .92+.11*fibers; roughnessFactor=.36;',
    wood:'float vein=sin(85.*p.y+39.*p.x+3.5*fibers+3.*n2(p.xz*2.)); diffuseColor.rgb*=.87+.19*fibers+.065*vein;',
    leaf:'diffuseColor.rgb*=.83+.23*fibers+.11*step(.48,n2(p.xy*10.+p.z));',
    plaster:'diffuseColor.rgb*=.94+.08*fibers+.04*grain;',
    slate:'diffuseColor.rgb*=.85+.18*grain+.13*fibers;',
    water:`float swell=n2(p.xz*vec2(2.,7.)+3.*n2(p.xz*1.3));
        float wave=n2(p.xz*vec2(2.9,19.)+swell);
        float glint=smoothstep(.69,.78,wave)*smoothstep(.48,.75,swell);
        diffuseColor.rgb*=mix(vec3(.63,.78,.86),vec3(1.65,1.14,1.14),swell);
        diffuseColor.rgb+=vec3(.34,.5,.46)*glint;
        diffuseColor.rgb+=vec3(.015,.08,.1)*pow(1.-max(0.,dot(normalize(vViewPosition),normal)),3.);`
  };
  if(!Object.hasOwn(effects,kind))return;
  material.customProgramCacheKey=()=>kind;
  material.onBeforeCompile=shader=>{
    Object.assign(shader.uniforms,tuning);
    const y=grove||kind==='canopy'||kind==='foliage'?'crownY':kind==='meadow'?'blade.w':'position.y';
    shader.vertexShader=(y==='crownY'?'attribute float crownY;':'')+'varying vec3 atScene; varying float localY;\n'+shader.vertexShader.replace(
      '#include <project_vertex>',
      '#include <project_vertex>\nlocalY='+y+'; atScene=(modelMatrix*instanceMatrix*vec4(transformed,1.)).xyz;');
    if(kind==='meadow'){
      shader.vertexShader='attribute vec4 blade;\n'+shader.vertexShader.replace('#include <shadowmap_vertex>',`
        #if defined( USE_SHADOWMAP )
          worldPosition=modelMatrix*instanceMatrix*vec4(blade.xyz,1.);
        #endif
        #include <shadowmap_vertex>
      `);
    }
    shader.fragmentShader=`
      uniform float wood,grassLight;
      varying vec3 atScene; varying float localY;
      ${noise2}
      float n3(vec3 p){
        vec2 uv=p.xy+floor(p.z)*vec2(31.,17.);
        return mix(n2(uv),n2(uv+vec2(31.,17.)),smoothstep(0.,1.,fract(p.z)));
      }
    `+shader.fragmentShader.replace('#include <normal_fragment_maps>',`
      #include <normal_fragment_maps>
      {
        vec3 p=atScene;
        vec2 uv2=vec2(p.x+.72*p.z,p.y+.58*p.z);
        float grain=n2(uv2*107.);
        float fibers=.64*n2(uv2*6.)+.36*n2(uv2*32.);
        ${effects[kind]}
        ${kind==='meadow'||kind==='ground'&&fieldLight?`
        // Soft cloud light crosses blades and the soil in world space.
        vec2 cloudUV=mat2(.28,.12,-.09,.41)*p.xz;
        float cloud=n2(cloudUV+vec2(6.64,13.52))+.33*n2(cloudUV*2.3+4.7);
        float sun=smoothstep(.40,.84,cloud);
        vec3 cover=mix(vec3(.23,.45,.80),vec3(1.03,1.04,1.03),sun);
        diffuseColor.rgb*=mix(vec3(1.),cover,grassLight);
        `:''}
      }
    `);
    if(kind==='meadow'){
      // Reuse the crown's print mask so every blade does not get a black border.
      shader.fragmentShader='#define INK_COVER 1.0\n'+shader.fragmentShader.replace('#include <opaque_fragment>',`
        #if NUM_DIR_LIGHTS > 0
          {
            float tip=smoothstep(.08,.98,localY);
            float lit=dot(reflectedLight.directDiffuse,vec3(1.))/max(.001,dot(diffuseColor.rgb,vec3(1.)));
            float back=max(0.,dot(-normalize(vViewPosition),directionalLights[0].direction));
            vec3 paint=diffuseColor.rgb;
            vec3 cool=paint*vec3(.29,.47,.69);
            vec3 warm=paint*vec3(1.04,1.13,1.27)*(1.+tip*(.36+back*back*.72));
            vec3 meadow=mix(cool,warm,smoothstep(.035,.68,lit));
            outgoingLight=mix(outgoingLight,meadow*(.65+.35*tip),.86*grassLight);
          }
        #endif
        #include <opaque_fragment>
      `);
    }
    if(kind==='foliage'||grove){
      shader.vertexShader='uniform float rim; attribute vec3 brush;varying vec2 sprig;\n'+shader.vertexShader.replace(
        '#include <project_vertex>',`
        #include <project_vertex>
        sprig=brush.xy;
        if(brush.z>0.){
          float span=brush.z*${grove?'rim*':''}length((modelViewMatrix*instanceMatrix)[1].xyz);
          float facing=abs(dot(normalize(transformedNormal),normalize(mvPosition.xyz)));
          mvPosition.xy+=sprig*span*vec2(1.,.84)*(1.-.53*smoothstep(.31,.88,facing));
          mvPosition.z+=span*.065;
          gl_Position=projectionMatrix*mvPosition;
        }`);
      shader.fragmentShader='#define INK_COVER smoothstep(.36,.49,localY)\nvarying vec2 sprig;\n'+shader.fragmentShader.replace('#include <color_fragment>',`
        #include <color_fragment>
        float edgePaint=0.;
        if(dot(sprig,sprig)>0.){
          vec2 brushUV=sprig*vec2(8.,10.)+atScene.xy*37.+atScene.z*17.;
          brushUV.x+=(rand2(atScene.xz+atScene.y)*1.46-.73)*brushUV.y;
          edgePaint=n2(brushUV);
          float density=.57*edgePaint+.43*n2(brushUV*.41);
          if(length(sprig)>.38+.64*density||density<.06+.68*length(sprig))discard;
          diffuseColor.rgb*=.91+.22*edgePaint;
        }`);
      // Keep the shadow side quiet. Let each fold catch a broad band of
      // light; finer marks only break that band where sunlight reaches it.
      shader.fragmentShader=shader.fragmentShader.replace('#include <opaque_fragment>',`
        #if NUM_DIR_LIGHTS > 0
        {
          float crown=smoothstep(.36,.49,localY);
          float exposure=dot(normal,directionalLights[0].direction);
          vec3 patchPos=atScene*vec3(7.5,9.,7.5);
          float patchLight=n3(patchPos);
          float leaves=edgePaint>0.?edgePaint:n3(patchPos*vec3(4.25,5.25,4.25));
          float band=smoothstep(-.12,.95,exposure+(patchLight-.5)*.34+(leaves-.5)*.50);
          float raised=smoothstep(.45,.59,leaves)*smoothstep(.18,.65,patchLight);
          float direct=dot(reflectedLight.directDiffuse,vec3(1.))/max(.001,dot(diffuseColor.rgb,vec3(1.)));
          band*=.41+.59*smoothstep(0.,.38,direct);
          vec3 shade=diffuseColor.rgb*vec3(.49,.605,.89);
          vec3 sunlit=diffuseColor.rgb*vec3(2.02,1.25,1.02)*(1.+.34*raised);
          ${grove?`
          float amber=smoothstep(.72,1.45,diffuseColor.r/max(.0001,diffuseColor.g));
          shade*=mix(vec3(1.03,1.03,1.15),vec3(1.3,.78,.64),amber);
          sunlit*=mix(vec3(.89,.96,1.13),vec3(.54,.68,.71),amber);
          `:''}
          outgoingLight=mix(outgoingLight,mix(shade,sunlit,band),.80*crown);
          ${grove?`vec3 bark=diffuseColor.rgb*(vec3(.78,.97,1.24)+vec3(1.74,1.82,1.61)*direct);
          outgoingLight=mix(outgoingLight,bark,.74*(1.-crown));`:''}
        }
        #endif
        #include <opaque_fragment>
        ${grove?`if(gl_FragColor.a==1.)gl_FragColor.a=1.-.92*smoothstep(.34,.48,localY);`:''}
      `);
    }
  };
}

// Keep openings aligned through overlapping crowns in the light's view.
// The viewer sees an intact crown. Only the sun sees the small gaps.
const leafDepth=new T.MeshDepthMaterial({depthPacking:T.RGBADepthPacking});
leafDepth.onBeforeCompile=shader=>{
  shader.uniforms.sunspots=tuning.sunspots;
  shader.vertexShader='attribute float crownY; varying vec3 lightPoint;\n'+shader.vertexShader.replace(
    '#include <project_vertex>', '#include <project_vertex>\nlightPoint=vec3(mvPosition.xy,crownY);');
  shader.fragmentShader=`
    uniform float sunspots;
    varying vec3 lightPoint;
    ${noise2}
  `+shader.fragmentShader.replace('#include <clipping_planes_fragment>',`
    #include <clipping_planes_fragment>
    vec2 p=mat2(.92,.39,-.39,.92)*lightPoint.xy+vec2(6.07,7.27);
    if(lightPoint.z>.25 && .55*n2(p*3.2)+.30*n2(p*9.)+.15*n2(p*16.)>1.-.355*sunspots)discard;
  `);
};
const renderables=[], point=v();
for(const {rows,matKey,info,kind,staggered} of buckets.values()){
  const {mesh} = rows[0].row;
  if(!materials.has(matKey)){
    const material=new T.MeshStandardMaterial({vertexColors:true,color:srgb(info.baseColor),
      roughness:info.roughness,metalness:info.metallic,side:T.FrontSide});
    material.userData.nature=kind;
    finish(material,kind);
    materials.set(matKey,material);
  }
  const geo=geometry(mesh,kind,staggered);
  const batch=new T.InstancedMesh(geo,materials.get(matKey),rows.length);
  batch.userData.items=rows;
  batch.receiveShadow=true;
  batch.castShadow=true;
  if(kind==='grove')batch.customDepthMaterial=leafDepth;
  for(let i=0;i<rows.length;i++){
    batch.setMatrixAt(i,rows[i].pose);
    if(model){
      // Rotated parts can leave a lot of empty space in transformed local boxes.
      const positions=geo.attributes.position;
      for(let j=0;j<positions.count;j++)
        bounds.expandByPoint(point.fromBufferAttribute(positions,j).applyMatrix4(rows[i].pose));
    }else bounds.union(geo.boundingBox.clone().applyMatrix4(rows[i].pose));
  }
  world.add(batch);
  renderables.push(batch);
}
// </forge:batches>
if(unresolved.size)id('missing').textContent='未加载的外部资源 · '+[...unresolved].map(([k,total])=>k+' × '+total).slice(0,4).join(' / ');
// <forge:light>
const center=bounds.getCenter(v()), extent=bounds.getSize(v());
const span=Math.max(model ? 1e-8 : 1,extent.length());
camera.far=model ? span*24 : Math.max(120,span*6);
camera.near=model ? span*.001 : Math.max(.027,span*.0007);
orbit.minDistance=model ? span*.025 : .25;
orbit.maxDistance=span*(model ? 18 : 3);
const hemi=daylight ? new T.HemisphereLight(0xb3e3ff,0xc3cee7,1.39)
  : new T.HemisphereLight(0xc6e9ff,0xffd5b5,1.62);
const sun=new T.DirectionalLight(daylight?0xffedc0:0xffdfad,daylight?3.48:2.93);
world.add(hemi,sun,sun.target);
sun.position.copy(center).addScaledVector(daylight?v(-1.04,1.1,.09):v(-.78,.79,.62),span);
sun.target.position.copy(center);
sun.castShadow=true;
sun.shadow.mapSize.set(3072,3072);
const width=span*.507;
Object.assign(sun.shadow.camera,{left:-width,right:width,top:width,bottom:-width,near:model ? span*.02 : .05,far:span*3});
sun.shadow.camera.updateProjectionMatrix();
sun.shadow.normalBias=span*.00023;
sun.shadow.bias=-.000047;
gl.shadowMap.needsUpdate=true;
const sky=new T.Color(daylight?0xb2dbf1:0xffe9cd);
world.background=sky;
const dome=new T.Mesh(new T.SphereGeometry(1,32,18),new T.ShaderMaterial({
  side:T.BackSide,depthWrite:false,
  vertexShader:'varying vec3 aim; void main(){aim=position;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
  fragmentShader:`
    varying vec3 aim;
    float puff(vec2 p){
      vec2 i=floor(p),f=fract(p);
      f=f*f*(3.-2.*f);
      vec4 h=fract(sin(dot(i,vec2(51.,217.))+vec4(0.,51.,217.,268.))*2341.);
      return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
    }
    void main(){
      vec3 dir=normalize(aim);float h=smoothstep(-.14,.44,dir.y);
      vec3 col=mix(vec3(1.,.86,.69),vec3(.23,.64,.94),pow(h,.64));
      col+=.28*pow(max(0.,dot(dir,normalize(vec3(-.9,.4,-.25)))),8.);
      if(${daylight}){
        col=mix(vec3(.73,.9,1.),vec3(.058,.35,.77),smoothstep(-.08,.46,dir.y));
        vec2 p=dir.xz/max(.035,.026+dir.y)*2.7;
        float clouds=.58*puff(p)+.25*puff(p*2.3)+.12*puff(p*5.9)+.05*puff(p*19.);
        float cover=smoothstep(.645,.75,clouds)*smoothstep(.04,.16,dir.y);
        col=mix(col,vec3(1.14,1.09,1.02),cover);
      }
      gl_FragColor=vec4(col,1.);
    }`
}));
dome.renderOrder=-1;
dome.scale.setScalar(camera.far*.83);
world.add(dome);
if(options.fog!==false) world.fog=daylight ? new T.Fog(sky,span*.225,span*.78) : new T.FogExp2(sky,.48/span);
// Post-process only screen color and scene depth. All surfaces come from the pack.
const target=new T.WebGLRenderTarget(10,10,{type:T.HalfFloatType,samples:4,depthTexture:new T.DepthTexture(10,10)});
const post=new T.Scene(), ortho=new T.OrthographicCamera(-1,1,1,-1,0,1);
const uniforms={pixels:{value:target.texture},depthTex:{value:target.depthTexture},
  clip:{value:new T.Vector2(camera.near,camera.far)},invP:{value:camera.projectionMatrixInverse},
  radius:{value:Math.min(0.42,span*.019)},unit:{value:model ? Math.min(span,1) : 1}};
// </forge:light>
const finishing=new T.ShaderMaterial({uniforms,depthTest:false,depthWrite:false,
vertexShader:'varying vec2 tex; void main(){tex=uv;gl_Position=vec4(position.xy,0.,1.);}',
fragmentShader:`
  varying vec2 tex;
  uniform sampler2D pixels,depthTex;
  uniform vec2 clip; uniform mat4 invP;uniform float radius,unit;
  vec3 reconstruct(vec2 uv){
    float z=texture2D(depthTex,uv).x;
    vec4 p=invP*vec4(uv*2.-1.,z*2.-1.,1.);
    return p.xyz/p.w;
  }
  void main(){
    vec4 surface=texture2D(pixels,tex);
    vec3 c=surface.rgb;
    vec3 pos=reconstruct(tex);
    vec3 normal=normalize(cross(dFdx(pos),dFdy(pos)));
    float hash=fract(52.982*fract(dot(gl_FragCoord.xy,vec2(.06711,.00584))));
    if(-pos.z<clip.y*.97){
      float rad=radius*.45/max(.2*unit,-pos.z);
      vec2 arm=vec2(cos(hash*6.28),sin(hash*6.28))*rad/vec2(invP[0][0],invP[1][1]);
      float ao=0.;
      for(int i=0;i<18;i++){
        float f=(float(i)+1.)/18.;
        vec3 d=reconstruct(clamp(tex+arm*(.08+f*f),0.,1.))-pos;
        float len=max(.0001*unit,length(d));
        ao+=max(0.,dot(normal,d)/len-.095)*(1.-smoothstep(.01*unit,radius*1.25,len));
        arm=mat2(-.73737,.67549,-.67549,-.73737)*arm;
      }
      c*=1.-min(.49,ao*.103)*surface.a*vec3(1.,.94,.8);
    }
    c*=1.07;
    c=c/(1.+max(vec3(0.),c-.56)*.75);
    c=mix(vec3(dot(c,vec3(.2126,.7152,.0722))),c,1.08);
    c*=1.-.17*dot(tex-.5,tex-.5);
    c+=.002*(hash-.5);
    gl_FragColor=vec4(max(c,vec3(0.)),1.);
    #include <colorspace_fragment>
  }`});
const screenQuad=new T.Mesh(new T.PlaneGeometry(2,2),finishing);
post.add(screenQuad);
let prints=null;
let state={}, pending=false;
const pretty=n=>n.toLocaleString('zh-CN');
function draw(){
  pending=false;
  gl.info.reset();
  dome.position.copy(camera.position);
  gl.setRenderTarget(target);
  gl.render(world,camera);
  state={calls:gl.info.render.calls-1,triangles:gl.info.render.triangles-dome.geometry.index.count/3,instances:drawn,nodes:n,meshes:prototypes.size,missing:unresolved.size};
  gl.setRenderTarget(null);
  gl.render(post,ortho);
  id('metrics').textContent=pretty(state.calls)+' 次绘制 · '+pretty(state.triangles)+' 三角形 · '+pretty(state.meshes)+' 网格';
}
const schedule=()=>{if(!pending){pending=true;requestAnimationFrame(draw)}};
// Coarse looks sample the actual geometry and depth at one point per cell.
// Restore the original multisampled target for all other looks.
let cellSize=1;
function sizeTarget(){
  const {width,height}=gl.domElement;
  const step=cellSize>1?Math.max(2,Math.round(width*cellSize/1200)):1;
  const samples=step===1?4:0;
  if(target.samples!==samples){target.dispose();target.samples=samples}
  target.setSize(Math.ceil(width/step),Math.ceil(height/step));
}
function size(){
  camera.aspect=innerWidth/innerHeight;
  camera.updateProjectionMatrix();
  gl.setSize(innerWidth,innerHeight);
  sizeTarget();
  schedule();
}
size();
addEventListener('resize',()=>{size();if(model)view(viewIndex)});
orbit.addEventListener('change',schedule);
const nav=document.querySelector('nav');
function button(text,action){
  const b=document.createElement('button');
  b.type='button';b.textContent=text;b.onclick=()=>action(b);nav.appendChild(b);return b;
}
const presets=model ? [
  {name:'立体',from:[.75,.55,1]}, {name:'正面',from:[0,0,1]},
  {name:'背侧',from:[-.8,.28,-1]}, {name:'俯视',from:[0,1,.001]}
] : options.views || [{name:'全景',eye:center.clone().addScaledVector(v(.42,.58,.84),span*1.24).toArray(),target:center.toArray()}];
function frameModel(from){
  // Project all eight corners onto the camera axes, leaving room for the controls.
  const axis=v(...from).normalize(), right=v(0,1,0).cross(axis).normalize(), up=axis.clone().cross(right);
  const slope=Math.tan(camera.fov*Math.PI/360);
  const w=slope*camera.aspect*.88, h=slope*Math.min(.88,Math.max(.30,1-252/innerHeight));
  let distance=0;
  for(const x of [-.5,.5])for(const y of [-.5,.5])for(const z of [-.5,.5]){
    const q=v(x,y,z).multiply(extent);
    distance=Math.max(distance,q.dot(axis)+Math.max(Math.abs(q.dot(right))/w,Math.abs(q.dot(up))/h));
  }
  orbit.target.copy(center);
  camera.position.copy(center).addScaledVector(axis,distance+span*.015);
}
let viewIndex=0;
function view(i){
  viewIndex=i;
  const mode=presets[i];
  camera.fov=model ? 36 : mode.fov||43;
  if(model)frameModel(mode.from);
  else{
    orbit.target.set(...mode.target);
    camera.position.set(...mode.eye);
    // Explicit detail presets may be closer or farther than the orbit defaults.
    if(options.fixedViews){
      orbit.minDistance=0;
      orbit.maxDistance=Infinity;
      orbit.maxPolarAngle=Math.PI;
      camera.near=mode.near;
      camera.far=Math.max(120,span*6,camera.position.distanceTo(center)+span*2);
      uniforms.clip.value.set(camera.near,camera.far);
      dome.scale.setScalar(camera.far*.83);
    }
  }
  camera.updateProjectionMatrix();
  orbit.update();
  for(let j=0;j<presets.length;j++)nav.children[j].setAttribute('aria-pressed',j===i);
  id('tip').hidden=true;
  schedule();
}
presets.forEach((mode,i)=>button(mode.name,()=>view(i)));
button('线框',b=>{
  for(const m of materials.values())m.wireframe=!m.wireframe;
  for(const geo of prototypes.values())if(geo.userData.solidCount){
    geo.setDrawRange(0,b.getAttribute('aria-pressed')==='true'?Infinity:geo.userData.solidCount);
  }
  prints?.refresh();
  b.setAttribute('aria-pressed',b.getAttribute('aria-pressed')!=='true');
  schedule();
});
button('统计',b=>{
  id('metrics').hidden=!id('metrics').hidden;
  b.setAttribute('aria-pressed',!id('metrics').hidden);
});
const sizes=extent.toArray();
const mm=Math.max(...sizes)<1;
const dimensions=sizes.map(s=>pretty(s*(mm?1000:1))).join(' × ')+(mm?' mm':' m');
id('count').textContent=(model ? dimensions : packs.length+' 区')+' · '+pretty(n)+' 节点 · '+pretty(drawn)+' 模型实例';
id('title').textContent=options.name||(model ? 'MoonAssetForge · 模型检查' : 'MoonAssetForge · 场景检查');
document.title=id('title').textContent;
let first;
const ray=new T.Raycaster();
const roots=model ? packs[0].nodes.filter(row=>!row.parent) : [];
function focusKey(id){
  if(roots.length!==1)return null;
  const root=roots[0].id;
  return id===root ? '.' : id.startsWith(root+'/') ? id.slice(root.length+1) : null;
}
gl.domElement.addEventListener('pointerdown',e=>{first=[e.clientX,e.clientY]});
gl.domElement.addEventListener('pointerup',e=>{
  if(!first||e.button!==0||Math.hypot(e.clientX-first[0],e.clientY-first[1])>4)return;
  camera.updateMatrixWorld();
  ray.setFromCamera(new T.Vector2(2*e.clientX/innerWidth-1,1-2*e.clientY/innerHeight),camera);
  const hit=ray.intersectObjects(renderables,false)[0];
  id('tip').hidden=!hit;
  if(!hit)return;
  const {row,zone}=hit.object.userData.items[hit.instanceId];
  id('item').textContent=[zone,row.id].filter(Boolean).join('/');
  const key=focusKey(row.id);
  id('desc').textContent=row.asset+' · '+row.material+(key ? ' · edit.json 键 '+key : '');
  const kind=hit.object.material.userData.nature;
  const params=kind==='grove'||kind==='meadow'?row.params:{};
  const edit=JSON.stringify(key ? {[key]:params} : {id:row.id,asset:row.asset,params});
  id('copy').textContent=key ? '复制 edit.json 模板' : '复制精修模板';
  id('copy').onclick=async()=>{
    try{await navigator.clipboard.writeText(edit);id('copy').textContent='已复制'}catch{ id('copy').textContent=edit }
  };
});
addEventListener('keydown',e=>{
  if(e.key.toLowerCase()==='h')document.body.classList.toggle('clean');
  if(e.key==='Escape')id('tip').hidden=true;
  if(e.key==='0')view(viewIndex);
});
if(options.prints){
  const profiles=options.prints;
  const look=createPrintLook(T,bounds);
  const colorPass=look.post(target,camera,orbit.target);
  for(const mesh of renderables) look.bind(mesh,mesh.userData.items[0].row.protectInk);
  const panel=document.createElement('section');
  panel.id='prints';
  panel.setAttribute('aria-label','视觉选择');
  document.body.append(panel);
  const selectors={};
  for(const [key,label,plain] of [['art','画风','原色'],['render','渲染','原光']]){
    const pick=document.createElement('select');
    pick.id='print-'+key;
    pick.setAttribute('aria-label',label);
    selectors[key]=pick;
    if(!profiles[key].length) continue;
    const wrap=document.createElement('label');
    wrap.append(label,pick);
    panel.append(wrap);
    const automatic=key==='render' && profiles.art.some(item=>item.value?.print);
    pick.add(new Option(automatic?'随画风':plain,''));
    profiles[key].forEach((entry,i)=>pick.add(new Option(entry.name,String(i))));
    const saved=options.vegetation?.[key];
    const index=profiles[key].findIndex(entry=>entry.id===saved);
    pick.value=index>=0?String(index):(profiles.auto||saved===''?'':'0');
    pick.onchange=refresh;
  }
  const reset=document.createElement('button');
  panel.append(reset);
  function refresh(){
    const [art,light]=['art','render'].map(k=>profiles[k][selectors[k].value]?.value);
    const active=look.set(art,light);
    cellSize=art?.print?.pixel??1;
    sizeTarget();
    screenQuad.material=active?colorPass:finishing;
    reset.setAttribute('aria-pressed',String(!active));
    reset.textContent=active?'看原稿':'恢复选择';
    reset.hidden=profiles.auto&&!active&&!Object.values(last).some(Boolean);
    schedule();
  }
  let last={};
  reset.onclick=()=>{
    const restore=screenQuad.material===finishing;
    for(const [key,pick] of Object.entries(selectors)){
      if(!restore)last[key]=pick.value;
      pick.value=restore?(last[key]??'0'):'';
    }
    refresh();
  };
  const grove=[...buckets.values()].some(b=>b.kind==='grove');
  if(grove||fieldLight){
    const menu=document.createElement('details');
    menu.innerHTML='<summary>微调</summary><div><strong>植被光影</strong></div>';
    panel.append(menu);
    const box=menu.lastChild, controls=[];
    function change(key,value){
      tuning[key].value=value;
      if(key==='sunspots')gl.shadowMap.needsUpdate=true;
      schedule();
    }
    for(const [key,label,min,max] of tweaks){
      if(!(key==='grassLight'?fieldLight:grove))continue;
      const line=document.createElement('label'),slider=document.createElement('input');
      const value=document.createElement('output');
      Object.assign(slider,{type:'range',min,max,step:.05,value:tuning[key].value});
      slider.setAttribute('aria-label',label);
      slider.oninput=()=>{
        value.textContent=Number(slider.value).toFixed(2);
        change(key,Number(slider.value));
      };
      value.textContent=Number(slider.value).toFixed(2);
      line.append(label,slider,value);
      box.append(line);
      controls.push([key,slider]);
    }
    const clear=document.createElement('button'),save=document.createElement('button');
    clear.textContent='恢复默认';
    clear.onclick=()=>{for(const [,slider] of controls){slider.value=1;slider.oninput()}};
    save.textContent='保存设置';
    save.title='保存为可复用的机位配置文件';
    save.onclick=()=>{
      const settings={...options,vegetation:{}};
      delete settings.prints;
      for(const [key,slider] of controls)settings.vegetation[key]=Number(slider.value);
      for(const key of ['art','render']){
        const card=profiles[key][selectors[key].value];
        if(profiles[key].length)settings.vegetation[key]=card?.id??'';
      }
      const link=document.createElement('a');
      link.href=URL.createObjectURL(new Blob([JSON.stringify(settings,null,2)],{type:'application/json'}));
      link.download='views.json';
      link.click();
      setTimeout(()=>URL.revokeObjectURL(link.href),1000);
    };
    box.append(clear,save);
    addEventListener('pointerdown',e=>{if(!panel.contains(e.target))menu.open=false});
    addEventListener('keydown',e=>{if(e.key==='Escape')menu.open=false});
  }
  prints={refresh};
  refresh();
}
view(0);
draw();
schedule();
window.inspectPack={view,draw,orbit,camera,stats:()=>state};
