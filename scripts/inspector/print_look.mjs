// Optional Three.js r174 layer. Import this module in an existing project, or
// use the inlined version in the offline inspector. The caller owns the scene,
// lighting, renderer and render targets. No geometry is copied or recolored.
export function createPrintLook(T) {
  const fields = ['paper','ink','dark','wood','ground','leaf','red','gold','light','shade'];
  const defaults = {paper:'#f7f5ee', ink:'#271d33', shade:'#373457'};
  const u = {
    inkArt:{value:false}, inkSource:{value:-1}, inkBands:{value:0}, inkLine:{value:0}, inkRelief:{value:0},
    inkShadow:{value:0}, inkDots:{value:0}, inkGrain:{value:0},
    inkColors:{value:fields.map(()=>new T.Vector3())}
  };
  const bindings = new Map(), copies = new Map(), passes = new Set();
  let active = false;

  // These are sRGB inks. Apply the same hue families and lightness order
  // as the static viewer, before scene illumination. Never use object names.
  const declarations = `
    uniform vec3 inkColors[10];
    uniform bool inkArt;
    uniform float inkSource,inkBands,inkShadow,inkDots,inkGrain,inkLine,inkRelief;
    vec3 toPaper(vec3 rgb){return sRGBTransferOETF(vec4(max(rgb,vec3(0.)),1.)).rgb;}
    vec3 toLight(vec3 rgb){return sRGBTransferEOTF(vec4(clamp(rgb,0.,1.),1.)).rgb;}
    float paperNoise(vec2 xy){
      return fract(52.982*fract(dot(xy,vec2(.06711,.00584))))*2.-1.;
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
  const shade = `
    if(inkBands>0.){
      // Direct irradiance includes cast shadows. Separate it from albedo
      // so a dark surface still gets the same number of light bands.
      vec3 axis=vec3(.28,.58,.14);
      float direct=dot(reflectedLight.directDiffuse,axis)
        /max(.001,dot(diffuseColor.rgb,axis)*(1.-metalnessFactor));
      float steps=inkBands-1.;
      float level=floor(clamp(direct*1.27,0.,1.)*steps+.5)/steps;
      float dark=(1.-level)*inkShadow*.78;
      vec2 xy=gl_FragCoord.xy;
      float screen=cos(dot(xy,vec2(.88,.45)))+cos(dot(xy,vec2(-.45,.88)));
      dark*=1.+inkDots*smoothstep(.48,.82,screen);
      vec3 lit=toPaper(diffuseColor.rgb)*(1.06-.89*dark)+inkColors[9]*(.71*dark);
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
      shader.fragmentShader=declarations+palette+shader.fragmentShader
        .replace(color,keep ? color : color+'\nif(inkArt) diffuseColor.rgb=printBlock(diffuseColor.rgb);')
        .replace(output,shade+'\n'+output);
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
    if(active) mesh.material=print;
  }
  function set(art=null, render=null) {
    const colors=art?.palette ?? art, settings=render?.settings ?? render ?? art?.print?.settings;
    const values=fields.map(k=>colors ? colors[k] : defaults[k] || '#000000');
    if(values.some(v=>typeof v!=='string'||!/^#[0-9a-f]{6}$/i.test(v)))
      throw Error('Expected a complete #RRGGBB palette');
    const weights=['shadow','line','grain','dots'];
    if(settings?.relief!==undefined) weights.push('relief');
    if(settings && (!Number.isInteger(settings.bands)||settings.bands<2||settings.bands>8||
      weights.some(k=>!Number.isFinite(settings[k])||settings[k]<0||settings[k]>1)))
      throw Error('Invalid print settings');
    values.forEach((c,i)=>{
      const value=parseInt(c.slice(1),16);
      u.inkColors.value[i].set(value>>16,(value>>8)&255,value&255).multiplyScalar(1/255);
    });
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
  function post(target, camera) {
    const pass=new T.ShaderMaterial({
      uniforms:{...u, printImage:{value:target.texture}, printDepth:{value:target.depthTexture},
        printInverse:{value:camera.projectionMatrixInverse}},
      depthTest:false, depthWrite:false,
      vertexShader:'varying vec2 uv0;void main(){uv0=uv;gl_Position=vec4(position.xy,0.,1.);}',
      fragmentShader:declarations+`
        uniform sampler2D printImage,printDepth;
        uniform mat4 printInverse;
        varying vec2 uv0;
        float distanceAt(vec2 st) {
          float z=texture2D(printDepth,st).r*2.-1.;
          return 1./(z*printInverse[2][3]+printInverse[3][3]);
        }
        void main(){
          vec2 texel=1./vec2(textureSize(printDepth,0));
          vec3 color=inkColors[0];
          if(texture2D(printDepth,uv0).r<.999999){
            color=toPaper(texture2D(printImage,uv0).rgb);
            if(inkLine>0.||inkRelief>0.){
              float z=distanceAt(uv0);
              float pixel=max(.000001,z*texel.y*2.*printInverse[1][1]);
              float edge=0.,rim=0.;
              for(int i=0;i<4;i++){
                float a=float(i)*.785398;
                vec2 axis=vec2(cos(a),sin(a));
                vec2 d=axis*texel*1.25;
                float front=(distanceAt(uv0+d)-z)/pixel;
                float back=(distanceAt(uv0-d)-z)/pixel;
                float gap=max(front,back);
                float crease=abs(front+back);
                float mark=smoothstep(.85,3.,crease)*smoothstep(.2,3.6,gap);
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
              if(inkLine>0.)color=mix(color,inkColors[1],inkLine*edge);
            }
          }
          color+=inkGrain*paperNoise(gl_FragCoord.xy);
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
  return {bind,set,post,dispose};
}
