// Per-instance light assignment, not a WebGL light per window. Only tagged
// interior surfaces receive this term. Work in world metres, including zones.
// Rebuild when the material bindings change, never on each camera move.
function bindInteriorLights(T,meshes){
  const receivers=[],cells=new Map(),range=4;
  const cell=x=>Math.floor(x/range);
  function key(zone,x,y,z){return JSON.stringify([zone,x,y,z])}
  for(const mesh of meshes){
    const material=mesh.material;
    if(material.userData.finish==='interior')receivers.push(mesh);
    if(material.userData.finish!=='lightStrip')continue;
    const box=mesh.geometry.boundingBox;
    const tint=new T.Color().fromBufferAttribute(mesh.geometry.attributes.color,0)
      .multiply(material.color).multiplyScalar(material.userData.stripPower);
    const extent=box.getSize(new T.Vector3());
    const axis=extent.x>=Math.max(extent.y,extent.z)?0:extent.y>=extent.z?1:2;
    for(const {row,pose,zone} of mesh.userData.items){
      const a=box.getCenter(new T.Vector3()),b=a.clone();
      a.setComponent(axis,box.min.getComponent(axis)).applyMatrix4(pose);
      b.setComponent(axis,box.max.getComponent(axis)).applyMatrix4(pose);
      const segment={line:new T.Line3(a,b),tint,row};
      // Walk long strips rather than filling a potentially huge 3D bounds.
      const steps=Math.min(1024,Math.ceil(a.distanceTo(b)/range)+1);
      let prev;
      for(let i=0;i<=steps;i++){
        const p=segment.line.at(i/steps,new T.Vector3());
        const k=key(zone,cell(p.x),cell(p.y),cell(p.z));
        if(k===prev)continue;
        if(!cells.has(k))cells.set(k,[]);
        cells.get(k).push(segment);
        prev=k;
      }
    }
  }
  const closest=new T.Vector3();
  for(const mesh of receivers){
    const g=mesh.geometry;
    const attrs=['stripA','stripB','stripRGB'].map(k=>{
      if(!g.hasAttribute(k))g.setAttribute(k,new T.InstancedBufferAttribute(new Float32Array(mesh.count*3),3));
      return g.getAttribute(k);
    });
    mesh.userData.items.forEach(({pose,row,zone},i)=>{
      const p=g.boundingBox.getCenter(new T.Vector3()).applyMatrix4(pose);
      let best=null,score=Infinity;
      const x=cell(p.x),y=cell(p.y),z=cell(p.z);
      for(let dx=-1;dx<=1;dx++)
        for(let dy=-1;dy<=1;dy++)
          for(let dz=-1;dz<=1;dz++){
            for(const strip of cells.get(key(zone,x+dx,y+dy,z+dz))??[]){
              const gap=strip.line.closestPointToPoint(p,true,closest).distanceToSquared(p);
              if(gap>=range*range)continue;
              const cost=gap+(row.parent&&row.parent===strip.row.parent?0:range*range);
              if(cost<score||cost===score&&strip.row.id<best.row.id){best=strip;score=cost}
            }
          }
      if(best){
        best.line.start.toArray(attrs[0].array,i*3);
        best.line.end.toArray(attrs[1].array,i*3);
        best.tint.toArray(attrs[2].array,i*3);
      }else for(const attr of attrs)attr.setXYZ(i,0,0,0);
    });
    for(const attr of attrs)attr.needsUpdate=true;
  }
}

function interiorShader(shader,name,control){
  if(name==='clearGlass'){
    shader.uniforms.paneTransmission=control;
    // The second smallest distance to the box boundary measures the
    // perimeter on any axis. Only the thin border picks up extra residue.
    shader.vertexShader='varying vec3 paneEdge,paneHalf; attribute vec3 surfaceLocal,surfaceSize;\n'+shader.vertexShader.replace(
      '#include <begin_vertex>', '#include <begin_vertex>\npaneEdge=surfaceLocal;paneHalf=surfaceSize*.5;');
    shader.fragmentShader='varying vec3 paneHalf,paneEdge; uniform float paneTransmission;\n'+shader.fragmentShader.replace(
      '#include <opaque_fragment>',`
      // One alpha layer per closed sheet. Increase reflection at grazing
      // incidence. Preserve the PBR specular contribution through blending.
      float edge=pow(1.-clamp(abs(dot(normal,normalize(vViewPosition))),0.,1.),4.);
      vec3 rim=max(vec3(0.),paneHalf-abs(paneEdge));
      float dist=min(min(max(rim.x,rim.y),max(rim.x,rim.z)),max(rim.y,rim.z));
      float seal=(1.-smoothstep(.001,.017,dist))*(1.-smoothstep(.008,.038,fwidth(dist)));
      float film=clamp(.065+.73*edge+.62*max(0.,roughnessFactor-.08)+.56*seal,0.,.94);
      diffuseColor.a=1.-paneTransmission*(1.-film);
      vec3 glare=reflectedLight.directSpecular+reflectedLight.indirectSpecular;
      outgoingLight*=vec3(.81,.95,1.)*(1.-.64*seal);
      outgoingLight+=glare*((1.+paneTransmission*1.75)/max(diffuseColor.a,.065)-1.);
      #include <opaque_fragment>`);
    return;
  }
  if(name==='lightStrip'){
    shader.uniforms.stripPower=control;
    shader.fragmentShader='uniform float stripPower;\n'+shader.fragmentShader.replace(
      '#include <emissivemap_fragment>',`
      #include <emissivemap_fragment>
      totalEmissiveRadiance+=diffuseColor.rgb*stripPower*mix(.75,3.7,min(1.,facadeTime));`);
    return;
  }
  const vary='varying vec3 startVS,endVS,lampColor;\n';
  shader.vertexShader=vary+'attribute vec3 stripA,stripB,stripRGB;\n'+shader.vertexShader.replace(
    '#include <project_vertex>',`
    #include <project_vertex>
    startVS=(viewMatrix*vec4(stripA,1.)).xyz;
    endVS=(viewMatrix*vec4(stripB,1.)).xyz;
    lampColor=stripRGB;`);
  shader.fragmentShader=vary+shader.fragmentShader.replace('#include <opaque_fragment>',`
    vec3 spanVS=endVS-startVS;
    float t=clamp(dot(-vViewPosition-startVS,spanVS)/max(.000001,dot(spanVS,spanVS)),0.,1.);
    vec3 delta=startVS+t*spanVS+vViewPosition;
    float d2=dot(delta,delta);
    float exposure=max(0.,dot(normal,delta)*inversesqrt(.0001+d2));
    float falloff=(1.-smoothstep(6.25,16.,d2))/(1.+1.85*d2);
    outgoingLight+=diffuseColor.rgb*lampColor*falloff*(.38+1.94*exposure)
      *mix(.47,1.88,min(1.,facadeTime));
    #include <opaque_fragment>`);
}
