// The same linear sky illuminates PBR surfaces and fills the visible dome.
// Changing a period does one prefilter pass. Orbiting never recaptures it.
export function forgeSkylight(T,{world,gl,camera,dome,sun,hemi,center,span,options,renderables,lod}){
  const periods={
    day:{dir:[-.53,.85,-.48],direct:0xfff5e6,power:2.14,fill:0xd3e6ff,bounce:0xb4a89c,ambient:.93,
      horizon:0xe3ebf6,high:0x508dcc,ground:0x625f60,fog:0xbdd3eb,ibl:.76,disk:[1.6,1.51,1.4],light:0,lit:0},
    dusk:{dir:[-.53,.122,-.84],direct:0xffb06c,power:4.05,fill:0xb6d3ff,bounce:0xd6bcc0,ambient:.85,
      horizon:0xe2ac8d,high:0x4979b3,ground:0x514052,fog:0xb29ba0,ibl:.64,disk:[4,1.67,.38],light:.42,lit:.31},
    night:{dir:[.35,.58,.71],direct:0xa0cbff,power:.34,fill:0x8cb7ff,bounce:0x6c7091,ambient:.32,
      horizon:0x3b3949,high:0x071328,ground:0x10162b,fog:0x323b55,ibl:.92,disk:[0,0,0],light:1,lit:1}
  };
  const u={};
  for(const key of ['direction','radiance','high','horizon','ground'])u[key]={value:new T.Vector3()};
  const sky=new T.ShaderMaterial({side:T.BackSide,depthWrite:false,uniforms:u,
    vertexShader:dome.material.vertexShader,
    fragmentShader:`
      varying vec3 aim;
      uniform vec3 direction,radiance,high,horizon,ground;
      float grain(vec2 p){
        vec3 a=fract(p.xyx*vec3(.1031,.11369,.13787));
        a+=dot(a,a.yzx+19.19);
        return fract((a.x+a.y)*a.z);
      }
      float field(vec2 p){
        vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
        return mix(mix(grain(i),grain(i+vec2(1,0)),f.x),
          mix(grain(i+vec2(0,1)),grain(i+1.),f.x),f.y);
      }
      float clouds(vec2 p){
        float n=0.,w=.50;
        for(int i=0;i<6;++i){
          n+=w*field(p);
          p=mat2(1.63,-1.29,1.29,1.63)*p+2.7;
          w*=.5;
        }
        return n;
      }
      void main(){
        vec3 dir=normalize(aim);
        float y=max(.0,dir.y),r=length(direction-dir);
        float hot=smoothstep(1.7,3.,radiance.r),light=min(1.,radiance.r);
        float halo=exp(-r*3.45);
        vec3 air=mix(horizon,high,pow(smoothstep(-.005,mix(.185,.48,light),y),.36));
        air=mix(air,vec3(1.13,.205,.021),hot*min(.96,1.4*halo));
        air+=radiance*(.30*exp(-r*13.)+.069*halo);
        vec2 p=dir.xz*1.38/(y+.085)+vec2(9.5,3.4);
        // Wispy background and finer, side-lit edges on the near cloud bank.
        float veil=field(p*vec2(.76,3.4))*.57+field(p*3.5)*.28+field(p*13.)*.15;
        air+=vec3(1.,.92,.86)*smoothstep(.58,.80,veil)*smoothstep(.012,.13,y)*.084*light;
        float detail=.08*(field(p*17.)-.5)+.043*(field(p*33.)-.5)+.025*(field(p*65.)-.5);
        float n=clouds(p)+detail;
        float cover=smoothstep(.405,.535,n)*smoothstep(.025,.155,y)*mix(.23,1.,light);
        float density=smoothstep(.44,.63,n);
        float edge=1.-smoothstep(.46,.53,n);
        float glow=clamp(.48+4.1*(n-clouds(p+direction.xz*.095)),.0,1.);
        vec3 cloud=mix(high,horizon,.55+.24*edge);
        cloud=mix(cloud,vec3(.89,.94,1.04),.66*light*(1.-hot));
        cloud=mix(cloud,vec3(.215,.143,.183),hot*.61);
        cloud*=.68+.20*(1.-density)+.36*glow;
        cloud+=radiance*(.15+.52*glow+.57*edge)*(1.-.67*density)*(.078+.63*halo);
        cloud+=.028*light*field(p*13.);
        ${options.hazeDistance?`
          float cloudPatch=clouds(p*.36+vec2(7.81,6.41));
          float ridge=pow(max(.0,1.-abs(n-.54)*8.),3.);
          cloud=mix(cloud,cloud*vec3(.53,.62,.83),hot*smoothstep(.1,.28,y));
          cloud+=hot*vec3(.23,.085,.015)*ridge*glow;
          cover*=smoothstep(.2,.62,cloudPatch+.19);
          air=mix(air,high,hot*smoothstep(.08,.34,y)*.56);
          air+=hot*vec3(1.,.27,.04)*exp(-r*32.);
        `:''}
        vec3 col=mix(air,cloud,cover);
        col+=radiance*(.21*exp(-r*43.)+5.*(1.-smoothstep(.008,.011,r)))*(1.-cover);
        ${options.hazeDistance?`
          col+=vec3(.111,.052,.015)*(1.-light)*exp(-9.8*y);
        `:''}
        gl_FragColor=vec4(mix(ground,col,smoothstep(-.37,.004,dir.y)),1.);
      }`
  });
  const skyOnly=new T.Scene();
  skyOnly.add(new T.Mesh(dome.geometry,sky));
  const filter=new T.PMREMGenerator(gl);
  const restore=[], lights=[], emitters=[], panes=[], bindings=new Map();
  let current=null,env=null,detail=false;
  // Per-instance occupancy follows the existing transform, never the order
  // of the batches or the camera. No duplicate meshes or light per window.
  // Each pane is one mesh. Local extents define the inset frame on a
  // rectangular window. Repeated instances share the same two coordinates.
  const paneUV=new WeakSet();
  function frame(geo){
    if(paneUV.has(geo))return;
    paneUV.add(geo);
    const {position,normal}=geo.attributes,box=geo.boundingBox;
    const uv=new T.BufferAttribute(new Float32Array(position.count*2),2);
    const extent=box.getSize(new T.Vector3());
    for(let i=0;i<position.count;i++){
      const x=Math.abs(normal.getZ(i))>=Math.abs(normal.getX(i));
      const u=x?(position.getX(i)-box.min.x)/Math.max(.001,extent.x)
        :(position.getZ(i)-box.min.z)/Math.max(.001,extent.z);
      uv.setXY(i,u,(position.getY(i)-box.min.y)/Math.max(.001,extent.y));
    }
    geo.setAttribute('paneCoord',uv);
  }
  function pane(mat,detail){
    const before=mat.onBeforeCompile,key=mat.customProgramCacheKey,tag=key.call(mat);
    mat.customProgramCacheKey=()=>tag+(detail?'/windows-drape':'/windows');
    mat.onBeforeCompile=function(shader,renderer){
      before.call(this,shader,renderer);
      // Three keeps one uniform dictionary across cached shader variants.
      // The built-in emissive weight survives a look → raw → look round-trip.
      shader.vertexShader='attribute vec2 paneCoord; varying vec2 paneUV; varying float room;\n'+shader.vertexShader.replace('#include <project_vertex>',`
        #include <project_vertex>
        paneUV=paneCoord;
        vec3 cell=fract(instanceMatrix[3].xyz*vec3(.135,.183,.193));
        cell+=dot(cell,cell.yzx+19.19);
        room=fract((cell.x+cell.y)*cell.z);`);
      shader.fragmentShader='varying vec2 paneUV; varying float room;\n'+shader.fragmentShader
        .replace('#include <roughnessmap_fragment>',`
          #include <roughnessmap_fragment>
          float film=fract(dot(floor(paneUV*vec2(125.,7.)),vec2(.113,.051)));
          roughnessFactor=.078+room*.093+.046*film;
        `)
        .replace('#include <emissivemap_fragment>',`
          #include <emissivemap_fragment>
          totalEmissiveRadiance=vec3(0.);
          metalnessFactor=.14;
          // Antialias the trim and a single mullion when a window shrinks.
          vec2 edge=min(paneUV,1.-paneUV),aa=min(vec2(.14),fwidth(paneUV)*.5);
          vec2 rim=smoothstep(vec2(.048)-aa,vec2(.065)+aa,edge);
          float post=smoothstep(.012-aa.x,.023+aa.x,abs(paneUV.x-.5));
          float inside=rim.x*rim.y*post;
          ${detail?`
          // Curtains sit behind the glass. Keep the same occupancy and
          // tint sample when the author adjusts density or changes period.
          float facing=clamp(abs(dot(normal,normalize(vViewPosition))),0.,1.);
          float fine=1.-smoothstep(.012,.042,aa.x);
          float side=step(.5,fract(room*37.));
          float u=mix(paneUV.x,1.-paneUV.x,side);
          float width=.12+.46*fract(room*59.);
          float folds=.5+.5*sin(62.*u+5.*room+1.4*paneUV.y);
          float draw=1.-smoothstep(width-.015-aa.x,width+.015+aa.x,u);
          float drape=mix(1.,.34+.21*fine*(folds-.5),draw);
          float top=smoothstep(.21,.90,paneUV.y);
          float corner=.58+.42*smoothstep(.045,.26,edge.x);
          float reflection=pow(1.-facing,3.);
          roughnessFactor=mix(.43,.09+.095*room+.018*fine*film,inside);
          metalnessFactor=.06+.28*inside;
          diffuseColor.rgb*=mix(.16,(.4+.69*top)*drape*corner,inside);
          totalEmissiveRadiance+=vec3(.019,.031,.053)*inside*(.08+top)*(.18+.82*reflection);
          if(room<emissive.r){
            vec2 at=paneUV-vec2(.22+.56*fract(room*23.4),.55+.25*fract(room*29.));
            float pool=exp(-dot(at*vec2(12.,9.),at));
            float shade=1.-.53*smoothstep(.72,.92,paneUV.y)*step(.52,fract(room*49.));
            float spill=(.15+.57*top+.96*pool)*shade*corner;
            vec3 tint=mix(vec3(1.8,.81,.27),vec3(.78,1.06,1.28),smoothstep(.69,.95,fract(room*63.7)));
            totalEmissiveRadiance+=tint*(.23+.72*fract(room*121.3))*inside*spill*drape*(1.-.53*reflection);
          }`:`
          float curtain=fract(room*59.);
          float halfPane=mix(.43,1.,step(curtain, .23+.55*step(.5,paneUV.x)));
          float grazing=pow(1.-abs(dot(normal,normalize(vViewPosition))),3.);
          float ripple=.5+.5*sin(45.*paneUV.x+3.*room);
          float gauze=mix(1.,.42+.46*ripple,step(paneUV.x,curtain*.54));
          float lightwell=smoothstep(.14,.76,paneUV.y);
          diffuseColor.rgb*=mix(.16,.53+.4*lightwell*halfPane,inside)*gauze;
          totalEmissiveRadiance+=vec3(.03,.043,.064)*grazing*inside*(.3+.7*lightwell);
          if(room<emissive.r){
            float tint=fract(room*63.7);
            totalEmissiveRadiance+=mix(vec3(1.8,.81,.27),vec3(.78,1.06,1.28),
              smoothstep(.69,.95,tint))*(.14+.77*fract(room*121.3))
              *inside*halfPane*gauze*(.23+.84*paneUV.y+1.09*smoothstep(.75,.89,paneUV.y));
          }`}`);
    };
    mat.needsUpdate=true;
    restore.push(()=>{mat.onBeforeCompile=before;mat.customProgramCacheKey=key;mat.needsUpdate=true});
  }
  function fixture(mat,detail){
    const before=mat.onBeforeCompile,key=mat.customProgramCacheKey,tag=key.call(mat);
    mat.customProgramCacheKey=()=>tag+(detail?'/lamp-diffuser':'/lamp');
    mat.onBeforeCompile=function(shader,renderer){
      before.call(this,shader,renderer);
      shader.fragmentShader=shader.fragmentShader.replace('#include <emissivemap_fragment>',`
        #include <emissivemap_fragment>
        // Preserve the tint of coloured signal lamps on the original mesh.
        float front=abs(dot(normal,normalize(vViewPosition)));
        totalEmissiveRadiance*=diffuseColor.rgb*(.39+.61*front);
      `);
      if(!detail)return;
      // Soften only resolved lamps. Pinpoint lights and signals keep
      // their original energy and colour, including in the probe.
      shader.vertexShader='attribute vec2 paneCoord; varying vec2 lens;\n'+shader.vertexShader
        .replace('#include <project_vertex>','#include <project_vertex>\nlens=paneCoord;');
      shader.fragmentShader='varying vec2 lens;\n'+shader.fragmentShader.replace('#include <opaque_fragment>',`
        float footprint=fwidth(lens.y);
        float nearLamp=1.-smoothstep(.09,.23,footprint);
        vec2 d=lens*2.-1.;
        float core=exp(-dot(d*vec2(1.1,2.1),d));
        float peak=max(max(outgoingLight.r,outgoingLight.g),outgoingLight.b);
        float shoulder=(1.11+4.4*core)*(.27+.73*front);
        float factor=1./(1.+peak/shoulder);
        if(emissive.r>0.)outgoingLight*=mix(1.,factor,nearLamp);
        #include <opaque_fragment>`);
    };
    mat.needsUpdate=true;
    restore.push(()=>{mat.onBeforeCompile=before;mat.customProgramCacheKey=key;mat.needsUpdate=true});
  }
  function activate(){
    const shadow=sun.shadow;
    const original={fog:world.fog,environment:world.environment,environmentIntensity:world.environmentIntensity};
    const oldSky=dome.material,order=dome.renderOrder,bias=shadow.normalBias;
    const oldSun=sun.clone(),oldHemi=hemi.clone();
    restore.push(()=>{
      Object.assign(world,original);
      dome.material=oldSky;dome.renderOrder=order;
      sun.color.copy(oldSun.color);sun.intensity=oldSun.intensity;sun.position.copy(oldSun.position);
      sun.target.position.copy(oldSun.target.position);
      shadow.normalBias=bias;
      shadow.camera.copy(oldSun.shadow.camera);
      hemi.color.copy(oldHemi.color);hemi.groundColor.copy(oldHemi.groundColor);hemi.intensity=oldHemi.intensity;
    });
    // Run the procedural sky only for fragments still visible behind opaque models.
    dome.material=sky;dome.renderOrder=100;
    const fixtures=[],pos=new T.Vector3();
    const focus=new T.Vector3().fromArray(options.views?.[0]?.eye??center.toArray());
    for(const mesh of renderables){
      const items=mesh.userData.items,slot=items[0].row.material;
      const finish=options.finishes?.[slot]??slot;
      if(finish!=='windowLight'&&finish!=='lamp')continue;
      const mat=mesh.material;
      if(finish==='windowLight'||detail)frame(mesh.geometry);
      if(!bindings.has(mat)){
        bindings.set(mat,mesh);
        const original=mat.emissive.clone();
        restore.push(()=>mat.emissive.copy(original));
        if(finish==='windowLight'){pane(mat,detail);panes.push(mat)}
        else {fixture(mat,detail);emitters.push(mat)}
      }
      if(finish==='lamp'&&!options.lights){
        for(const item of items){
          // A city may have thousands of fixtures. Keep only four candidates.
          mesh.geometry.boundingBox.getCenter(pos).applyMatrix4(item.pose);
          const d=pos.distanceToSquared(focus);
          if(fixtures.length===4&&d>=fixtures[3].d)continue;
          fixtures.push({position:pos.toArray(),d});
          fixtures.sort((a,b)=>a.d-b.d);
          if(fixtures.length>4)fixtures.pop();
        }
      }
    }
    const selected=options.lights??fixtures;
    for(const {position,color='#ffbc79',intensity=14,distance=7} of selected){
      const lamp=new T.PointLight(color,0,distance);
      lamp.position.fromArray(position);world.add(lamp);lights.push({lamp,intensity});
    }
  }
  function set(period){
    if(period!==null&&(typeof period!=='string'||!Object.hasOwn(periods,period)))throw Error('lighting needs day, dusk or night');
    const wear=options.weathering;
    const nextDetail=!!wear&&typeof wear==='object'&&wear.legacy===undefined;
    if(period&&current&&nextDetail!==detail)set(null);
    detail=nextDetail;
    // Changing the print renderer swaps material instances even when the
    // period stays fixed. Restore old references, then bind the new ones.
    if(period&&current)for(const [mat,mesh] of bindings){
      if(mesh.material!==mat){set(null);break}
    }
    if(period===current)return;
    if(period===null){
      for(const {lamp} of lights){world.remove(lamp);lamp.dispose()}
      for(const reset of restore)reset();
      lights.length=restore.length=emitters.length=panes.length=0;
      bindings.clear();
      env.dispose();env=null;
    }else{
      if(!current)activate();
      const p=periods[period],dir=u.direction.value.fromArray(p.dir).normalize();
      for(const k of ['high','horizon','ground'])u[k].value.fromArray(new T.Color(p[k]).toArray());
      u.radiance.value.fromArray(p.disk);
      const focus=options.shadowFocus,r=focus?.radius??span*.507;
      const anchor=focus?new T.Vector3().fromArray(focus.center):center;
      sun.target.position.copy(anchor);
      sun.position.copy(anchor).addScaledVector(dir,r*3);
      sun.color.set(p.direct);sun.intensity=p.power;
      Object.assign(sun.shadow.camera,{left:-r,right:r,top:r,bottom:-r,near:r*.01,far:r*6});
      sun.shadow.camera.updateProjectionMatrix();sun.shadow.normalBias=r*.00046;
      hemi.color.set(p.fill);hemi.groundColor.set(p.bounce);hemi.intensity=p.ambient;
      if(world.fog)world.fog=options.hazeDistance?null:new T.FogExp2(p.fog,.78/Math.max(75,span));
      for(const mat of panes)mat.emissive.setScalar(p.lit*(options.windowDensity??.16));
      for(const {lamp,intensity} of lights)lamp.intensity=p.light*intensity;
      for(const mat of emitters)mat.emissive.setRGB(14,8,3.6).multiplyScalar(p.light);
      // Never bounce the previous period back into the next capture.
      world.environment=null;
      env?.dispose();
      if(options.reflectionProbe){
        const position=new T.Vector3().fromArray(options.reflectionProbe),original=dome.position.clone();
        dome.position.copy(position);gl.shadowMap.needsUpdate=true;
        const capture=()=>filter.fromScene(world,0,.03,camera.far,{size:128,position});
        try{env=lod&&detail?lod.capture(capture):capture()}
        finally{dome.position.copy(original)}
      }else env=filter.fromScene(skyOnly,0,.05,2,{size:128});
      world.environment=env.texture;
      world.environmentIntensity=p.ibl;
    }
    current=period;
    gl.shadowMap.needsUpdate=true;
  }
  return {set,dispose(){set(null);filter.dispose();sky.dispose()}};
}
