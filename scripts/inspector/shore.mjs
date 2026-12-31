// Rasterise the actual pack once, in metres. Water tiles share one field, so
// crossing a zone boundary doesn't introduce a second surf line or a new UV.
function shoreField(T, batches, flow) {
  const water = mesh => mesh.material.userData.nature === 'shallows';
  const area = new T.Box3();
  for (const mesh of batches) if (water(mesh)) {
    for (const {pose} of mesh.userData.items)
      area.union(mesh.geometry.boundingBox.clone().applyMatrix4(pose));
  }
  if (area.isEmpty()) return null;

  const span = area.getSize(new T.Vector3());
  const step = Math.max(.015, Math.max(span.x, span.z) / 896);
  const w = Math.ceil(span.x / step) + 4, h = Math.ceil(span.z / step) + 4;
  const left = area.min.x - 2*step, back = area.min.z - 2*step;
  const level = new Float32Array(w*h).fill(-Infinity);
  const depth = new Float32Array(w*h).fill(3);
  // Scratch for the first face above water in a single instance. Reuse this
  // storage for the distance transform once the waterline has been found.
  const ceiling = new Float32Array(w*h).fill(Infinity);
  const box = new T.Box3(), point = new T.Vector3();

  function project(mesh, pose, surface) {
    const geo = mesh.geometry;
    box.copy(geo.boundingBox).applyMatrix4(pose);
    if (box.min.y > area.max.y + .002 || box.max.y < area.min.y - 3 ||
        box.max.x < left || box.min.x > area.max.x ||
        box.max.z < back || box.min.z > area.max.z) return;
    const attr = geo.attributes.position, ids = geo.index.array;
    let first=h, last=-1;
    const handedness=pose.determinant()<0 ? -1 : 1;
    const xyz = new Float32Array(3*attr.count);
    for (let i=0; i<attr.count; ++i) {
      const p = point.fromBufferAttribute(attr, i).applyMatrix4(pose);
      xyz[3*i] = (p.x-left)/step-.5;
      xyz[3*i+1] = p.y;
      xyz[3*i+2] = (p.z-back)/step-.5;
    }
    for (let i=0; i<ids.length; i+=3) {
      const a=3*ids[i], b=3*ids[i+1], c=3*ids[i+2];
      const x=xyz[a], z=xyz[a+2], y=xyz[a+1];
      const bx=xyz[b]-x, bz=xyz[b+2]-z, cx=xyz[c]-x, cz=xyz[c+2]-z;
      const det=bx*cz-bz*cx;
      if (Math.abs(det)<1e-7) continue;
      const x0=Math.max(0,Math.ceil(x+Math.min(0,bx,cx)));
      const x1=Math.min(w-1,Math.floor(x+Math.max(0,bx,cx)));
      const z0=Math.max(0,Math.ceil(z+Math.min(0,bz,cz)));
      const z1=Math.min(h-1,Math.floor(z+Math.max(0,bz,cz)));
      for (let j=z0; j<=z1; ++j) for (let k=x0; k<=x1; ++k) {
        const u=((k-x)*cz-(j-z)*cx)/det, v=((j-z)*bx-(k-x)*bz)/det;
        if (u<-.00001 || v<-.00001 || u+v>1.00001) continue;
        const at=j*w+k, top=y+u*(xyz[b+1]-y)+v*(xyz[c+1]-y);
        if (surface) level[at]=Math.max(level[at],top);
        else if (box.min.y<=level[at]+.002) {
          const rise=top-level[at];
          const underside=det*handedness>0;
          if (rise<=0 || (underside && rise<=.002)) depth[at]=Math.min(depth[at],-rise);
          else if (rise<Math.abs(ceiling[at])) {
            // Exiting through a top face means land. Entering through an
            // underside means air below a flared bow or overhanging ledge.
            ceiling[at]=underside ? rise : -rise;
            first=Math.min(first,j);
            last=Math.max(last,j);
          }
        }
      }
    }
    if (last<first) return;
    const start=Math.max(0,Math.floor((box.min.x-left)/step)-1);
    const end=Math.min(w,Math.ceil((box.max.x-left)/step)+1);
    for (let z=first; z<=last; z++) for (let i=z*w+start; i<z*w+end; i++) {
      if (ceiling[i]<0) depth[i]=Math.min(depth[i],ceiling[i]);
      ceiling[i]=Infinity;
    }
  }
  for (const pass of [true,false]) for (const mesh of batches) {
    if (water(mesh)!==pass || mesh.material.userData.nature==='water') continue;
    for (const {pose} of mesh.userData.items) project(mesh,pose,pass);
  }

  // Find zero crossings between samples. A missing bed next to a post is a
  // vertical contact, not a three-metre slope. Ignore open water boundaries.
  const distance = ceiling.fill(3);
  const neighbor=(i,j)=>Math.abs(level[i]-level[j])<=.01 ? distance[j] : Infinity;
  for (let z=1; z<h-1; z++) for (let x=1; x<w-1; x++) {
    const i=z*w+x;
    if (!Number.isFinite(level[i])) continue;
    for (const j of [i+1,i+w]) {
      if (Math.abs(level[i]-level[j])>.01 || (depth[i]>0)===(depth[j]>0)) continue;
      const t=Math.abs(depth[i]-depth[j])>.12 ? .5 : depth[i]/(depth[i]-depth[j]);
      distance[i]=Math.min(distance[i],step*t);
      distance[j]=Math.min(distance[j],step*(1-t));
    }
  }
  for (const s of [1,-1]) for (let r=1; r<h-1; ++r) for (let k=1; k<w-1; ++k) {
    const i=s>0 ? r*w+k : (h-1-r)*w+w-1-k;
    if (!Number.isFinite(level[i])) continue;
    const j=i-s*w;
    distance[i]=Math.min(distance[i],step+Math.min(neighbor(i,i-s),neighbor(i,j)),
      Math.SQRT2*step+Math.min(neighbor(i,j-1),neighbor(i,j+1)));
  }
  // A single linearly filtered RGBA8 sample. Signed depth, signed distance,
  // real seabed coverage and water mask. No float-texture extension needed.
  const bytes=new Uint8ClampedArray(w*h*4);
  for (let i=0; i<depth.length; i++) {
    const wet=depth[i]>0;
    bytes[i*4]=64+80*depth[i];
    bytes[i*4+1]=64+80*(wet?distance[i]:-distance[i]);
    bytes[i*4+2]=wet && depth[i]<2.3 ? 255 : 0;
    bytes[i*4+3]=Number.isFinite(level[i]) ? 255 : 0;
  }
  const map=new T.DataTexture(new Uint8Array(bytes.buffer),w,h);
  map.minFilter=map.magFilter=T.LinearFilter;
  map.needsUpdate=true;
  // Follow the long axis of a channel unless the author sets X/Z m/s.
  const stream = flow ?? (span.z>span.x ? [-.035,.24] : [.24,-.035]);
  return {stream:{value:new T.Vector2(...stream)}, shoreMap:{value:map}, shoreRect:{value:new T.Vector4(left,back,w*step,h*step)},
          tideTime:{value:0}};
}

