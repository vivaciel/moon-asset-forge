// Optional Three.js r174 layer. Import this module in an existing project, or
// use the inlined version in the offline inspector. The caller owns the scene,
// lighting, renderer and render targets. No geometry is copied or recolored.
export function createPrintLook(T, sceneBounds=null) {
  const fields = ['paper','ink','dark','wood','ground','leaf','red','gold','light','shade'];
  const defaults = {paper:'#f7f5ee', ink:'#271d33', shade:'#373457'};
  const u = {
    inkArt:{value:false}, inkSource:{value:-1}, inkBands:{value:0}, inkLine:{value:0}, inkRelief:{value:0},
    inkShadow:{value:0}, inkDots:{value:0}, inkGrain:{value:0},
    inkColors:{value:fields.map(()=>new T.Vector3())},
    inkSky:{value:[new T.Vector3(),new T.Vector3()]},
    inkRamp:{value:Array.from({length:8},()=>new T.Vector3())}, inkStops:{value:0},
    inkBounds:{value:new T.Vector3()}, inkAim:{value:new T.Vector3()},
    inkInv:{value:new T.Matrix4()}, inkStyled:{value:false}, inkCoarse:{value:false}
  };
  const weights=['blend','height','separation','brush','pigment','fiber','valley',
    'contact','edgeLight','haze','glow','defocus'];
  const param=k=>'ink'+k[0].toUpperCase()+k.slice(1);
  for(const key of weights)u[param(key)]={value:0};
  const bindings = new Map(), copies = new Map(), passes = new Set();
  let active=false, dirty=true, hasAim=false;

  // The inspector already owns the world bounds. Standalone callers can
  // supply a live Box3 or have one computed once from the bound meshes.
  function frame(){
    if(!sceneBounds&&!dirty)return;
    const box=sceneBounds||new T.Box3();
    if(!sceneBounds)for(const mesh of bindings.keys())box.expandByObject(mesh);
    if(box.isEmpty())return;
    const size=box.getSize(new T.Vector3());
    u.inkBounds.value.set(box.min.y,size.y,Math.max(1e-6,size.x,size.y,size.z));
    if(!hasAim)box.getCenter(u.inkAim.value);
    dirty=false;
  }

  // These are sRGB inks. Apply the same hue families and lightness order
  // as the static viewer, before scene illumination. Never use object names.
  const declarations = `
    uniform vec3 inkColors[10];
    uniform bool inkArt;
    uniform float inkSource,inkBands,inkShadow,inkDots,inkGrain,inkLine,inkRelief;
    uniform bool inkStyled, inkCoarse;
    uniform vec3 inkSky[2], inkRamp[8], inkBounds, inkAim;
    uniform mat4 inkInv;
    uniform float inkStops,${weights.map(param).join(',')};
    vec3 toPaper(vec3 rgb){return sRGBTransferOETF(vec4(max(rgb,vec3(0.)),1.)).rgb;}
    vec3 toLight(vec3 rgb){return sRGBTransferEOTF(vec4(clamp(rgb,0.,1.),1.)).rgb;}
    float paperNoise(vec2 xy){
      return fract(52.982*fract(dot(xy,vec2(.06711,.00584))))*2.-1.;
    }
    // Same integer permutation and bilinear lattice as the OBJ rasterizers.
    float inkHash(vec2 xy){
      ivec2 b=ivec2(xy)&ivec2(255);
      uint s=uint(b.x+256*b.y);
      s=(s^(s>>7u))*0x45d9f3bu;
      s=(s^(s>>16u))*0x45d9f3bu;
      return float(s^(s>>16u))/2147483648.-1.;
    }
    float inkNoise(vec2 xy){
      vec2 p=floor(xy), f=fract(xy);
      return mix(mix(inkHash(p),inkHash(p+vec2(1,0)),f.x),
                 mix(inkHash(p+vec2(0,1)),inkHash(p+1.),f.x),f.y);
    }
    vec2 inkFrame(mat4 view){
      float focus=-(view*vec4(inkAim,1.)).z;
      return vec2(focus,max(.001*inkBounds.z,focus*2.*inkInv[0][0]));
    }
  `;
  const palette = `
    vec3 printBlock(vec3 source){
      vec3 c=toPaper(source)*255.;
      float v=dot(c,vec3(.28,.58,.14));
      vec3 p=v>146.?inkColors[4]:inkColors[3];
      if(c.g>c.r*1.05||c.b>c.r*1.1)p=inkColors[5];
      if(c.r>165.&&c.r>c.g*1.95)p=inkColors[6];
      if(c.r>198.&&c.g>124.&&c.b<c.g*.62)p=inkColors[7];
      if(v<70.&&c.b<96.)p=inkColors[2];
      if(c.r>175.&&c.g>90.&&c.g<130.&&c.b<82.)p=mix(inkColors[3],inkColors[7],.54);
      if(v>211.)p=inkColors[8];
      vec3 toned=p*(.89+.13*clamp((v-72.)/90.,-.9,1.));
      if(inkSource>=0.) return toLight(mix(toned,c/255.,inkSource));
      return toLight(toned+.05*(c/255.-p));
    }
  `;
  // Evaluate dry brush, pigment and valley fog in object-space metres
  // transformed to world coordinates. A camera turn must not move the ink.
  const surface = `
    vec3 inkSurface(vec3 tone,vec3 p,float up,float tint,float fade){
      float dry=0.,pool=0.,deposit=0.,cloud=0.;
      float marks=max(inkBrush,inkPigment);
      vec3 q=p/inkBounds.z;
      if(marks>0.){
        vec2 uv=q.xy+vec2(.26,.17)*q.z;
        float fold=inkNoise(uv*vec2(19,16))+.28*inkNoise(uv*vec2(49,32));
        float drag=uv.x+.027*fold+.004*inkNoise(uv*vec2(90,72));
        dry=inkNoise(vec2(drag*294.,uv.y*26.))+.48*inkNoise(vec2(drag*836.,uv.y*119.));
        float vein=inkNoise(uv*vec2(54,168)+vec2(0,5.*fold));
        float slope=1.-.87*pow(up,5.);
        pool=slope*(.56*fold+.43*dry+.35*vein);
        deposit=slope*max(0.,1.-abs(dry+.22)*6.)*max(0.,vein+.43);
      }
      float h=(p.y-inkBounds.x)/max(.000001,inkBounds.y);
      if(inkStops>=2.){
        float w=fade;
        if(inkHeight>0.&&inkBounds.y>0.)
          w=mix(w,h,inkHeight)+inkPigment*(.143*pool+.054*dry);
        float s=clamp(w+inkSeparation*(up-.64),0.,1.)*(inkStops-1.);
        int i=min(int(s),6);
        vec3 layer=mix(inkRamp[i],inkRamp[i+1],s-float(i));
        tone=mix(tone,layer*(1.-inkHeight*.28*tint),inkBlend);
      }
      tone+=marks*(1.-.52*fade)*(.125*pool-.216*deposit);
      tone=mix(tone,inkColors[4],inkBrush*max(0.,.38-pool)*.38);
      if(inkValley>0.&&inkBounds.y>0.){
        float wind=inkNoise(q.xz*vec2(9,7));
        cloud=inkNoise(q.xz*vec2(19,46)+vec2(0,3.*wind))
          +.55*inkNoise(q.xz*vec2(53,112)+vec2(0,5.*wind))+.68*wind;
        float f=smoothstep(0.,1.,1.03-2.84*h+.21*cloud+.064*dry);
        float cover=.38+.62*up;
        float fog=inkValley*f*(.58+.38*cover+.04*fade)*(.59+.41*max(cover,fade));
        tone=mix(tone,inkColors[0]+(.047*cloud-.035),fog);
      }
      return tone;
    }
  `;
  const shade = `
    if(inkBands>0.){
      // Direct irradiance includes cast shadows. Separate it from albedo
      // so a dark surface still gets the same number of light bands.
      vec3 axis=vec3(.28,.58,.14);
      float direct=dot(reflectedLight.directDiffuse,axis)
        /max(.001,dot(diffuseColor.rgb,axis)*(1.-metalnessFactor));
      float steps=inkBands-1.;
      float screenBias=inkCoarse ? .072*(2.*mod(floor(gl_FragCoord.x)+floor(gl_FragCoord.y),2.)-1.) : 0.;
      float level=floor(clamp(direct*1.27,0.,1.)*steps+.5+screenBias)/steps;
      float dark=(1.-level)*inkShadow*.78;
      vec2 xy=gl_FragCoord.xy;
      float screen=cos(dot(xy,vec2(.88,.45)))+cos(dot(xy,vec2(-.45,.88)));
      dark*=1.+inkDots*smoothstep(.48,.82,screen);
      vec3 lit=toPaper(diffuseColor.rgb)*(1.06-.89*dark)+inkColors[9]*(.71*dark);
      if(inkStyled){
        #ifndef INK_KEEP
          vec3 p=cameraPosition-(vec4(vViewPosition,0.)*viewMatrix).xyz;
          float up=max(0.,(vec4(normal,0.)*viewMatrix).y);
          vec2 frame=inkFrame(viewMatrix);
          float fade=clamp(.5+1.6*(vViewPosition.z-frame.x)/frame.y,0.,1.);
          lit=inkSurface(lit,p,up,dark,fade);
        #endif
        float rim=pow(1.-clamp(abs(dot(normal,normalize(vViewPosition))),0.,1.),3.);
        lit=mix(lit,vec3(1.),inkEdgeLight*rim*(.25+.75*level));
      }
      outgoingLight=toLight(lit)+min(totalSpecular*.11,vec3(.065))+totalEmissiveRadiance;
    }
  `;
  function variant(source, keep) {
    const key = source.uuid + '/' + keep;
    if (copies.has(key)) return copies.get(key);
    const copy = source.clone();
    copy.customProgramCacheKey=()=>source.customProgramCacheKey()+'/print-v1/'+keep;
    copy.onBeforeCompile=(shader, renderer)=>{
      source.onBeforeCompile.call(copy,shader,renderer);
      const color='#include <color_fragment>', output='#include <opaque_fragment>';
      if (!shader.fragmentShader.includes(color) || !shader.fragmentShader.includes(output))
        throw Error('Expected a standard Three.js r174 color and lighting shader');
      Object.assign(shader.uniforms,u);
      shader.fragmentShader=(keep?'#define INK_KEEP\n':'')+declarations+palette+surface+shader.fragmentShader
        .replace(color,keep ? color : color+'\nif(inkArt) diffuseColor.rgb=printBlock(diffuseColor.rgb);')
        // On the opaque HDR target, alpha below 1 marks foliage and 2
        // protects against blur. The final pass stays fully opaque.
        .replace(output,shade+'\n'+output+`
          #ifdef INK_COVER
            gl_FragColor.a=1.-.8*INK_COVER;
          #endif
        `+(keep?'\nif(inkDefocus>0.)gl_FragColor.a=2.;':''))
        .replace('#include <fog_fragment>','if(!inkStyled){\n#include <fog_fragment>\n}');
    };
    copies.set(key,copy);
    return copy;
  }
  function bind(mesh, keep=false) {
    if(bindings.has(mesh)) throw Error('Mesh already bound');
    const base=mesh.material;
    const list=Array.isArray(base)?base:[base];
    if(!list.length || list.some(m=>!m?.isMeshStandardMaterial||m.isMeshPhysicalMaterial||m.transparent))
      throw Error('Expected opaque MeshStandardMaterial slots');
    const flags=Array.isArray(keep)?keep:list.map(()=>keep);
    if(flags.length!==list.length || flags.some(k=>typeof k!=='boolean'))
      throw Error('Expected a boolean or one flag per material slot');
    const variants=list.map((m,i)=>variant(m,flags[i]));
    const print=Array.isArray(base)?variants:variants[0];
    bindings.set(mesh,{base,print});
    dirty=true;
    if(u.inkStyled.value&&!sceneBounds)frame();
    if(active) mesh.material=print;
  }
  function set(art=null, render=null) {
    const colors=art?.palette ?? art, settings=render?.settings ?? render ?? art?.print?.settings;
    const values=fields.map(k=>colors ? colors[k] : defaults[k] || '#000000');
    if(values.some(v=>typeof v!=='string'||!/^#[0-9a-f]{6}$/i.test(v)))
      throw Error('Expected a complete #RRGGBB palette');
    const lighting=['shadow','line','grain','dots'];
    if(settings?.relief!==undefined) lighting.push('relief');
    if(settings && (!Number.isInteger(settings.bands)||settings.bands<2||settings.bands>8||
      lighting.some(k=>!Number.isFinite(settings[k])||settings[k]<0||settings[k]>1)))
      throw Error('Invalid print settings');
    const style=art?.print;
    const ramp=style?.layers??[], sky=style?.sky??[values[0],values[0]];
    if(!Array.isArray(sky)||sky.length!==2||!Array.isArray(ramp)||ramp.length===1||ramp.length>8||
      [...sky,...ramp].some(c=>!/^#[0-9a-f]{6}$/i.test(c))||
      [...weights,'source'].some(k=>style?.[k]!==undefined&&(!Number.isFinite(style[k])||style[k]<0||style[k]>1))||
      (style?.pixel!==undefined&&(!Number.isInteger(style.pixel)||style.pixel<2||style.pixel>16)))
      throw Error('Invalid print surface settings');
    function assign(target,inks){
      inks.forEach((c,i)=>{
        const value=parseInt(c.slice(1),16);
        target.value[i].set(value>>16,(value>>8)&255,value&255).multiplyScalar(1/255);
      });
    }
    assign(u.inkColors,values);assign(u.inkRamp,ramp);assign(u.inkSky,sky);
    u.inkStyled.value=!!style;
    if(style)frame();
    u.inkStops.value=ramp.length;
    u.inkCoarse.value=!!style?.pixel;
    for(const key of weights)u[param(key)].value=style?.[key]??0;
    u.inkSource.value=art?.print?.source??-1;
    u.inkArt.value=!!colors && u.inkSource.value!==1;
    u.inkBands.value=settings?.bands??0;
    u.inkLine.value=settings?.line??0;
    u.inkRelief.value=settings?.relief??0;
    u.inkDots.value=settings?.dots??0;
    u.inkGrain.value=settings?.grain??0;
    u.inkShadow.value=settings?.shadow??0;
    active=!!(colors||settings);
    for(const [mesh,{base,print}] of bindings) {
      if(Array.isArray(base)) base.forEach((m,i)=>{print[i].wireframe=m.wireframe});
      else print.wireframe=base.wireframe;
      mesh.material=active?print:base;
    }
    return active;
  }
  // Plug into the host's existing full-screen pass. The input texture is
  // linear, with an ordinary perspective depth texture, no logarithmic Z.
  function post(target, camera, aim=null, waterShader='') {
    if(aim){u.inkAim.value=aim;hasAim=true}
    u.inkInv.value=camera.projectionMatrixInverse;
    const pass=new T.ShaderMaterial({
      uniforms:{...u, printImage:{value:target.texture}, printDepth:{value:target.depthTexture},
        printView:{value:camera.matrixWorldInverse}},
      depthTest:false, depthWrite:false,
      vertexShader:'varying vec2 uv0;void main(){uv0=uv;gl_Position=vec4(position.xy,0.,1.);}',
      fragmentShader:declarations+`
        uniform sampler2D printImage,printDepth;
        uniform mat4 printView;
        ${waterShader}
        varying vec2 uv0;
        float distanceAt(vec2 st) {
          float z=texture2D(printDepth,st).r*2.-1.;
          return 1./(z*inkInv[2][3]+inkInv[3][3]);
        }
        vec3 atPoint(vec2 st,float z){
          return vec3((2.*st-1.)*vec2(inkInv[0][0],inkInv[1][1]),-1.)*z;
        }
        vec3 sky(vec2 st){
          vec2 q=st*2.-1.;
          return mix(inkColors[0],q.y>0.?inkSky[0]:inkSky[1],q.y*q.y)
            +(inkSky[0]-inkColors[0])*.24*q.x*q.x*(1.-q.y*q.y);
        }
        float paper(vec2 uv,float fade){
          float light=0.;
          if(inkFiber>0.){
            float flecks=inkNoise(uv*vec2(521,514))+.6*inkNoise(uv*vec2(1251,1148));
            float thread=inkNoise(uv*vec2(14,570))+inkNoise(uv*vec2(622,21));
            light=inkFiber*(22.*flecks+10.*thread+11.*inkNoise(uv*vec2(22,33))+8.*inkNoise(uv*vec2(86,62)));
          }
          if(inkHaze>0.){
            float fog=inkNoise(uv*vec2(6,2))+.31*inkNoise(uv*vec2(16,7))+.13*inkNoise(uv*vec2(31,19));
            vec2 d=uv-vec2(.63,.41);
            light+=inkHaze*(47.*fog-171.*dot(d,d)+12.*inkNoise(uv*vec2(841,822)))*fade*fade;
          }
          return light/255.;
        }
        float contact(vec2 st,vec2 texel,vec3 pos,vec3 normal,float pixel){
          float total=0.;
          vec2 arm=vec2(1.,0.);
          for(int i=0;i<16;i++){
            float r=1./(i<8?380.:120.);
            vec2 q=st+floor(arm*r/texel.x+.5)*texel;
            vec3 d=atPoint(q,distanceAt(q))-pos;
            total+=max(0.,dot(normal,d)/max(pixel,length(d))-.06)*max(0.,1.-abs(d.z)*45.*texel.x/pixel);
            arm=mat2(.7071,.7071,-.7071,.7071)*arm;
          }
          return min(1.,total*.2);
        }
        // Only include visible lights. Keep the near silhouettes sharp
        // and exclude them from the far field's colour samples.
        vec3 optics(vec3 color,vec2 st,vec2 texel,vec2 frame,float z,bool keep){
          float blur=keep?0.:inkDefocus*clamp(((z-frame.x)/frame.y-.08)*7.,0.,1.);
          if(blur<=0.&&inkGlow<=0.)return color;
          vec2 arm=vec2(1.,0.)*texel/texel.x;
          vec3 total=vec3(0.);
          float count=0.,shine=0.;
          for(int i=0;i<24;i++){
            float f=(float(i)+.5)/24.;
            if(blur>0.){
              vec2 q=st+arm*(sqrt(f)*inkDefocus/125.);
              float d=distanceAt(q);
              vec4 tap=texture2D(printImage,q);
              if(d>frame.x+.08*frame.y&&tap.a<1.5){
                total+=texture2D(printDepth,q).r>=.999999?sky(q):toPaper(tap.rgb);
                count+=1.;
              }
            }
            if(inkGlow>0.){
              vec2 q=st+arm*(.001+.036*f*f);
              if(texture2D(printDepth,q).r<.999999){
                vec3 lit=toPaper(texture2D(printImage,q).rgb);
                shine+=clamp((lit.r+lit.g-1.33)*2.55,0.,1.);
              }
            }
            arm=mat2(-.73737,.67549,-.67549,-.73737)*arm;
          }
          if(count>0.)color=mix(color,total/count,blur);
          return color+vec3(1.,.93,.82)*(inkGlow*shine/32.);
        }
        void main(){
          vec2 texel=1./vec2(textureSize(printDepth,0));
          vec2 st=inkCoarse?(floor(uv0/texel)+.5)*texel:uv0;
          vec3 color=sky(st);
          float z=distanceAt(st);
          vec3 pos=atPoint(st,z);
          vec3 normal=cross(dFdx(pos),dFdy(pos));
          normal/=max(1e-12,length(normal));
          vec2 frame=inkFrame(printView);
          bool hit=texture2D(printDepth,st).r<.999999;
          bool keep=false;
          if(hit){
            vec4 sampleColor=texture2D(printImage,st);
            ${waterShader?'sampleColor=bank(sampleColor,pos,printImage,printDepth,inkInv,printView);':''}
            color=toPaper(sampleColor.rgb);
            keep=sampleColor.a>1.5;
            float canopy=clamp((1.-sampleColor.a)*1.25,0.,1.);
            float pixel=max(.000001,z*texel.y*2.*inkInv[1][1]);
            if(inkContact>0.)color*=1.-inkContact*(1.-.84*canopy)*contact(st,texel,pos,normal,pixel);
            if(inkLine>0.||inkRelief>0.){
              float edge=0.,rim=0.;
              for(int i=0;i<4;i++){
                float a=float(i)*.785398;
                vec2 axis=vec2(cos(a),sin(a));
                vec2 d=inkCoarse?floor(axis+.5)*texel:axis*texel*1.25;
                float front=(distanceAt(st+d)-z)/pixel;
                float back=(distanceAt(st-d)-z)/pixel;
                float gap=max(front,back);
                float crease=abs(front+back);
                float mark=smoothstep(.85,3.,crease)*smoothstep(.2,3.6,gap);
                // Ink the silhouette, not the depth step of every little leaf.
                mark*=1.-.95*canopy*(1.-smoothstep(86.,156.,gap));
                // Painted foliage has its own edge marks (mask zero).
              if(sampleColor.a==0.)mark*=.18;
              edge=max(edge,mark);
                if(inkRelief>0.){
                  // UV y points up, unlike image rows in the OBJ viewer.
                  float value=mark*sign(front-back)*dot(axis,vec2(-.55,.83));
                  if(abs(value)>abs(rim))rim=value;
                }
              }
              if(inkRelief>0.){
                float light=dot(clamp(color,0.,1.),vec3(.28,.58,.14));
                float accent=inkRelief*rim;
                color=mix(color,vec3(1.),max(0.,accent)*(.36+.64*light));
                color*=1.+.54*min(0.,accent);
              }
              edge*=1.-inkBrush*(.52+.38*inkNoise(st*vec2(520,150)));
              if(inkLine>0.)color=mix(color,inkColors[1],inkLine*edge);
            }
          }
          if(inkStyled){
            color=optics(color,st,texel,frame,z,keep);
            float fade=hit?clamp(.5+1.6*(z-frame.x)/frame.y,0.,1.):1.;
            color+=paper(vec2(st.x,(1.-st.y)*texel.x/texel.y),fade);
          }
          color+=inkGrain*(inkStyled?inkHash(floor(st/texel)):paperNoise(gl_FragCoord.xy));
          gl_FragColor=vec4(toLight(color),1.);
          #include <colorspace_fragment>
        }`
    });
    passes.add(pass);
    return pass;
  }
  function dispose() {
    for(const [mesh,{base,print}] of bindings) if(mesh.material===print) mesh.material=base;
    for(const mat of copies.values()) mat.dispose();
    for(const pass of passes) pass.dispose();
    bindings.clear();copies.clear();passes.clear();
  }
  return {bind,set,post,variant,dispose};
}
