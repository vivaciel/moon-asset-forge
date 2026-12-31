const id = name => document.getElementById(name);
addEventListener('unhandledrejection',e=>{
  id('count').textContent='加载失败，请使用支持 WebGL 2 的本地浏览器';
  id('missing').textContent=e.reason?.message||String(e.reason);
});
const [packs, sources, options, [core, rendererModule, orbitModule]] = JSON.parse(id('data').textContent);
/* SKYLIGHT */
/* COATINGS */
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
/* LOD */
// <forge:batches>
const lod=typeof plantDetail==='function'?plantDetail(T):null;
// The shared journey renderer keeps static surfaces. The live viewer
// fills this only if a material explicitly opted into shallow water.
let shore=null, wind=null;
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
const surfaceCodes={base:0,cel:1,felt:2,enamel:3,ink:4,metal:5,bark:6};
const tuning={crownFinish:{value:0},trunkFinish:{value:0}};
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
    // The generator owns blade roots and crown masks. A finish only
    // chooses their surface, even if a prop shares the material slot.
    const natural=nature.get(source);
    const surface=options.finishes?.[row.material] ??
      (row.material==='default' ? natural : undefined);
    const kind=natural==='grove'||natural==='meadow'?natural:surface;
    const staggered=kind==='grove'&&source===tieredTree;
    // The card may suggest a finish only for an unbound default tree.
    const layers=staggered && !!options.prints && !row.protectInk &&
      row.material==='default' && options.finishes?.default===undefined;
    const matKey=JSON.stringify([row.material,info,kind,surface,staggered,layers]);
    const key=row.mesh+'|'+matKey+(row.protectInk?'|keep':'');
    if(!buckets.has(key))buckets.set(key,{matKey,info,kind,surface,staggered,layers,rows:[]});
    buckets.get(key).rows.push({pose,row,zone,source});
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
  let strip=0;
  for(const group of groups){
    const box=new T.Box3(),foot=v(),sample=v();
    for(const [i] of group)box.expandByPoint(sample.fromBufferAttribute(pos,i));
    let count=0;
    for(const [i] of group)if(pos.getY(i)===box.min.y){
      foot.add(sample.fromBufferAttribute(pos,i));count++;
    }
    foot.multiplyScalar(1/count);
    lod?.roots(m,group,foot,strip++);
    const length=box.max.y-box.min.y;
    for(const ids of group)for(const j of ids)
      base.setXYZW(j,foot.x,foot.y+length*.49,foot.z,(pos.getY(j)-foot.y)/Math.max(.000001,length));
  }
  m.setAttribute('blade',base);
}
function crownAnchors(groups,height,xyz,masses,staggered,oval){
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
      if(masses){
        const center=box.getCenter(v()),size=box.getSize(v()).multiplyScalar(.5);
        masses.push({center,size});
        // Each lobe gets its own curved coordinates, independent of pose,
        // tessellation and RGB. W distinguishes small physical sprays.
        if(oval)for(const ids of group)for(const j of ids){
          pt.fromBufferAttribute(xyz,j).sub(center).divide(size);
          oval.setXYZW(j,pt.x,pt.y,pt.z,(masses.length*.618034)%1);
        }
      }
    }
    if(!mass&&group.length!==6){
      for(const ids of group)for(const j of ids)height.setX(j,0);
    }else if(staggered){
      for(const ids of group)for(const j of ids){
        height.setX(j,1);
        if(oval&&group.length===6)oval.setW(j,2);
      }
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
// Use the road and bare cells, independent of their colours. Rim values are shared over
// welded corners, including at clipped triangles on the edge of a zone.
function pathMask(tile,xyz,indices,joins){
  const mask=new T.BufferAttribute(new Float32Array(xyz.count),1);
  if(!tile?.roads?.length&&!tile?.bare?.length)return mask;
  const paths=new Set([...(tile.roads||[]),...(tile.bare||[])]),nx=tile.heights[0].length-1;
  const cell=(n,[size,step,start])=>Math.floor((n/3+size*.5+start)/step);
  for(let i=0;i<indices.length;i+=3){
    const a=indices[i],b=indices[i+1],c=indices[i+2];
    const x=cell(xyz.getX(a)+xyz.getX(b)+xyz.getX(c),tile.x);
    const z=cell(xyz.getZ(a)+xyz.getZ(b)+xyz.getZ(c),tile.z);
    if(paths.has(z*nx+x)){
      mask.setX(a,1);mask.setX(b,1);mask.setX(c,1);
    }
  }
  for(const ids of joins.values()){
    const weight=ids.reduce((sum,i)=>sum+mask.getX(i),0)/ids.length;
    for(const i of ids)mask.setX(i,weight);
  }
  return mask;
}
function geometry(key,kind,staggered,coveredRock,tile){
  const variant=staggered ? tieredTree+'/'+key :
    coveredRock ? 'covered-rock/'+key : tile ? 'verge/'+key :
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
  m.setAttribute('color',rgb);
  m.computeBoundingBox();
  // Flat-shaded pack triangles duplicate shared corners. Rejoin their
  // normals for the leafy masses, and blend colour at turf/path boundaries.
  let anchors;
  if(variant!==key){
    const joins=new Map(), xyz=m.attributes.position;
    const grove=kind==='grove',leaves=grove||kind==='canopy'||kind==='foliage', stone=kind==='rock'||coveredRock;
    const height=new T.BufferAttribute(new Float32Array(xyz.count),1);
    for(let i=0;i<xyz.count;i++){
      height.setX(i,xyz.getY(i)/Math.max(.0001,m.boundingBox.max.y));
      if(kind==='canopy' && height.getX(i)<.36)continue;
      const at=xyz.getX(i)+','+xyz.getY(i)+','+xyz.getZ(i);
      if(!joins.has(at))joins.set(at,[]);
      joins.get(at).push(i);
    }
    const masses=grove?[]:null;
    const oval=staggered&&options.prints ? new T.BufferAttribute(new Float32Array(xyz.count*4),4) : null;
    if(oval)m.setAttribute('oval',oval);
    if(kind==='foliage'||grove)anchors=crownAnchors(surfaces(joins,indices,height),height,xyz,masses,staggered,oval);
    if(tile)m.setAttribute('road',pathMask(tile,xyz,indices,joins));
    if(kind==='meadow')grassRoots(m,surfaces(joins,indices,height));
    const avg=v(),temp=v(),values=leaves||stone?m.attributes.normal:rgb;
    if(kind!=='meadow')for(const ids of joins.values()){
      if(kind==='foliage'&&height.getX(ids[0])===0)continue;
      if(ids.length<2)continue;
      avg.set(0,0,0);
      for(const i of ids)avg.add(temp.fromBufferAttribute(values,i));
      if(leaves||stone)avg.normalize();else avg.multiplyScalar(1/ids.length);
      for(const i of ids){
        const dir=stone ? temp.fromBufferAttribute(values,i).lerp(avg,coveredRock ? .94 : .56).normalize() : avg;
        values.setXYZ(i,dir.x,dir.y,dir.z);
      }
    }
    if(leaves)m.setAttribute('crownY',height);
    if(grove)blendCrowns(m,joins,masses);
  }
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
// The same small surface shaders work on material slots and on a tree's
// two masks. Run after the optional print lighting, before fog/output.
// Nothing here changes the pack, the number of draw calls or the camera.
function coat(shader,tree,id){
  if(tree){
    shader.vertexShader='uniform float crownFinish; attribute vec4 oval; varying vec4 lobe; varying vec3 formNormal,localPoint;\n'+
      shader.vertexShader.replace('#include <project_vertex>',`
        #include <project_vertex>
        lobe=oval;
        formNormal=normalMatrix*mat3(instanceMatrix)*(oval.xyz*vec3(.84,1.15,.97));
        localPoint=position;
      `);
    shader.fragmentShader='uniform float crownFinish,trunkFinish; varying vec4 lobe; varying vec3 formNormal,localPoint;\n'+shader.fragmentShader;
  }
  shader.fragmentShader=shader.fragmentShader.replace('#include <opaque_fragment>',`
    #include <opaque_fragment>
    #if NUM_DIR_LIGHTS > 0
    {
      ${tree?`
      const bool tree=true;
      bool leafy=localY>.49;
      float choice=leafy?crownFinish:trunkFinish;
      vec2 dabUV=sprig;
      vec3 form=lobe.xyz;
      float tint=lobe.w;
      vec3 q=localPoint;
      if(tint>1.5&&(choice==2.||choice==3.))discard;
      `:`
      const bool tree=false, leafy=false;
      const float choice=${id}.,tint=0.;
      vec2 dabUV=vec2(0.);
      vec3 form=vec3(0.),formNormal=normal;
      vec3 q=atScene;
      `}
      if(choice>0.){
        vec3 paint=sRGBTransferOETF(vec4(vColor.rgb*diffuse,1.)).rgb;
        float direct=dot(reflectedLight.directDiffuse,vec3(1.))/max(.001,dot(diffuseColor.rgb,vec3(1.))*(1.-metalnessFactor));
        vec3 n=normalize(normal),v=normalize(vViewPosition);
        if(tree&&choice==3.&&leafy&&tint<1.5){
          vec3 roundN=normalize(formNormal);
          n=normalize(mix(n,roundN,.75));
        }
        vec3 wn=(vec4(n,0.)*viewMatrix).xyz;
        float facing=clamp(dot(n,v),0.,1.);
        float angle=dot(n,directionalLights[0].direction);
        float sun=smoothstep(.01,.52,direct);
        float high=smoothstep(1.65,4.9,q.y);
        float clump=n3(q*vec3(2.7,3.7,2.7));
        float tuft=n3(q*vec3(9.,13.,9.));
        float vein=n3(q*vec3(22.,2.,22.)+.48*clump);
        vec3 abc=abs(wn);
        vec2 paper=abc.z>max(abc.x,abc.y)?q.xy:(abc.x>abc.y?q.zy:q.xz);
        float lightK=.44*angle+.26*wn.y+.3*sun+.28*(clump-.5)+.17*(tuft-.5);
        vec3 dye=paint;
        if(choice==6.){
          vec3 warmth=mix(vec3(.58,.66,.83),vec3(1.19,1.11,1.),sun);
          dye=paint*warmth*sqrt(barkRidges(q));
        }else if(choice==1.||choice==4.){
          vec2 cell=paper*vec2(10.,16.)+clump*1.2+.81*vec2(tuft,n3(q*6.+4.23));
          if(tint>1.5||dot(dabUV,dabUV)>0.)cell+=dabUV;
          vec2 i=floor(cell);
          float k=rand2(i),m=rand2(i+4.9);
          vec2 d=fract(cell)-.5+.26*(vec2(k,m)-.5);
          float r=(k-.5)*1.8;
          d=mat2(cos(r),sin(r),-sin(r),cos(r))*d;
          d.y+=d.x*d.x*.63;
          float dd=abs(d.x)*1.3+2.6*abs(d.y);
          float dab=1.-smoothstep(.40,.57,dd);
          float barkK=angle*.55+.25*sun+.18*wn.y+.23*(vein-.5);
          if(choice==1.){
            if(leafy){
              float a=lightK+.14*(high-.4)+.17*(k-.56)*dab;
              dye=mix(vec3(.075,.23,.283),vec3(.105,.36,.35),smoothstep(-.59,-.27,a));
              dye=mix(dye,vec3(.10,.53,.38),smoothstep(-.10,-.067,a));
              dye=mix(dye,vec3(.37,.72,.31),smoothstep(.21,.24,a));
              dye=mix(dye,vec3(.71,.87,.35),smoothstep(.61,.65,a));
              dye+=vec3(.23,.17,.055)*dab*step(.5,k)*smoothstep(.37,.64,clump)*smoothstep(.14,.4,a);
              dye+=vec3(.13,.12,.05)*pow(1.-facing,4.)*sun;
            }else{
              dye=mix(vec3(.175,.15,.23),vec3(.36,.245,.25),smoothstep(-.33,-.21,barkK));
              dye=mix(dye,vec3(.63,.37,.26),smoothstep(.14,.19,barkK));
              dye=mix(dye,vec3(.89,.64,.35),smoothstep(.46,.49,barkK));
              dye*=.96+.09*vein;
              float shadow=1.-smoothstep(.015,.15,direct);
              dye=mix(dye,vec3(.144,.119,.196)+.17*dye,shadow*(.26+.38*smoothstep(.3,2.8,q.y)));
              vec3 fleck=q-vec3(-.73,1.,.22)*q.y;
              float glimmer=n3(fleck*7.)+.36*n3(fleck*16.);
              dye+=vec3(.38,.28,.108)*smoothstep(.93,.98,glimmer)*max(angle,0.);
              dye=mix(dye,vec3(.08,.29,.238),.72*(1.-smoothstep(.05,.37,q.y-.49*(vein-.42))));
            }
          }else{
            if(leafy){
              float wet=clamp(.43-.16*lightK-.11*high+.29*(clump-.5)+.19*(tuft-.5)+.19*(tint-.5),0.,1.);
              dye=mix(vec3(1.,.988,.89),vec3(.025,.265,.258),wet*1.28);
              float drop=smoothstep(.32,.64,clump)*smoothstep(.18,.48,wet);
              dye=mix(dye,vec3(.055,.22,.20),dab*step(.26,k)*drop*.42);
              dye=mix(dye,vec3(.92,.90,.76),dab*step(.39,m)*smoothstep(.35,.64,1.-clump)*.53);
              dye=mix(dye,vec3(.76,.21,.08),dab*step(.90,m)*smoothstep(.61,.74,clump)*.98);
              if(tint>1.5)dye*=.8;
            }else{
              float ink=clamp(.54+.46*vein-.47*barkK+.01*tuft,.1,1.);
              dye=mix(vec3(.94,.85,.67),vec3(.08,.10,.12),ink);
            }
          }
          // Preserve the author's autumn / flowering trees, including a
          // single recoloured instance. Don't infer geometry from the paint.
          if(leafy){
            float custom=1.-smoothstep(.015,.105,paint.g-max(paint.r,paint.b));
            vec3 shifted=paint*(.61+.88*max(dye.r,max(dye.g,dye.b)))+dye*.16;
            dye=mix(dye,shifted,custom*(choice==4.?.26:.93));
          }
        }else if(choice==2.){
          vec3 f=q.yzx+.37*q;
          float fuzz=n3(f*vec3(174.,55.,150.))*.53+.47*n3(f*vec3(42.,192.,129.));
          float fur=pow(1.-facing,2.)*(.38+.86*fuzz);
          vec3 felt=leafy?mix(vec3(.27,.61,.58),vec3(.98,.84,.44),.5*tint+.5*high):vec3(.70,.38,.26);
          if(!tree)felt=paint;
          else if(leafy)felt=mix(felt,paint,.14+.77*(1.-smoothstep(.01,.11,paint.g-max(paint.r,paint.b))));
          float exposed=clamp(.49+.35*angle+.18*wn.y+.14*sun+.08*(clump-.5),0.,1.);
          dye=felt*mix(vec3(.42,.53,.65),vec3(1.14,1.10,.98),exposed);
          dye+=.205*(fuzz-.5)+.044*(tuft-.5);
          if(leafy){
            float tuft2=n3((q+dabUV.x*vec3(.18))*vec3(38.,47.,39.));
            dye+=.13*(tuft2-.5);
          }
          dye=mix(dye,vec3(1.,.94,.78),fur*.61);
        }else{
          vec3 R=(vec4(reflect(-v,n),0.)*viewMatrix).xyz;
          float gloss=pow(1.-facing,3.);
          float strip=smoothstep(.791,.812,R.y)-smoothstep(.831,.853,R.y);
          float flash=dot(R,normalize(vec3(-.48,.68,.59)));
          float glint=smoothstep(.955,.964,flash);
          if(!tree){
            float blur=roughnessFactor;
            float key=smoothstep(.96-.35*blur,.976-.18*blur,flash);
            float shine=smoothstep(.1,.6,R.y)-smoothstep(.6,.79+.12*blur,R.y);
            vec3 sky=mix(vec3(.20,.13,.18),vec3(.64,.82,1.),smoothstep(-.21,.22,R.y));
            if(choice==5.){
              vec3 reflection=sky+.61*shine+.85*strip*(1.-blur)+key*.85;
              dye=paint*reflection+.1*gloss+.13*key;
            }else{
              dye=paint*(.6+.22*angle+.24*sun)+.25*sky*gloss+.37*key+.24*strip;
            }
          }else if(leafy){
            dye=mix(vec3(.052,.044,.185),vec3(.024,.29,.48),clamp(.38+.36*lightK+.39*high,0.,1.));
            dye+=vec3(.01,.26,.21)*smoothstep(.22,.88,R.y)*(.48+.51*tint);
            dye+=vec3(.21,.46,.57)*gloss;
            dye+=vec3(.22,.29,.32)*strip*smoothstep(-.52,.25,-R.x);
            dye+=vec3(.6,.67,.61)*glint;
            dye+=vec3(.095,.077,.23)*smoothstep(.57,.88,-R.y);
            float curve=form.y+.43-.11*cos(5.8*form.x+2.*form.z+tint*6.2);
            float df=max(.005,fwidth(curve));
            float wire=1.-smoothstep(.009,min(.085,.014+df),abs(curve));
            vec3 gold=mix(vec3(.88,.48,.116),vec3(1.,.964,.63),.5+.5*sin(R.x*9.+R.y*6.2));
            vec3 cf=6.*q;
            vec3 b=floor(cf);
            float g=rand2(b.xy+11.*b.z);
            vec3 u=abs(fract(cf)-.5);
            float piece=smoothstep(.69,.79,g)*(1.-smoothstep(.11,.18,length(u)));
            float star=pow(u.x,.52)+pow(.62*u.y,.52)+pow(u.z,.52);
            piece=max(piece,(1.-smoothstep(.49,.63,star))*step(.925,g));
            dye=mix(dye,gold,max(wire,piece));
          }else{
            float b=.446+.30*R.x+.183*R.y+.09*clump;
            dye=mix(vec3(.33,.125,.068),vec3(.97,.58,.17),smoothstep(.18,.55,b));
            dye+=vec3(.32,.34,.32)*smoothstep(.64,.77,b)+.21*strip+.22*gloss;
          }
        }
        if(tree&&!leafy)dye*=sqrt(wood);
        if(tree&&leafy)gl_FragColor.a=0.;
        vec3 coating=sRGBTransferEOTF(vec4(clamp(dye,0.,1.),1.)).rgb;
        gl_FragColor.rgb=mix(gl_FragColor.rgb,coating,tree?.93:.84);
      }
    }
    #endif
  `);
}

// World-scale paint for the thin grass between clumps. Drop the smallest
// strokes before they reach one pixel. Leave the larger colour masses.
const sward=`
  varying float verge;
  float bladeMark(vec2 p,float lean){
    float t=clamp(p.y+.36,0.,1.);
    p.x-=t*(lean+.12*t);
    return 1.-smoothstep(.86,1.12,length(vec2(p.x/(.095-.067*t),p.y*2.4)));
  }
  float tuftMark(vec2 p){
    vec2 id=floor(p),q=fract(p)-.5;
    float k=rand2(id),j=rand2(id+7.);
    q+=.41*(vec2(k,j)-.5);
    q*=.91+.33*j;
    q.x+=(k-.47)*1.22*q.y;
    float leaf=bladeMark(q,.14*(k-.5));
    leaf=max(leaf,bladeMark(vec2(q.x-.075,q.y*1.44+.16),.21));
    leaf=max(leaf,bladeMark(vec2(q.x+.058,q.y*1.28+.12),-.16));
    return leaf*(smoothstep(.03,.32,q.y+.24)*(.64+.41*k)-.29-.17*j);
  }
`;
const shortGrass=`
  vec2 q=p.xz;
  float pixel=max(length(dFdx(q)),length(dFdy(q)));
  float midRange=1.-smoothstep(.044,.18,pixel);
  float closeUp=1.-smoothstep(.015,.058,pixel);
  float meadow=n2(q*1.26+2.8);
  float fleck=n2(q*vec2(6.1,10.7)+meadow);
  float bed=n2(q*.63+vec2(1.,2.)+.50*meadow);
  float moss=.68*bed+.19*meadow+.13*fleck;
  float path=smoothstep(.16,.79,verge+.58*(fleck-.5)+.36*(meadow-.5));
  float tuftTint=smoothstep(.34,.68,moss);
  vec3 lawn=mix(vec3(.30,.55,.84),vec3(1.02,1.01,.87),tuftTint);
  float stroke=n2(q*vec2(18.,33.)+1.63*fleck);
  float dab=.58*fleck+.42*stroke;
  lawn*=.88+.22*smoothstep(.43,.55,dab);
  lawn+=vec3(.31,.21,.075)*smoothstep(.69,.76,dab)*midRange;
  if(closeUp>0. && path<1.){
    vec2 uv=q*vec2(1.,.88)+.19*vec2(meadow,bed)+.042*vec2(fleck,n2(q*6.));
    float mark=tuftMark(uv*vec2(7.8,5.8));
    float small=tuftMark(mat2(.93,-.36,.36,.93)*uv*vec2(13.5,10.4)+.37);
    float spears=tuftMark(mat2(.9,.43,-.43,.9)*uv*vec2(6.1,3.7)-.27);
    float marks=mark*(.33+.71*fleck)+.61*small+.74*spears*smoothstep(.32,.65,stroke);
    lawn*=1.+closeUp*.53*max(-.48,marks);
    lawn+=closeUp*vec3(.40,.29,.14)*max(0.,marks);
    lawn+=vec3(.39,.37,.27)*smoothstep(.63,.8,dab)*closeUp;
  }
  // Dust and gravel stay quieter in the middle of the actual path.
  vec3 soil=vec3(.88,.81,.77)*(.91+.21*meadow+.085*fleck+.095*stroke);
  vec2 at=q*vec2(6.,8.);
  float chip=rand2(floor(at));
  float r=length(fract(at)-vec2(.28+.33*chip,.55));
  soil+=closeUp*step(.79,chip)*(.48+.52*fleck)*vec3(1.,.97,.83)*
    (mix(-.16,.31,step(.93,chip))*(1.-smoothstep(.04,.22,r)));
  soil+=vec3(.19,.14,.11)*(smoothstep(.38,.62,bed)-.57)
    -.095*(1.-smoothstep(.14,.28,dab));
  diffuseColor.rgb*=mix(vec3(1.),mix(lawn,soil,path),min(1.,grassLight));
`;

// Interrupted furrows with a sunlit lip. The same grain works on a plain
// timber slot, on the default tiered tree and on a pinned trunk.
const barkShader=`
      vec3 barkRidges(vec3 p){
        float bend=n3(p*vec3(5.,1.2,5.));
        float plate=n3(p*vec3(13.,2.2,13.)+.8*bend);
        float ridge=n3(p*vec3(38.,3.6,38.)+1.3*plate+.4*bend);
        float nearMark=1.-smoothstep(.006,.031,length(fwidth(p)));
        float groove=plate+.14*(ridge-.5);
        float split=(1.-smoothstep(.009,.048,abs(groove-.42)))*smoothstep(.22,.48,ridge);
        float lip=smoothstep(.46,.51,groove)-smoothstep(.51,.57,groove);
        return vec3(.69,.77,.84)+vec3(.64,.47,.34)*smoothstep(.25,.72,plate)
          +nearMark*(vec3(.34,.23,.12)*lip*ridge-.52*split);
      }`;

function finish(material, kind, layers, staggered, turf){
  const grove=kind==='grove';
  const surface=material.userData.nature;
  // World-space deposition keeps the underside clear, lets growth favour
  // shaded slopes, and keeps a thin, darker edge around the patches.
  const cover=`
        float lift=dot(normal,viewMatrix[1].xyz);
        float shade=.5;
        #if NUM_DIR_LIGHTS > 0
          shade=.5-.5*dot(normal,directionalLights[0].direction);
        #endif
        float patchNoise=n3(p*vec3(2.9,4.5,2.9));
        float tuft=n3(p*13.+patchNoise);
        float fleck=n3(p*47.+tuft);
        float shape=.66*(patchNoise-.5)+.33*(tuft-.5)+.16*(fleck-.5);`;
  const effects={
    bark:'diffuseColor.rgb*=barkRidges(p);',
    moss:cover+`
        float growth=.63*lift+.47*shade+shape;
        float edge=smoothstep(.43,.59,growth);
        float cushion=smoothstep(.50,.66,growth);
        vec3 green=mix(vec3(.046,.115,.069),vec3(.214,.385,.092),
          smoothstep(.26,.77,tuft+.36*(patchNoise-.5)+.18*(fleck-.5)));
        green+=vec3(.12,.15,.045)*smoothstep(.70,.78,fleck);
        diffuseColor.rgb=mix(diffuseColor.rgb*(.88+.17*fibers),mix(vec3(.064,.112,.071),green,cushion),edge);
        normal=normalize(mix(normal,viewMatrix[1].xyz,.24*cushion));`,
    snow:cover+`
        float bank=lift+.53*shape+.11*shade;
        float mantle=smoothstep(.32,.42,bank);
        float soft=smoothstep(.42,.52,bank);
        float drift=n2(p.xz*vec2(.94,3.6)+patchNoise*.53);
        float blue=clamp(.28+.55*shade+.39*(drift-.5)+.13*(tuft-.5),0.,1.);
        vec3 powder=mix(vec3(.96,.964,.94),vec3(.48,.71,1.),blue);
        powder+=.17*smoothstep(.8,.88,fleck)*(1.-shade);
        diffuseColor.rgb=mix(diffuseColor.rgb,mix(vec3(.31,.48,.73),powder,soft),mantle);
        normal=normalize(mix(normal,viewMatrix[1].xyz,.39*soft));`,
    grove:`float rise=smoothstep(.30,.42,localY);
        normal=normalize(mix(normal,viewMatrix[1].xyz,.20*rise));
        float bark=n3(p*vec3(11.,1.4,11.)+.38*fibers);
        bark=.24+.52*smoothstep(.24,.76,bark);
        diffuseColor.rgb*=mix(vec3(.87+.42*bark,1.02+.44*bark,1.1+.45*bark)*wood,vec3(1.),rise);
        ${staggered?'if(rise<.5)diffuseColor.rgb*=mix(vec3(1.),barkRidges(p),.71);':''}`,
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
    ground:turf?shortGrass:`float pigment=n2(p.xz*2.+grain*.31);
        float tile=n2(p.xz*vec2(8.,23.)+pigment);
        float stroke=step(.56,tile+.16*(grain-.5));
        diffuseColor.rgb*=mix(vec3(.61,.79,.89),vec3(1.12,1.06,1.05),pigment)+.13*stroke+.08*(grain-.5);
        diffuseColor.rgb+=vec3(.105,.092,.057)*step(.77,tile)*step(.5,grain);`,
    sand:`float breeze=n2(p.xz*vec2(.76,1.2));
        float ripple=n2(p.xz*vec2(2.,23.)+breeze*4.);
        float grit=n2(p.xz*117.);
        float shell=step(.82,grit)*step(.52,ripple);
        diffuseColor.rgb*=.91+.12*breeze+.06*ripple+.095*(grit-.5);
        diffuseColor.rgb+=vec3(.12,.095,.054)*shell-.067*step(.84,1.-grit)*step(.56,breeze);`,
    shallows:'',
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
  const finishID=['felt','enamel','metal'].includes(surface)?surfaceCodes[surface]:0;
  const effect=Object.hasOwn(effects,surface)?effects[surface]:undefined;
  if(effect===undefined&&!finishID&&!grove&&kind!=='meadow'){
    // A generic object between two tufts receives the same cloud shadow.
    material.onBeforeCompile=shader=>{
      if(!wind)return;
      shader.fragmentShader=noise2+shader.fragmentShader;
      wind.shade(shader,kind);
    };
    return;
  }
  // Don't pay for the extra varyings or change the original shader until
  // a card or a manual choice actually requests a second surface.
  const enabled=()=>layers&&!material.wireframe&&(tuning.crownFinish.value||tuning.trunkFinish.value);
  material.userData.layered=layers;
  material.customProgramCacheKey=()=>JSON.stringify([kind,surface,staggered,turf,!!enabled()]);
  material.onBeforeCompile=shader=>{
    const coated=enabled();
    const tide=(surface==='sand'||surface==='shallows') && shore;
    if(tide)Object.assign(shader.uniforms,shore);
    Object.assign(shader.uniforms,tuning);
    const bladeHeight=lod?'blade.w*(1.-fold)':'blade.w';
    const y=grove||kind==='canopy'||kind==='foliage'?'crownY':kind==='meadow'?bladeHeight:'position.y';
    shader.vertexShader=(y==='crownY'?'attribute float crownY;':'')+'varying vec3 atScene; varying float localY;\n'+shader.vertexShader.replace(
      '#include <project_vertex>',
      '#include <project_vertex>\nlocalY='+y+'; atScene=(modelMatrix*instanceMatrix*vec4(position,1.)).xyz;');
    if(turf){
      shader.vertexShader='attribute float road; varying float verge;\n'+shader.vertexShader.replace(
        '#include <begin_vertex>','#include <begin_vertex>\nverge=road;');
    }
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
      ${tide?tideGLSL:''}
      ${turf?sward:''}
      float n3(vec3 p){
        vec2 uv=p.xy+floor(p.z)*vec2(31.,17.);
        return mix(n2(uv),n2(uv+vec2(31.,17.)),smoothstep(0.,1.,fract(p.z)));
      }
      ${staggered||surface==='bark'||finishID?barkShader:''}
    `+shader.fragmentShader.replace('#include <normal_fragment_maps>',`
      #include <normal_fragment_maps>
      {
        vec3 p=atScene;
        vec2 uv2=vec2(p.x+.72*p.z,p.y+.58*p.z);
        float grain=n2(uv2*107.);
        float fibers=.64*n2(uv2*6.)+.36*n2(uv2*32.);
        ${effect??''}
        ${tide&&surface==='sand'?wetSand:''}
        ${!wind&&(kind==='meadow'||kind==='ground'&&fieldLight)?`
        // Soft cloud light crosses blades and the soil in world space.
        vec2 cloudUV=mat2(.28,.12,-.09,.41)*p.xz;
        float cloud=n2(cloudUV+vec2(6.64,13.52))+.33*n2(cloudUV*2.3+4.7);
        float sun=smoothstep(.40,.84,cloud);
        vec3 cover=mix(vec3(.23,.45,.80),vec3(1.03,1.04,1.03),sun);
        diffuseColor.rgb*=mix(vec3(1.),cover,grassLight);
        `:''}
      }
    `);
    if(surface==='water'&&options.hazeDistance){
      shader.uniforms.riverPeriod=timeOfDay;
      shader.fragmentShader='uniform float riverPeriod;\n'+shader.fragmentShader.replace('#include <opaque_fragment>',`
        #include <opaque_fragment>
        vec3 riverRay=normalize((vec4(-vViewPosition,0.)*viewMatrix).xyz);
        vec2 w=atScene.xz;
        float streak=n2(w*vec2(.23,.71))*.57+.43*n2(w*vec2(.57,1.23));
        float sunColumn=abs(riverRay.x+.533+.19*(streak-.5));
        float hot=1.-abs(1.-riverPeriod);
        float glitter=2.6*exp(-sunColumn*32.)+.66*exp(-sunColumn*7.);
        float reflection=.74+.66*n2(vec2(w.x*.056+.72*streak,3.));
        gl_FragColor.rgb*=.60*(1.-.97*max(0.,riverPeriod-1.));
        gl_FragColor.a=5.+streak;
        gl_FragColor.rgb+=reflection*mix(vec3(.31,.38,.48),vec3(.22,.16,.19),hot)
             *(1.-.94*max(0.,riverPeriod-1.));
        gl_FragColor.rgb+=vec3(1.,.54,.175)*glitter*hot*(.44+streak);
      `);
    }
    if(kind==='meadow'){
      // Reuse the crown's print mask so every blade does not get a black border.
      shader.fragmentShader='#define INK_COVER 1.0\n'+shader.fragmentShader;
      if(surface==='meadow')shader.fragmentShader=shader.fragmentShader.replace('#include <opaque_fragment>',`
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
      const brushLod=lod&&grove;
      shader.vertexShader=(brushLod?'attribute vec2 lodFold; attribute float accent;':'')+
        'uniform float rim; attribute vec3 brush;varying vec2 sprig;\n'+shader.vertexShader.replace(
        '#include <project_vertex>',`
        #include <project_vertex>
        sprig=brush.xy;
        if(brush.z>0.){
          float span=brush.z*${coated?'(crownFinish==2.?.32:crownFinish==3.?0.:1.)*':''}${grove?'rim*':''}length((modelViewMatrix*instanceMatrix)[1].xyz);
          ${brushLod?'span*=mix(1.-lodFold.x,(1.+.17*lodFold.x)*(1.-lodFold.y),accent);':''}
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
      if(surface===kind)shader.fragmentShader=shader.fragmentShader.replace('#include <opaque_fragment>',`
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
    if(tide&&surface==='shallows'){
      const output='#include <opaque_fragment>';
      shader.fragmentShader=shader.fragmentShader.replace(output,output+tideSurface);
    }
    if(coated||finishID)coat(shader,coated,finishID);
    if(wind){
      if(grove||kind==='meadow')wind.bend(shader,kind);
      wind.shade(shader,kind);
    }
    if(kind==='meadow')lod?.deform(shader);
  };
}

// Keep openings aligned through overlapping crowns in the light's view.
// The viewer sees an intact crown. Only the sun sees the small gaps.
const leafDepth=new T.MeshDepthMaterial({depthPacking:T.RGBADepthPacking});
leafDepth.onBeforeCompile=shader=>{
  shader.uniforms.sunspots=tuning.sunspots;
  if(wind)wind.bend(shader,'grove',true);
  shader.vertexShader='attribute float crownY; varying vec3 lightPoint;\n'+shader.vertexShader.replace(
    '#include <project_vertex>', `
      #include <project_vertex>
      // Store the rest coordinate for the gaps, so dapple follows the leaves.
      vec2 anchor=${wind?'(modelViewMatrix*instanceMatrix*vec4(position,1.)).xy':'mvPosition.xy'};
      lightPoint=vec3(anchor,crownY);`);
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
const meadowDepth=leafDepth.clone();
meadowDepth.onBeforeCompile=shader=>{
  if(wind)wind.bend(shader,'meadow',true);
  else shader.vertexShader='attribute vec4 blade;\n'+shader.vertexShader;
  lod?.deform(shader,true);
};
const layeredDepth=leafDepth.clone();
layeredDepth.onBeforeCompile=shader=>{
  leafDepth.onBeforeCompile(shader);
  shader.uniforms.crownFinish=tuning.crownFinish;
  shader.vertexShader='uniform float crownFinish; attribute vec4 oval;\n'+shader.vertexShader.replace(
    '#include <project_vertex>',`#include <project_vertex>
    if(oval.w>1.5&&(crownFinish==2.||crownFinish==3.))gl_Position=vec4(2.,2.,2.,1.);`);
};
const renderables=[], point=v();
for(const {rows,matKey:baseKey,info,kind,surface,staggered,layers} of buckets.values()){
  const {mesh,params,material:slot}=rows[0].row;
  const tile=fieldLight&&kind==='ground'&&options.finishes?.[slot]===undefined
    &&rows[0].source==='forge/terrain@1'&&params?.tile;
  const matKey=tile?baseKey+'/verge':baseKey;
  if(!materials.has(matKey)){
    const material=new T.MeshStandardMaterial({vertexColors:true,color:srgb(info.baseColor),
      roughness:info.roughness,metalness:info.metallic,side:T.FrontSide});
    material.userData.nature=surface;
    finish(material,kind,layers,staggered,!!tile);
    materials.set(matKey,material);
  }
  const coveredRock=rows[0].source==='forge/rock@1'&&(kind==='moss'||kind==='snow');
  const geo=geometry(mesh,kind,staggered,coveredRock,tile);
  const batch=new T.InstancedMesh(geo,materials.get(matKey),rows.length);
  batch.userData.items=rows;
  batch.userData.kind=kind;
  batch.receiveShadow=true;
  batch.castShadow=true;
  if(kind==='grove')batch.customDepthMaterial=layers?layeredDepth:leafDepth;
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
// Explicit finishes belong to the material, even under another art card.
// Name-based defaults apply only while a realistic look is selected.
const timeOfDay={value:0},windowDensity={value:options.windowDensity??.16};
const facadeVariation={value:options.facadeVariation??0};
const paint=typeof forgeCoatings==='function'?forgeCoatings(T,gl,timeOfDay,windowDensity,facadeVariation):null;
const coatedMaterials=new Map(), originals=new Map();
// The print look keeps its own original materials. Keep these records
// pinned, release temporary slider variants once no visible draw uses them.
let liveCoatings=null;
// Newly created materials have newer renderer IDs. Use a stable slot order
// for coplanar trim both while editing and when reopening the saved views.
const finishOrder=new Map();
if(paint)for(const m of materials.values())finishOrder.set(m,(finishOrder.size+1)/(materials.size+1));
function applyCoating(mesh,choice,source=originals.get(mesh)){
  if(!Object.hasOwn(forgeSurfaces,choice)){mesh.material=source;return}
  const items=mesh.userData.items,slot=items[0].row.material;
  const wear=resolveWeathering(options.weathering,slot,mesh.userData.wearPath),edit=typeof wear==='object';
  if(edit)mesh.renderOrder=finishOrder.get(originals.get(mesh));
  let g=mesh.geometry;
  if((choice==='clearGlass'||wear&&['concrete','chippedPaint','steel','sheetMetal','paintedMetal'].includes(choice))&&!g.hasAttribute('surfaceSize')){
    // One constant per prototype, repeated across vertices to keep batches
    // sharing a single material. Pack positions are local to each instance.
    const size=g.boundingBox.getSize(v()),origin=g.boundingBox.getCenter(v());
    const count=g.attributes.position.count;
    const dims=new T.BufferAttribute(new Float32Array(count*3),3);
    const local=new T.BufferAttribute(new Float32Array(count*3),3);
    for(let i=0;i<count;i++){
      dims.setXYZ(i,size.x,size.y,size.z);
      point.fromBufferAttribute(g.attributes.position,i).sub(origin);
      local.setXYZ(i,point.x,point.y,point.z);
    }
    g.setAttribute('surfaceSize',dims);g.setAttribute('surfaceLocal',local);
  }
  if((edit||choice==='interior')&&!forgeSurfaces[choice].bays&&choice!=='wetConcrete'&&!g.hasAttribute('finishShift')){
    // Only the per-instance offsets belong to this batch. Reuse the original
    // position, colour, index, draw range and bounds even across slot names.
    const view=mesh.userData.baseBatch?g:new T.BufferGeometry();
    if(view!==g)Object.assign(view,{attributes:{...g.attributes},index:g.index,drawRange:g.drawRange,
      boundingBox:g.boundingBox,boundingSphere:g.boundingSphere,userData:g.userData});
    const shift=new T.InstancedBufferAttribute(new Float32Array(items.length*2),2);
    items.forEach(({row},i)=>shift.setXY(i,...finishOffset(choice,row.id)));
    view.setAttribute('finishShift',shift);
    mesh.geometry=view;
  }
  const turns=wrapTurns(choice,items[0].source,items[0].row.params);
  const key=source.uuid+'/'+choice+'/'+turns+'/'+finishKey(choice,wear);
  let entry=coatedMaterials.get(key);
  if(!entry){
    entry=paint(source,choice,wear,turns);
    entry.pinned=!liveCoatings;
    coatedMaterials.set(key,entry);
  }
  liveCoatings?.add(key);
  mesh.material=entry.material;
  mesh.material.wireframe=source.wireframe;
}
if(paint)for(const mesh of renderables){
  originals.set(mesh,mesh.material);
  const slot=mesh.userData.items[0].row.material;
  // The print pipeline takes opaque bases. Apply transmissive panes and
  // their local lighting only after the real look has been selected.
  const surface=options.finishes?.[slot];
  if(options.prints&&['clearGlass','lightStrip','interior'].includes(surface))continue;
  if(Object.hasOwn(forgeSurfaces,surface))applyCoating(mesh,surface);
}
function syncInteriors(){
  let inside=false;
  for(const mesh of renderables){
    const finish=mesh.material.userData.finish;
    inside ||= finish==='interior';
    const clear=finish==='clearGlass';
    if(clear!==!!mesh.userData.clearPane){
      mesh.userData.clearPane=clear;
      mesh.castShadow=!clear;
      gl.shadowMap.needsUpdate=true;
    }
  }
  if(inside)bindInteriorLights(T,renderables);
}
if(paint)syncInteriors();
/* SHORE */
if(typeof shoreField!=='undefined')shore=shoreField(T,renderables,options.flow);
/* WIND */
const clock=shore?.tideTime??{value:0};
const grove=renderables.some(m=>m.userData.kind==='grove');
const plants=fieldLight||grove;
if(typeof windField!=='undefined'&&(plants||renderables.some(m=>m.userData.kind==='ground'))){
  wind=windField(T,clock,options.wind??[1.9,.56]);
}
if(wind||lod){
  for(const batch of renderables){
    if(batch.userData.kind==='meadow')batch.customDepthMaterial=meadowDepth;
  }
}
lod?.install(world,renderables);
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
        /* CLOUD DRIFT */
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
if(wind&&daylight)wind.drift(dome);
// Negative alpha is reserved for horizontal water on the offscreen target.
// Trace nearby visible banks. A miss retains the original sky highlight.
const waterShader=shore||paint?`
  vec4 bank(vec4 water,vec3 p,sampler2D rgb,sampler2D depth,mat4 inv,mat4 view){
    bool farWater=water.a>4.5;
    bool pool=water.a>3.&&!farWater;
    if(!pool&&!farWater&&water.a>=0.)return water;
    if(water.a< -1.45)return vec4(water.rgb,1.);
    vec3 up=view[1].xyz;
    float slope=farWater?(water.a-5.5)*.36:pool?0.:-water.a-.61;
    vec3 ray=reflect(normalize(p),up);
    vec2 scale=vec2(inv[0][0],inv[1][1]);
    vec3 tint=water.rgb;
    float fade=1.-max(0.,dot(-normalize(p),up));
    for(int i=1;i<=22;i++){
      float t=float(i)*(pool?(.056+.023*float(i)):(.039+.015*float(i)));
      if(farWater)t=float(i*i)*max(.2,-p.z*.0034);
      vec3 at=p+t*ray;
      if(at.z>=-.01)break;
      vec2 st=.5-.5*at.xy/(at.z*scale);
      st+=vec2(.029,.014)*slope*min(1.,t*2.);
      vec2 edge=min(st,1.-st);
      if(min(edge.x,edge.y)<=0.)break;
      float z=texture2D(depth,st).r;
      if(z>=.999999)continue;
      float dz=1./((z*2.-1.)*inv[2][3]+inv[3][3])+at.z;
      if(dz>0.||dz<-.19-.35*t)continue;
      vec4 hit=texture2D(rgb,st);
      if(hit.a<=0.||hit.a>3.)continue;
      float strength=smoothstep(.0,.05,min(edge.x,edge.y))*(.20+.46*fade);
      if(farWater){
        float rough=clamp(.36+.73*slope,.22,.57);
        tint=mix(tint,min(hit.rgb,vec3(2.2,1.2,.58)),rough*fade);
        break;
      }
      if(pool){
        float sheen=(water.a-3.)*smoothstep(.02,.10,min(edge.x,edge.y));
        tint=mix(tint,hit.rgb,.77*sheen*(.14+.86*fade));
        break;
      }
      tint=mix(tint,hit.rgb*vec3(.56,.77,.95)+vec3(.003,.035,.049),strength);
      break;
    }
    return vec4(tint,1.);
  }
`:'';


uniforms.bankView={value:camera.matrixWorldInverse};
uniforms.haze={value:0};
uniforms.period=timeOfDay;
// Filter the bright pixels before reducing them. Sampling the original
// image with sparse taps makes tiny warning lights appear as multiple dots.
const halos=options.hazeDistance?new T.WebGLRenderTarget(1,1,{
  depthBuffer:false,type:T.HalfFloatType,generateMipmaps:true,minFilter:T.LinearMipmapLinearFilter,
}):null;
if(halos)uniforms.glow={value:halos.texture};
const finishing=new T.ShaderMaterial({uniforms,depthTest:false,depthWrite:false,
vertexShader:'varying vec2 tex; void main(){tex=uv;gl_Position=vec4(position.xy,0.,1.);}',
fragmentShader:`
  varying vec2 tex;
  uniform sampler2D pixels,depthTex;
  uniform mat4 bankView;
  uniform float haze,period;
  ${halos?'uniform sampler2D glow;':''}
  ${waterShader}
  uniform vec2 clip; uniform mat4 invP;uniform float radius,unit;
  vec3 reconstruct(vec2 uv){
    float z=texture2D(depthTex,uv).x;
    vec4 p=invP*vec4(uv*2.-1.,z*2.-1.,1.);
    return p.xyz/p.w;
  }
  void main(){
    vec4 surface=texture2D(pixels,tex);
    vec3 pos=reconstruct(tex);
    ${waterShader?'surface=bank(surface,pos,pixels,depthTex,invP,bankView);':''}
    vec3 c=surface.rgb;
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
    if(haze>0.&&-pos.z<clip.y*.97){
      vec3 ray=normalize((vec4(pos,0.)*bankView).xyz);
      float depth=max(0.,length(pos)-15.)/haze;
      float opacity=1.-exp(-.65*depth);
      float dusk=1.-abs(period-1.),night=max(period-1.,0.);
      vec3 amber=normalize(vec3(-.53,.122,-.84));
      float angle=length(amber-ray);
      vec3 air=mix(vec3(.50,.64,.78),vec3(.21,.26,.39),dusk);
      air+=dusk*vec3(.72,.234,.051)*exp(-angle*4.2);
      air=mix(air,vec3(.010,.017,.031),night);
      c=mix(c,air,opacity);
      // A narrow band of forward scatter at sunset. It depends on view
      // direction and actual distance. Leave local reflections alone.
      c+=dusk*min(1.,depth*5.)*vec3(1.,.39,.117)*.46*exp(-angle*8.6);
      c=mix(c,c*(1.08+.15*dusk)-.024*dusk,smoothstep(.01,.08,depth));
    }
    ${halos?`
    if(haze>0.&&period>0.){
      vec3 lightSpread=.45*textureLod(glow,tex,1.1).rgb+.36*textureLod(glow,tex,2.6).rgb+
                       .19*textureLod(glow,tex,3.8).rgb;
      c+=lightSpread*.16*period;
    }`:''}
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
const bright=halos?new T.ShaderMaterial({
  depthTest:false,depthWrite:false,uniforms:{pixels:uniforms.pixels},vertexShader:finishing.vertexShader,
  fragmentShader:`
    uniform sampler2D pixels;
    varying vec2 tex;
    void main(){
      vec2 delta=.5/vec2(textureSize(pixels,0));
      vec3 sum=vec3(0.);
      for(int x=-1;x<=1;x+=2)for(int y=-1;y<=1;y+=2){
        vec3 c=texture2D(pixels,tex+vec2(float(x),float(y))*delta).rgb;
        sum+=min(c,vec3(7.))*smoothstep(.39,1.7,max(c.x,max(c.y,c.z)));
      }
      gl_FragColor=vec4(sum*.25,1.);
    }`
}):null;
let prints=null;
function saveViews(settings){
  const link=document.createElement('a');
  link.href=URL.createObjectURL(new Blob([JSON.stringify(settings,null,2)],{type:'application/json'}));
  link.download='views.json';
  link.click();
  setTimeout(()=>URL.revokeObjectURL(link.href),1000);
}
let state={}, pending=false;
const pretty=n=>n.toLocaleString('zh-CN');
function draw(){
  pending=false;
  if(lod?.update(camera,target.height))gl.shadowMap.needsUpdate=true;
  gl.info.reset();
  dome.position.copy(camera.position);
  gl.setRenderTarget(target);
  gl.render(world,camera);
  state={calls:gl.info.render.calls-1,triangles:gl.info.render.triangles-dome.geometry.index.count/3,instances:drawn,nodes:n,meshes:prototypes.size,missing:unresolved.size};
  if(halos&&screenQuad.material===finishing&&uniforms.haze.value>0&&timeOfDay.value>0){
    gl.setRenderTarget(halos);
    screenQuad.material=bright;
    gl.render(post,ortho);
    screenQuad.material=finishing;
    state.calls++;
  }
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
  if(halos)halos.setSize(Math.ceil(width/2),Math.ceil(height/2));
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
let setTime;
if(wind||shore){
  const label=wind?'动态':'水面';
  function advance(seconds){
    clock.value=seconds;
    if(wind&&plants)gl.shadowMap.needsUpdate=true;
  }
  let playing=!matchMedia('(prefers-reduced-motion: reduce)').matches, last=0;
  const pause=button('',()=>{playing=!playing;sync()});
  function tick(now){
    if(!playing)return;
    if(!pending && now-last>=32){
      advance(clock.value+Math.min(.125,(now-last)*.001));
      last=now;
      draw();
    }
    frame=requestAnimationFrame(tick);
  }
  let frame;
  function sync(){
    cancelAnimationFrame(frame);
    pause.textContent=(playing?'暂停':'播放')+label;
    last=performance.now();
    if(playing&&!document.hidden)frame=requestAnimationFrame(tick);
  }
  document.addEventListener('visibilitychange',sync);
  sync();
  setTime=t=>{
    if(!Number.isFinite(t))throw Error('定格时间需要有限的秒数');
    playing=false;
    sync();
    advance(t);
    schedule();
  };
}
button('线框',b=>{
  const wire=b.getAttribute('aria-pressed')!=='true';
  for(const m of materials.values())m.wireframe=wire;
  for(const {material} of coatedMaterials.values())material.wireframe=wire;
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
// Compare only the two picked parts, at the instant of the second click.
// Test original rest geometry, not the LOD impostor, water or print effects.
// This one-shot depth pass has no cost in the normal draw loop.
function compareParts(a,b){
  const scene=new T.Scene(),w=innerWidth,h=innerHeight;
  const scale=Math.min(1,Math.sqrt(1500000/(w*h)));
  const buffer=new T.WebGLRenderTarget(Math.max(1,Math.round(w*scale)),Math.max(1,Math.round(h*scale)));
  const pixels=new Uint8Array(4*buffer.width*buffer.height);
  const old=gl.getRenderTarget(),shadow=gl.shadowMap.needsUpdate;
  const shapes=[a,b].map(({geo,pose},i)=>{
    const m=new T.Mesh(geo,new T.MeshBasicMaterial({side:T.DoubleSide,color:i?0x00ff00:0xff0000}));
    m.matrixAutoUpdate=false;m.matrix.copy(pose);scene.add(m);
    return m;
  });
  scene.background=new T.Color(0);
  function count(first,second){
    shapes[0].visible=first;shapes[1].visible=second;
    gl.render(scene,camera);
    gl.readRenderTargetPixels(buffer,0,0,buffer.width,buffer.height,pixels);
    let red=0,green=0;
    for(let i=0;i<pixels.length;i+=4){
      if(pixels[i])red++;
      if(pixels[i+1])green++;
    }
    return [red,green];
  }
  try{
    gl.shadowMap.needsUpdate=false;
    gl.setRenderTarget(buffer);
    const totals=[count(true,false)[0],count(false,true)[1]],visible=count(true,true);
    const result=[];
    for(const i of [0,1]){
      const amount=totals[i]-visible[i];
      if(amount>0)result.push((i?'先选件挡住后选件':'后选件挡住先选件')+'约 '+(100*amount/totals[i]).toFixed(1)+'%');
    }
    if(!totals[0]||!totals[1])return '有部件出画或过小，请换个机位复测';
    return result.join('，')||'当前机位未测到相互遮挡';
  }finally{
    gl.setRenderTarget(old);
    gl.shadowMap.needsUpdate=shadow;
    for(const m of shapes)m.material.dispose();
    buffer.dispose();
  }
}
function pickedBounds({geo,pose}){
  const positions=geo.attributes.position,box=new T.Box3(),p=v();
  for(let i=0;i<positions.count;i++)box.expandByPoint(p.fromBufferAttribute(positions,i).applyMatrix4(pose));
  return box;
}
let anchorPart;
function measurePick(hit,name){
  const item=hit.object.userData.items[hit.instanceId];
  const part={name,pose:item.pose,geo:hit.object.geometry};
  const button=id('measure'),result=id('measurement');
  const other=anchorPart;
  anchorPart=null;
  id('tip').classList.remove('measuring');
  button.textContent='与另一件比较';
  result.textContent='';
  if(other&&other.name!==name){
    const a=pickedBounds(other),b=pickedBounds(part),offset=[];
    for(const key of ['x','y','z']){
      const d=Math.max(b.min[key]-a.max[key],a.min[key]-b.max[key]);
      if(d>=-1e-7)offset.push(key.toUpperCase()+' '+(Math.abs(d)<1e-7?'齐平':(d*100).toFixed(2)+' cm'));
    }
    result.textContent='先选 '+other.name+'　后选 '+part.name+'\n'+
      (offset.length?'世界轴包围盒间距　'+offset.join(' · '):'包围盒相交，实际接触需另查')+
      '\n'+compareParts(other,part)+'\n仅比较点击时的两件静态网格，贴面可能有误差。';
  }
  button.onclick=()=>{
    anchorPart=anchorPart?null:part;
    button.textContent=anchorPart?'再点另一件 · 取消':'与另一件比较';
    result.textContent='';
    id('tip').classList.toggle('measuring',!!anchorPart);
  };
}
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
  if(!hit){anchorPart=null;id('tip').classList.remove('measuring');return}
  const {row,zone,source}=hit.object.userData.items[hit.instanceId];
  id('item').textContent=[zone,row.id].filter(Boolean).join('/');
  const key=focusKey(row.id);
  id('desc').textContent=row.asset+' · '+row.material+(key ? ' · edit.json 键 '+key : '');
  prints?.onPick?.(row.material,zone,row.id);
  measurePick(hit,id('item').textContent);
  const kind=hit.object.userData.kind;
  const params=kind==='grove'||kind==='meadow'||kind==='rock'?row.params:{};
  const copyShape=id('copyShape');
  copyShape.hidden=!Number.isInteger(row.seed)||![tieredTree,'forge/grass@1.1.0','forge/rock@1'].includes(source);
  if(!copyShape.hidden){
    const shapeSeed=row.params?.shapeSeed??row.seed;
    copyShape.textContent='复制同形资产';
    copyShape.onclick=()=>copy(copyShape,JSON.stringify({id:row.asset,source,params:{...row.params,shapeSeed}}));
  }
  const edit=JSON.stringify(key ? {[key]:params} : {id:row.id,asset:row.asset,params});
  id('copy').textContent=key ? '复制 edit.json 模板' : '复制精修模板';
  async function copy(button,text){
    try{await navigator.clipboard.writeText(text);button.textContent='已复制'}
    catch{button.textContent=text}
  }
  id('copy').onclick=()=>copy(id('copy'),edit);
});
addEventListener('keydown',e=>{
  if(e.key.toLowerCase()==='h')document.body.classList.toggle('clean');
  if(e.key==='Escape'){anchorPart=null;id('tip').classList.remove('measuring');id('tip').hidden=true}
  if(e.key==='0')view(viewIndex);
});
if(options.prints){
  const profiles=options.prints;
  const look=createPrintLook(T,bounds);
  const colorPass=look.post(target,camera,orbit.target,waterShader);
  for(const mesh of renderables) look.bind(mesh,mesh.userData.items[0].row.protectInk);
  const panel=document.createElement('section');
  panel.id='prints';
  panel.setAttribute('aria-label','视觉选择');
  document.body.append(panel);
  const selectors={}, pins={};
  let original=false;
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
    pick.onchange=()=>{original=false;refresh()};
  }
  const real=profiles.art.some(c=>c.lighting);
  let sunlight=null,period=null,windows=null,selectedPeriod=options.lighting;
  if(real){
    const line=document.createElement('label');
    period=document.createElement('select');
    period.id='lighting';period.setAttribute('aria-label','时段');
    for(const [k,t] of [['day','白天'],['dusk','黄昏'],['night','入夜']])period.add(new Option(t,k));
    period.onchange=()=>{selectedPeriod=period.value;refresh()};
    line.append('时段',period);panel.append(line);
    windows=document.createElement('label');
    const pick=document.createElement('select');
    pick.id='windows';pick.setAttribute('aria-label','窗灯');
    const levels=new Map([[0,'熄灭'],[.06,'零星'],[.16,'适中'],[.32,'较多']]);
    if(!levels.has(windowDensity.value))levels.set(windowDensity.value,'自定');
    for(const [d,label] of levels)pick.add(new Option(label,String(d)));
    pick.value=String(windowDensity.value);
    pick.onchange=()=>{
      windowDensity.value=options.windowDensity=Number(pick.value);
      sunlight?.set(null);
      refresh();
    };
    windows.append('窗灯',pick);panel.append(windows);
  }
  // Try a finish on a shared slot, then reuse the same mapping in a GLB.
  // No extra passes or edits to the pack. Keep specialised surfaces intact.
  const choices=new Map(),reset=document.createElement('button');
  panel.append(reset);
  const editor=real?finishEditor({panel,options,meshes:renderables,choices,
    refresh(rebuild){
      // Preserve the sky and shadow map during edits. Recapture a local
      // reflection probe only after the slider is released.
      if(rebuild&&options.reflectionProbe)sunlight?.set(null);
      refresh();
    },
    save(){
      const settings={...options,lighting:period.value,finishes:{...options.finishes,...Object.fromEntries(choices)}};
      if(settings.vegetation)settings.vegetation={...settings.vegetation,art:profiles.art[selectors.art.value].id,render:''};
      delete settings.prints;
      saveViews(settings);
    }
  }):null;
  function refresh(){
    const [art,light]=['art','render'].map(k=>profiles[k][selectors[k].value]?.value);
    const suggestion=profiles.art[selectors.art.value]?.vegetation;
    const previous=tuning.crownFinish.value;
    let coated=false;
    for(const [part,pick] of Object.entries(pins)){
      const name=pick.value||suggestion?.[part]||'base';
      const level=original?0:surfaceCodes[name];
      tuning[part+'Finish'].value=level;
      coated ||= level!==0;
    }
    if(previous!==tuning.crownFinish.value)gl.shadowMap.needsUpdate=true;
    const realistic=profiles.art[selectors.art.value]?.lighting;
    facadeVariation.value=options.facadeVariation??0;
    if(period)period.parentNode.hidden=!realistic;
    editor?.sync(!!realistic);
    timeOfDay.value=realistic?({day:0,dusk:1,night:2})[selectedPeriod??realistic]:0;
    if(windows)windows.hidden=!realistic||timeOfDay.value===0||!renderables.some(m=>{
      const slot=m.userData.items[0].row.material;
      return ['windowLight','apartments','curtainWall'].includes(m.userData.override??choices.get(slot)??options.finishes?.[slot]??slot);
    });
    uniforms.haze.value=realistic&&options.fog!==false?(options.hazeDistance??0):0;
    if(!realistic){
      sunlight?.set(null);
      for(const mesh of renderables)if(mesh.userData.clearPane){
        mesh.castShadow=true;mesh.userData.clearPane=false;gl.shadowMap.needsUpdate=true;
      }
    }
    const printed=look.set(realistic?null:art,light);
    const active=printed||!!realistic;
    if(editor)for(const mesh of renderables)mesh.renderOrder=0;
    if(realistic){
      liveCoatings=new Set();
      for(const mesh of renderables){
        const slot=mesh.userData.items[0].row.material;
        const {override,baseBatch}=mesh.userData;
        if(baseBatch)mesh.material=baseBatch.material;
        const surface=override??choices.get(slot)??options.finishes?.[slot]??slot;
        if(override||choices.has(slot)||Object.hasOwn(forgeSurfaces,surface))
          // Start with the uncoated source even if the saved slot already
          // had a coating when bound. The print variant supplies lighting.
          applyCoating(mesh,surface,printed
            ?look.variant(originals.get(mesh),!!mesh.userData.items[0].row.protectInk)
            :originals.get(mesh));
      }
      for(const [key,entry] of coatedMaterials)if(!entry.pinned&&!liveCoatings.has(key)){
        entry.dispose();coatedMaterials.delete(key);
      }
      liveCoatings=null;
      syncInteriors();
      sunlight??=forgeSkylight(T,{world,gl,camera,dome,sun,hemi,center,span,options,renderables,lod});
      period.value=selectedPeriod??realistic;
      sunlight.set(period.value);
    }
    for(const mesh of renderables){
      const mat=mesh.material;
      if(mat.userData.layered && !!mat.userData.coated!==coated){
        mat.userData.coated=coated;
        mat.needsUpdate=true;
      }
    }
    cellSize=art?.print?.pixel??1;
    sizeTarget();
    screenQuad.material=printed?colorPass:finishing;
    reset.setAttribute('aria-pressed',String(!active&&!coated));
    reset.textContent=active||coated?'看原稿':'恢复选择';
    reset.hidden=profiles.auto&&!active&&!coated&&!original&&!Object.values(last).some(Boolean);
    schedule();
  }
  let last={};
  reset.onclick=()=>{
    const restore=reset.getAttribute('aria-pressed')==='true';
    original=!restore;
    for(const [key,pick] of Object.entries(selectors)){
      if(!restore)last[key]=pick.value;
      pick.value=restore?(last[key]??'0'):'';
    }
    refresh();
  };
  const layered=[...buckets.values()].some(b=>b.layers);
  if(grove||fieldLight){
    const menu=document.createElement('details');
    menu.innerHTML='<summary>微调</summary><div><strong>植被光影</strong></div>';
    panel.append(menu);
    const box=menu.lastChild, controls=[];
    if(layered)for(const [key,choices] of Object.entries(profiles.treeFinishes)){
      const label=key==='crown'?'树冠':'树干';
      const line=document.createElement('label'),pick=document.createElement('select');
      pick.id='finish-'+key;
      pick.setAttribute('aria-label',label+'材质');
      pick.add(new Option('随画风',''));
      for(const [value,title] of Object.entries(choices))pick.add(new Option(title,value));
      pick.value=options.vegetation?.[key]??'';
      pick.onchange=()=>{original=false;refresh()};
      pins[key]=pick;
      line.append(label,pick);
      box.append(line);
    }
    function change(key,value){
      tuning[key].value=value;
      if(key==='sunspots')gl.shadowMap.needsUpdate=true;
      schedule();
    }
    for(const [key,label,min,max] of tweaks){
      if(!(key==='grassLight'?fieldLight:grove))continue;
      if(key==='wood'&&!renderables.some(m=>m.material.userData.nature==='grove'))continue;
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
    clear.onclick=()=>{
      for(const pick of Object.values(pins))pick.value='';
      for(const [,slider] of controls){slider.value=1;slider.oninput()}
      refresh();
    };
    save.textContent='保存设置';
    save.title='保存为可复用的机位配置文件';
    save.onclick=()=>{
      const settings={...options,vegetation:{}};
      delete settings.prints;
      if(period&&!period.parentNode.hidden){
        settings.lighting=period.value;
        if(choices.size)settings.finishes={...options.finishes,...Object.fromEntries(choices)};
      }
      if(!original)for(const [key,pick] of Object.entries(pins)){
        if(pick.value)settings.vegetation[key]=pick.value;
      }
      for(const [key,slider] of controls)settings.vegetation[key]=Number(slider.value);
      for(const key of ['art','render']){
        const card=profiles[key][selectors[key].value];
        if(profiles[key].length)settings.vegetation[key]=card?.id??'';
      }
      saveViews(settings);
    };
    box.append(clear,save);
    addEventListener('pointerdown',e=>{if(!panel.contains(e.target))menu.open=false});
    addEventListener('keydown',e=>{if(e.key==='Escape')menu.open=false});
  }
  prints={refresh,onPick:editor?.onPick};
  refresh();
}
view(0);
draw();
schedule();
window.inspectPack={view,draw,orbit,camera,stats:()=>state,setTime,setWaterTime:shore?setTime:undefined};