// Both materials evaluate the same advancing and retreating front. A broad
// shoal can take a rolling breaker. A vertical wall gets only a thin collar.
const tideGLSL=`
  uniform sampler2D shoreMap;
  uniform vec4 shoreRect;
  uniform float tideTime;
  uniform vec2 stream;
  vec4 readCoast(vec2 q){
    vec4 field=texture2D(shoreMap,(q-shoreRect.xy)/shoreRect.zw);
    field.rg=(field.rg*255.-64.)/80.;
    return field;
  }
  float tidePhase(vec2 q){
    return .25*tideTime+.32*n2(q*.56)+.087*n2(q*1.8);
  }
  float swash(vec2 q){
    return .5+.5*cos(6.2831853*tidePhase(q));
  }
  // Remove the component flowing into a bank. Fade between two sets of
  // advected detail so eddies near a post never stretch indefinitely.
  vec2 flowAt(vec2 q,float d){
    vec2 dx=vec2(.052,0.);
    vec2 n=vec2(readCoast(q+dx).g-readCoast(q-dx).g,
                readCoast(q+dx.yx).g-readCoast(q-dx.yx).g);
    n/=max(length(n),.035);
    float bank=1.-smoothstep(.01,.38,d);
    return (stream-n*dot(stream,n)*bank)*(1.+.35*bank);
  }
  float foamGrain(vec2 q,vec2 velocity,float t){
    float a=fract(t*.62),b=fract(a+.5);
    vec2 uv=q-stream*t;
    vec2 warp=(velocity-stream)/.62;
    return mix(n2((uv-warp*(a-.5))*16.),n2((uv-warp*(b-.5))*16.),abs(2.*a-1.));
  }
`;
const wetSand=`
  vec4 coast=readCoast(p.xz);
  float wash=swash(p.xz);
  float fringe=coast.g+.085*n2(p.xz*6.)+.19*wash;
  float wetness=smoothstep(-.38,.015,fringe)*coast.a*(1.-smoothstep(.06,.21,-coast.r));
  diffuseColor.rgb*=mix(vec3(1.),vec3(.64,.54,.49),wetness);
  roughnessFactor=mix(roughnessFactor,.37,wetness);
  float film=coast.g+.155*wash+.052*(n2(p.xz*11.+.25*tideTime)-.5);
  float runup=wetness*(1.-smoothstep(.02,.072,-coast.r));
  diffuseColor.rgb=mix(diffuseColor.rgb,vec3(.49,.73,.59),
    .83*runup*smoothstep(-.018,.02,film));
  float froth=smoothstep(.30,.78,n2(p.xz*24.-stream*tideTime*12.));
  diffuseColor.rgb+=vec3(.44,.51,.59)*runup*froth*(1.-smoothstep(.005,.051,abs(film)));
`;
const tideSurface=`
  #if NUM_DIR_LIGHTS > 0
  {
    vec2 q=atScene.xz;
    vec4 coast=readCoast(q);
    float d=max(0.,coast.g);
    float t=tideTime;
    float wash=swash(q);
    vec2 advected=q-t*stream;
    vec2 velocity=flowAt(q,d);
    float drift=n2(advected*.77);
    vec2 current=mat2(.95,.31,-.31,.95)*advected;
    current.y+=.19*drift+.064*n2(advected*2.+.09*t);
    float swell=n2(current*vec2(1.52,6.5)+vec2(.09*t,-.31*t));
    float ripple=n2(current*vec2(7.7,21.)+vec2(-.19*t,.81*t)+1.67*swell);
    float lace=foamGrain(q+.019*swell,velocity,t);
    float speck=n2(advected*47.+.91*lace-.35*t);
    float depth=max(.0,coast.r);
    float shoal=(1.-smoothstep(.34,1.25,depth/(.055+d)))*coast.b;
    float optical=mix(min(depth,.50+1.1*d),depth,shoal);
    float shallow=exp(-2.28*optical);
    float bankLight=exp(-3.5*d);
    vec3 base=sRGBTransferOETF(vec4(diffuseColor.rgb,1.)).rgb;
    vec3 deep=base*vec3(.59,.69,.83)+vec3(.015,.016,.056);
    vec3 lagoon=base*vec3(.75,1.00,.98)+vec3(.078,.066,.014);
    vec3 sea=mix(deep,lagoon,.82*exp(-1.24*optical)+.10*drift+.08*swell);
    sea=mix(sea,vec3(.49,.85,.76)*.75+.25*base,shallow*.86+.13*bankLight);
    float shallows=shoal*(1.-smoothstep(.0,.21,depth));
    sea=mix(sea,vec3(.91,.81,.61),.67*shallows);
    float net=n2(q*vec2(4.,6.)+1.67*drift+.73*swell+vec2(.24,-.19)*t);
    float caustic=1.-smoothstep(.008,.053,abs(net-.49));
    sea+=vec3(.058,.073,.055)*caustic*shallow*(.28+.72*drift);
    sea+=vec3(.064,.076,.087)*(swell-.44)+vec3(.046,.071,.066)*(ripple-.5);

    vec3 eye=normalize(vViewPosition);
    vec3 up=viewMatrix[1].xyz;
    float facing=clamp(dot(normal,eye),0.,1.);
    float sun=smoothstep(.02,.47,dot(reflectedLight.directDiffuse,vec3(1.))/
              max(.001,dot(diffuseColor.rgb,vec3(1.))));
    float flicker=n2(current*vec2(13.,49.)+vec2(.4*t,-.68*t)+2.2*ripple);
    float glint=smoothstep(.70,.80,.56*ripple+.24*swell+.20*flicker)*smoothstep(.39,.65,drift);
    float farFade=1.-smoothstep(.017,.068,length(fwidth(q)));
    sea=mix(sea,vec3(.57,.79,.89),.035+.55*pow(1.-facing,3.));
    float flash=smoothstep(.75,.87,flicker)*smoothstep(.6,.76,swell);
    glint=(.52*glint+.78*flash)*(.29+.71*farFade);

    // Thin, perforated run-up, then a detached scalloped crest which
    // dissolves as the next wave reaches the rocks.
    float bend=.54*lace+.28*speck+.18*ripple;
    float width=.021+.033*wash+shoal*(.024+.044*wash);
    float pocket=n2(advected*4.8+.53*lace);
    float lip=width*(.38+.63*pocket+.56*bend)-d;
    float reach=smoothstep(-.018,.015,lip);
    float rim=smoothstep(.30,.57,bend+reach*.10);
    float holes=smoothstep(.26,.59,.48*speck+.21*pocket+.31*lace);
    float edge=reach*(.16+.84*holes)*(.33+.67*rim);
    float cycle=fract(tidePhase(q));
    float wave=smoothstep(.14,.54,cycle)*(1.-smoothstep(.92,1.,cycle));
    float front=mix(.115+.066*(1.-wash),.048+1.24*(1.-cycle),shoal);
    float err=abs(d-front-.053*(lace-.5)-.049*(drift-.5));
    float broken=smoothstep(.45,.67,bend+.18*(swell-.48));
    float breaker=(1.-smoothstep(.004,.025+.059*shoal,err))*broken;
    float activity=mix(.58+.35*wash,wave,shoal);
    float trace=smoothstep(.66,.79,lace)*smoothstep(.38,.62,pocket);
    float backwash=trace*exp(-4.8*d)*(.4+.55*wash);
    sea+=vec3(.062,.09,.083)*activity*(1.-smoothstep(.01,.15,err));
    float spray=(1.-smoothstep(.015,.109,err))*smoothstep(.70,.82,speck)*rim;
    float foam=clamp(edge+activity*(.97*breaker+.89*spray)+backwash,0.,1.);
    vec3 froth=mix(vec3(.74,.93,.90),vec3(1.,1.,.985),rim);
    float isTop=step(.94,dot(normal,up));
    sea=mix(sea,vec3(.96,1.,1.),clamp(glint,0.,1.));
    sea=mix(sea,froth,foam);
    sea*=mix(vec3(.52,.74,.86),vec3(1.),sun);
    vec3 layer=sRGBTransferEOTF(vec4(clamp(sea,0.,1.),1.)).rgb;
    gl_FragColor.rgb=mix(gl_FragColor.rgb,layer,.92*isTop);
    if(isTop>.5)gl_FragColor.a=foam+glint>.46?-2.:-.115-.76*swell-.24*ripple;
  }
  #endif
`;
