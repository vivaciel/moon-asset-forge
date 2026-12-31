// Use local metres so a moved/repeated object carries the same pattern.
// The dominant axis of the *face* is stable even on smooth meshes. Derive the
// tangent frame from those UVs; the original buffers need no UV or tangent.
function forgeCoatings(T,renderer,period,density,variation={value:0}){
  const textures=new Map();
  function mapsFor(name,weathering){
    const size=256;
    const maps=makeSurfaceMaps(name,size,weathering);
    for(const [key,bytes] of Object.entries(maps)){
      const texture=new T.DataTexture(bytes,size,size);
      if(key==='color')texture.colorSpace=T.SRGBColorSpace;
      texture.wrapS=texture.wrapT=T.RepeatWrapping;
      texture.magFilter=T.LinearFilter;
      texture.minFilter=T.LinearMipmapLinearFilter;
      texture.generateMipmaps=true;
      texture.anisotropy=Math.min(4,renderer.capabilities.getMaxAnisotropy());
      texture.needsUpdate=true;
      maps[key]=texture;
    }
    return maps;
  }
  return function coatMaterial(source,name,weathering,turns=0){
    if(!Object.hasOwn(forgeSurfaces,name))return {material:source};
    const m=source.clone(), wet=name==='wetConcrete';
    const edit=typeof weathering==='object';
    const control={value:0};
    m.userData.finish=name;
    if(name==='clearGlass'){m.transparent=true;m.depthWrite=false}
    const wall=forgeSurfaces[name].bays, tower=name==='curtainWall';
    const worn=(edit||weathering>0)&&['steel','concrete','chippedPaint','sheetMetal','paintedMetal'].includes(name);
    const shift=edit&&!wall&&!wet;
    const color={},normal={},orm={},wear={value:new T.Vector2()},relief={value:0};
    const gloss={value:0},glossEdge=edit&&(name==='sheetMetal'||name==='paintedMetal');
    const closeUp=edit&&['concrete','sheetMetal','apartments'].includes(name);
    // A material keeps its uniforms as the controls move. Share identical
    // maps and release old GPU textures when the last slot lets go of them.
    let current;
    function release(){
      const old=textures.get(current);
      if(--old.refs===0){
        for(const t of Object.values(old.maps))t.dispose();
        textures.delete(current);
      }
    }
    function update(next){
      if(name==='clearGlass'||name==='fabric')control.value=next.transmission??forgeSurfaces[name].transmission;
      if(name==='lightStrip')m.userData.stripPower=control.value=next.power??forgeSurfaces[name].power;
      const detail=edit&&forgeSurfaces[name].detail?next.detail??0:0;
      gloss.value=edit&&forgeSurfaces[name].gloss?next.gloss??0:0;
      const key=name+finishKey(name,next,true);
      if(key===current)return;
      if(current)release();
      if(!textures.has(key))textures.set(key,{maps:mapsFor(name,next),refs:0});
      const entry=textures.get(key);
      entry.refs++;
      current=key;
      color.value=entry.maps.color;normal.value=entry.maps.normal;orm.value=entry.maps.orm;
      if(edit)wear.value.set(next.age,next.spots);
      // Keep the original shader at zero, including its rounding. Compile
      // the extra panel/sill shading only at the boundary, never per tick.
      if(closeUp){
        if(!!relief.value!==!!detail)m.needsUpdate=true;
        relief.value=detail;
      }
    }
    update(weathering);
    m.customProgramCacheKey=()=>source.customProgramCacheKey()+'/pbr/'+name+'/'+(edit?'edit':weathering)
      +(relief.value?'/detail':'')+'/wrap/'+turns;
    m.onBeforeCompile=(shader,renderer)=>{
      source.onBeforeCompile.call(m,shader,renderer);
      Object.assign(shader.uniforms,{tileColor:color,tileNormals:normal,tileOrm:orm});
      if(edit)shader.uniforms.finishWear=wear;
      if(glossEdge)shader.uniforms.finishGloss=gloss;
      const close=relief.value>0;
      if(close)shader.uniforms.finishDetail=relief;
      shader.uniforms.facadeTime=period;
      if(wall)Object.assign(shader.uniforms,{windowDensity:density,facadeVariation:variation});
      shader.vertexShader='varying vec3 tilePos;\n'+shader.vertexShader.replace('#include <begin_vertex>',
        '#include <begin_vertex>\ntilePos=position;');
      if(shift)shader.vertexShader='attribute vec2 finishShift; varying vec2 tileShift;\n'+shader.vertexShader.replace(
        '#include <begin_vertex>', '#include <begin_vertex>\ntileShift=finishShift;');
      if(wall)shader.vertexShader='varying vec3 facadeBase;\n'+shader.vertexShader.replace(
        '#include <begin_vertex>', `#include <begin_vertex>
        facadeBase=instanceMatrix[3].xyz;`);
      if(worn){
        shader.vertexShader='attribute vec3 surfaceSize,surfaceLocal; varying vec3 halfBox,localBox;\n'+
          shader.vertexShader.replace('#include <begin_vertex>',`#include <begin_vertex>
            halfBox=surfaceSize*.5;localBox=surfaceLocal;`);
      }
      shader.fragmentShader=`
        ${edit?'uniform vec2 finishWear;':''}
        ${glossEdge?'uniform float finishGloss;':''}
        ${close?'uniform float finishDetail;':''}
        ${shift?'varying vec2 tileShift;':''}
        ${worn?'varying vec3 halfBox,localBox;':''}
        ${wall?'varying vec3 facadeBase;uniform float windowDensity,facadeVariation;':''}
        uniform float facadeTime;
        float facadeHash(vec3 q){
          vec3 a=fract(q*vec3(.1031,.11369,.13787));
          a+=dot(a,a.yzx+19.19);
          return fract((a.x+a.y)*a.z);
        }
        varying vec3 tilePos;
        float patina(vec2 p){
          vec2 ij=floor(p),t=fract(p);
          t=t*t*(3.-2.*t);
          vec3 a=vec3(ij,11.);
          return mix(mix(facadeHash(a),facadeHash(a+vec3(1,0,0)),t.x),
            mix(facadeHash(a+vec3(0,1,0)),facadeHash(a+vec3(1,1,0)),t.x),t.y);
        }
        uniform sampler2D tileColor,tileNormals,tileOrm;
        vec2 boxUV(vec3 p){
          vec3 n=cross(dFdx(p),dFdy(p)), a=abs(n);
          if(a.y>=max(a.x,a.z))return vec2(sign(n.y)*p.x,-p.z);
          if(a.x>=a.z)return vec2(-sign(n.x)*p.z,p.y);
          return vec2(sign(n.z)*p.x,p.y);
        }
      `+shader.fragmentShader.replace('#include <color_fragment>',`
        #include <color_fragment>
        vec2 tile=boxUV(tilePos)/${forgeSurfaces[name].meters.toFixed(5)};
        ${turns?`
          // A turned vessel wraps around local Y. Caps retain planar UVs.
          vec3 areaN=cross(dFdx(tilePos),dFdy(tilePos));
          if(length(areaN.xz)>1.e-5*abs(areaN.y)){
            tile.x=-atan(tilePos.z,tilePos.x)*${(turns/(Math.PI*2)).toFixed(9)};
            tile.y=tilePos.y/${forgeSurfaces[name].meters.toFixed(5)};
          }
        `:''}
        ${shift?'tile+=tileShift;':''}
        ${wall?`
          vec3 face=abs(cross(dFdx(tilePos),dFdy(tilePos)));
          bool cap=face.y>=max(face.x,face.z);
          if(cap)tile=vec2(.5/256.);
        `:''}
        ${turns?`
          vec2 tileDx=dFdx(tile),tileDy=dFdy(tile);
          // Avoid a mip and tangent discontinuity on the angular seam.
          tileDx.x-=round(tileDx.x);
          tileDy.x-=round(tileDy.x);
          vec4 coat=textureGrad(tileColor,tile,tileDx,tileDy);
          vec3 orm=textureGrad(tileOrm,tile,tileDx,tileDy).rgb;
        `:`
          vec4 coat=texture2D(tileColor,tile);
          vec3 orm=texture2D(tileOrm,tile).rgb;
        `}
        ${!worn?'':`
          // The second closest face is an exposed edge. A rounded corner
          // still has a finite distance. Rain runs down from the top seam.
          vec3 d=max(vec3(0.),halfBox-abs(localBox));
          float rim=min(min(max(d.x,d.y),max(d.y,d.z)),max(d.z,d.x));
          vec2 uv=boxUV(tilePos)${shift?'+tileShift':''};
          float grit=texture2D(tileNormals,uv*3.3).r-.5;
          float silt=patina(uv*138.);
          float amount=${edit?'finishWear.x':weathering.toFixed(4)};
          coat.rgb*=1.+amount*(.26*grit+.22*(silt-.5));
          orm.g=clamp(orm.g+.2*grit,.068,1.);
          float patchy=texture2D(tileColor,uv*1.77+vec2(.174,.48)).r;
          float detail=texture2D(tileNormals,uv*2.4).r-.5;
          float edgeDust=(1.-smoothstep(.005,.06,rim))*amount;
          ${name==='sheetMetal'?`
            // Narrow rolled edges catch a line of light. A broad panel
            // breaks up the sun reflection with soft directional wear.
            float lip=1.-smoothstep(.002,.023,rim);
            ${glossEdge?'float sheetRough=orm.g;':''}
            float film=patina(uv*vec2(19.,4.))*.63+.37*patina(uv*vec2(62.,12.));
            float haze=amount*(.14+.76*film);
            coat.rgb*=vec3(.91,.96,1.)*(.92-.32*haze+.16*lip);
            orm.g=mix(clamp(orm.g+.09+.21*haze,.2,.93),.31+.04*detail,lip);
            orm.b=mix(orm.b,.96,lip);
            ${close?`
            // The second sample runs at a different scale. Vary its
            // contribution across a wide panel to hide repeated marks.
            float polish=smoothstep(.16,.79,patina(uv*vec2(3.,2.))+.27*(film-.5));
            vec3 wiped=vec3(.91,.96,1.)*patchy*(.92-.32*haze);
            coat.rgb=mix(coat.rgb,wiped,finishDetail*(.16+.58*polish)*(1.-lip));
            float residue=finishWear.y*smoothstep(.34,.74,film+.17*silt)*edgeDust;
            coat.rgb*=1.+finishDetail*(.36*lip-.73*residue*(1.-lip)+.26*(film-.45));
            orm.g=mix(orm.g,.51+.15*(patchy-.7),.63*finishDetail*polish*(1.-lip));
            orm.g=max(.10,orm.g-finishDetail*(.06+.05*film));`:''}
            // The baked map already contains polished grain. Fade only
            // the additional haze from the preview's edge treatment.
            ${glossEdge?`if(finishGloss>0.)orm.g=mix(orm.g,min(orm.g,sheetRough),finishGloss);`:''}
          `:name==='chippedPaint'||name==='paintedMetal'?`
            float spots=.49*patina(uv*42.)+.28*patina(uv*120.)+.23*patina(uv*341.);
            ${edit?'float exposed=1.-smoothstep(.002,.043,rim);':''}
            float chip=${edit?`
              smoothstep(.59,.74,spots+.13*exposed+.08*detail+.12*finishWear.y)
              *exposed*min(1.,1.5*finishWear.y);`:
              'smoothstep(.61,.74,spots+.31*edgeDust-.11+.06*detail)*amount;'}
            coat.a*=1.-chip;
            ${name==='paintedMetal'?`
              coat.rgb=mix(coat.rgb,vec3(.43,.45,.49)+detail*.18,chip);
              orm.b=mix(orm.b,.96,chip);
              orm.g=mix(orm.g,.29+.11*amount${glossEdge?'-finishGloss*(.19+.08*amount)':''},chip);
            `:`
              coat.rgb=mix(coat.rgb,vec3(.33,.315,.28)+detail*.19,chip);
              coat.rgb*=mix(vec3(1.),vec3(.94,.73,.58),edgeDust*(1.-chip));
              orm.g=mix(orm.g,.87,chip);
            `}
          `:name==='steel'?`
            float rust=edgeDust*smoothstep(.17,.54,1.-patchy+.33*detail);
            ${edit?'rust*=finishWear.y;':''}
            coat.rgb=mix(coat.rgb,vec3(.25,.085,.034),rust);
            orm.b*=1.-rust;orm.g=mix(orm.g,.8,rust);
          `:`
            float rain=.48*patina(uv*vec2(11.,1.1))+.25*patina(uv*vec2(43.,1.6))
                +.16*patina(uv*vec2(4.,2.5))+.11*patina(uv*vec2(147.,14.));
            float drop=(1.-smoothstep(.14,.51,rain))*(1.-smoothstep(.0,2.3,halfBox.y-localBox.y));
            float wetBase=1.-smoothstep(.0,.33+patchy*.18,halfBox.y+localBox.y);
            float wallMask=1.-abs(normalize(cross(dFdx(tilePos),dFdy(tilePos))).y);
            float grime=amount*wallMask*clamp(.56*drop+.18*wetBase+.085*detail,0.,.86);
            ${close?`
            float dirt=finishDetail*finishWear.y*wallMask;
            grime+=dirt*(.59*drop+.60*wetBase)*smoothstep(.18,.8,.4*silt+.53*rain);
            grime=min(grime,.86);`:''}
            coat.rgb*=1.-grime*vec3(.91,.94,1.);
          `}
        `}
        diffuseColor.rgb=mix(vec3(1.),diffuseColor.rgb,coat.a)*coat.rgb*orm.r;
      `).replace('#include <normal_fragment_maps>',`
        #include <normal_fragment_maps>
        roughnessFactor=orm.g;
        metalnessFactor=orm.b;
        vec3 dx=dFdx(-vViewPosition),dy=dFdy(-vViewPosition);
        vec3 ax=cross(dy,normal),ay=cross(normal,dx);
        vec3 u=${turns?'ax*tileDx.x+ay*tileDy.x':'ax*dFdx(tile.x)+ay*dFdy(tile.x)'};
        vec3 v=ax*dFdx(tile.y)+ay*dFdy(tile.y);
        float strength=inversesqrt(max(1.e-28,max(dot(u,u),dot(v,v))));
        vec3 fine=${turns?'textureGrad(tileNormals,tile,tileDx,tileDy)':'texture2D(tileNormals,tile)'}.xyz*2.-1.;
        normal=normalize(normal*fine.z+strength*(u*fine.x+v*fine.y));
      `);
      if(wall)shader.fragmentShader=shader.fragmentShader.replace('#include <emissivemap_fragment>',`
        #include <emissivemap_fragment>
        vec3 facadeN=normalize(cross(dFdx(-vViewPosition),dFdy(-vViewPosition)));
        vec3 tileAxis=cross(dFdx(tilePos),dFdy(tilePos));
        vec2 count=vec2(${wall.toFixed(1)},4.);
        vec2 pixel=fwidth(tile)*count;
        if(!cap){
          vec3 ray=normalize(-vViewPosition);
          vec3 toWorld=(vec4(ray,0.)*viewMatrix).xyz;
          vec3 localAxis=sign(tileAxis);
          localAxis=abs(localAxis.x)>.5&&abs(face.x)>abs(face.z)?
            vec3(localAxis.x,0.,0.):vec3(0.,0.,localAxis.z);
          vec2 roomID=floor(tile*count);
          float seed=facadeHash(vec3(roomID,dot(floor(facadeBase*3.)+localAxis,vec3(1.7,3.,7.3))));
          float building=facadeHash(facadeBase);
          float cluster=facadeHash(vec3(floor(roomID.x/4.),roomID.y,building*73.));
          vec2 part=fract(tile*count);
          float glare=1.-smoothstep(.26,.50,orm.g);
          ${close?`
          // Resolve pits and narrow runs in nearby plaster without changing
          // the tile's window mask. Fade out before the wall is subpixel.
          float closeWall=finishDetail*(1.-smoothstep(.012,.036,max(pixel.x,pixel.y)));
          if(closeWall>0.&&glare<.05){
            vec2 wallUV=tile*${forgeSurfaces[name].meters.toFixed(5)};
            float grit=patina(wallUV*31.);
            float wash=patina(wallUV*vec2(16.,1.6));
            float leak=smoothstep(.51,.88,.67*wash+.33*grit)*finishWear.y;
            diffuseColor.rgb*=1.+closeWall*(.28*(grit-.5)-.84*leak);
          }`:''}
          float dusk=1.-abs(facadeTime-1.);
          float night=max(0.,facadeTime-1.);
          // Office floors are often leased and lit in groups. The floor
          // mask can switch off a whole band, including every room in it.
          float floorSeed=facadeHash(vec3(roomID.y,building*291.,17.));
          float chance=windowDensity*(.31*dusk+night);
          float blind=fract(41.2*seed);
          float occupied=0.;
          float energy=0.;
          ${tower?`
            float activeFloor=step(1.-chance*(.29+1.30*building),floorSeed);
            float lateDesk=step(1.-chance*.22,seed)*step(.32,cluster);
            occupied=max(lateDesk,activeFloor*step(.39,cluster)*step(.18,blind));
            float strip=smoothstep(.27,.38,part.y)*(1.-smoothstep(.71,.89,part.y));
            float coverage=mix(strip,.46,smoothstep(.15,.8,pixel.y));
            energy=(.40+.67*fract(39.*cluster))*(.57+.43*fract(12.1*seed))*coverage;
          `:`
            occupied=step(1.-chance*(.46+1.1*building),seed);
            energy=(.18+.92*fract(seed*87.))*(.50+.52*part.y);
          `}
          float hue=fract(cluster*67.+.16*blind);
          vec3 tint=mix(vec3(1.87,.99,.43),vec3(.64,.78,.89),smoothstep(.60,.87,hue));
          vec3 glazing=vec3(1.);
          if(facadeVariation>0.){
            // One glass colour per building. Faces and groups of vertical
            // bays catch different amounts of sky, even from a distance.
            vec3 lot=floor(facadeBase+.5);
            float style=facadeHash(lot+vec3(2.,7.,-3.));
            float side=facadeHash(lot+11.*localAxis);
            float span=2.+floor(style*4.);
            float run=tile.x*count.x/span;
            float stack=facadeHash(vec3(floor(run),side*91.,style*113.));
            vec3 glass=mix(vec3(.47,.97,1.37),vec3(1.46,1.,.68),smoothstep(.02,.98,fract(style*4.6)));
            float light=.08+1.09*style*style+.49*side+.46*stack;
            light*=.76+.55*smoothstep(-.16,.3,toWorld.y);
            // Fade small interior features before they become subpixel.
            // Blinds modulate existing light. Keep the same tenants lit.
            float detail=1.-smoothstep(.045,.30,max(pixel.x,pixel.y));
            float roll=part.y+.64*fract(seed*6.2);
            float cover=smoothstep(.91,.96,roll);
            float pane=mix(part.x,1.-part.x,step(.5,blind));
            float shade=1.-smoothstep(.14,.28,pane-.39*fract(31.*seed));
            float interior=(1.-.73*cover)*(1.-.72*shade);
            float transmission=mix(.88,.16+interior,detail);
            ${tower?`
            float edge=span*min(fract(run),1.-fract(run));
            float fin=1.-smoothstep(.035,.12+.45*pixel.x,edge);
            fin*=1.-smoothstep(.22,.95,pixel.x);
            light*=1.-.65*fin;
            float frame=1.-smoothstep(.018,.083+.43*pixel.x,min(part.x,1.-part.x));
            frame*=1.-smoothstep(.26,.68,pixel.x);
            transmission*=(1.-.89*frame)*mix(.018,1.47,smoothstep(.18,.53,fract(seed*13.)));
            `:''}
            tint*=mix(vec3(1.),mix(vec3(.66,.88,1.23),vec3(1.15,.96,.68),fract(seed*51.)),facadeVariation);
            energy*=mix(1.,transmission,facadeVariation);
            glazing=mix(glazing,glass*light*(1.-detail*.23*interior),facadeVariation);
            diffuseColor.rgb*=mix(vec3(1.),glazing,.24+.66*glare);
            roughnessFactor+=facadeVariation*glare*(.14*(1.-side)-.039);
          }
          float distant=1.-.31*smoothstep(210.,1240.,length(vViewPosition));
          totalEmissiveRadiance+=tint*occupied*glare*energy*distant;
          diffuseColor.rgb*=(.70+.30*blind)*(1.-.55*night);
          // Clear and shaded parts of the same glazing reflect the sky
          // differently. Use view incidence on the flat pane, not the trim.
          float rim=pow(1.-clamp(dot(-ray,facadeN),0.,1.),3.);
          float sheen=glare*(.37+rim)*(.55+.45*blind);
          totalEmissiveRadiance+=sheen*(glazing*mix(vec3(.064,.084,.112),vec3(.008,.013,.022),night));
          ${tower?`
          float fin=1.-smoothstep(0.,.16,min(part.x,1.-part.x));
          float ribbon=fract(tile.x*count.x*.25);
          float band=smoothstep(.37,.46,abs(ribbon-.5));
          diffuseColor.rgb*=.8+.18*fin+.21*band+.25*building;
          `:''}
          #if NUM_DIR_LIGHTS > 0
            vec3 R=reflect(ray,facadeN);
            vec3 L=directionalLights[0].direction;
            float alignment=length(R-L);
            float sun=exp(-alignment*5.5)+4.5*exp(-alignment*23.);
            float skyline=smoothstep(-.15,.3,toWorld.y);
            float haze=exp(-abs(toWorld.y)*10.);
            float mirror=glare*(.37+.95*fract(seed*22.7));
            totalEmissiveRadiance+=mirror*(glazing*(vec3(.09,.099,.12)*skyline*(1.-night)
              +dusk*vec3(1.,.43,.11)*sun*${tower?'2.25':'.62'}*(.6+.4*haze)));
          #endif
        }
      `);
      if(['clearGlass','interior','lightStrip'].includes(name))interiorShader(shader,name,control);
      // Translucent cloth scatters backlight through the weave. Unlike
      // glass, a closed cloth mesh stays opaque to the depth and ink passes.
      if(name==='fabric'){
        shader.uniforms.clothLight=control;
        shader.fragmentShader='uniform float clothLight;\n'+shader.fragmentShader.replace('#include <opaque_fragment>',`
          #if NUM_DIR_LIGHTS > 0
            float weavePass=clamp(.98+(coat.r-.8)*.75,.58,1.1);
            float behind=max(0.,dot(-normal,directionalLights[0].direction));
            float forward=pow(max(0.,dot(-normalize(vViewPosition),directionalLights[0].direction)),4.);
            outgoingLight+=diffuseColor.rgb*directionalLights[0].color*clothLight*
              (weavePass*(.035+.52*behind+.23*forward*behind));
          #endif
          #include <opaque_fragment>`);
      }
      if(name==='glass')shader.fragmentShader=shader.fragmentShader.replace('#include <emissivemap_fragment>',`
        #include <emissivemap_fragment>
        // A darker backing at normal incidence, a thin reflected sky
        // near grazing. The main reflection still comes from the probe.
        vec3 eye=normalize(vViewPosition);
        float rim=pow(1.-clamp(dot(eye,normal),0.,1.),4.);
        vec3 skyRay=(vec4(reflect(-eye,normal),0.)*viewMatrix).xyz;
        float skyPart=smoothstep(-.14,.16,skyRay.y);
        float day=1.-smoothstep(1.,2.,facadeTime);
        diffuseColor.rgb*=mix(.66,.26,rim);
        roughnessFactor=clamp(roughnessFactor+.07*(1.-rim),.08,.26);
        totalEmissiveRadiance+=mix(vec3(.003,.006,.012),vec3(.10,.135,.19),day)
            *skyPart*(.11+.73*rim);
      `);
      if(wet)shader.fragmentShader=shader.fragmentShader.replace('#include <opaque_fragment>',`
        #include <opaque_fragment>
        float pool=(1.-smoothstep(.12,.50,orm.g))*smoothstep(.93,.985,dot(normal,viewMatrix[1].xyz));
        if(pool>.01)gl_FragColor.a=3.+pool;
      `);
    };
    return {material:m,update,dispose(){release();m.dispose()}};
  };
}
