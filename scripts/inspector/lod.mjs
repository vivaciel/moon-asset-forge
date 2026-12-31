// A stable subset of the original indices, never another random tree or
// patch. Fade the *geometry* to zero area first. No alpha tests, history,
// or second animation clock. One draw per existing instance batch.
function plantDetail(T){
  const groups=[];
  // Use the same welded strips as the wind. Each intermediate corner
  // folds onto its own side of the planted edge, even for leaning blades.
  function roots(geo,group,foot,strip){
    const {position:p,color}=geo.attributes;
    const base=group.filter(([i])=>p.getY(i)===0);
    if(base.length!==2||![3,5,7].includes(group.length)){
      geo.userData.unfoldable=true;
      return;
    }
    if(!geo.hasAttribute('foldRoot')){
      geo.setAttribute('foldRoot',new T.BufferAttribute(new Float32Array(p.count*3),3));
      geo.setAttribute('foldColor',new T.BufferAttribute(new Float32Array(p.count*3),3));
    }
    const {foldRoot,foldColor}=geo.attributes;
    const [[a],[b]]=base,dx=p.getX(a)-foot.x,dz=p.getZ(a)-foot.z;
    const accent=(strip*.61803399)%1<.44?1:0;
    for(const ids of group){
      const i=ids[0],other=group.find(([j])=>i!==j&&p.getY(j)===p.getY(i));
      const j=other?.[0]??i;
      const r=(p.getX(i)-p.getX(j))*dx+(p.getZ(i)-p.getZ(j))*dz>0?a:b;
      for(const k of ids){
        foldRoot.setXYZ(k,p.getX(r),p.getZ(r),accent);
        foldColor.copyAt(k,color,r);
      }
    }
  }
  // Visible and shadow vertices follow exactly the same planted edge
  // after wind. Keep the full tip trajectory. A slightly wider base
  // compensates for the area lost as a curved strip becomes a triangle.
  function deform(shader,depth=false){
    shader.vertexShader='attribute vec2 lodFold; attribute vec3 foldRoot,foldColor;\n'+
      shader.vertexShader.replace('#include <project_vertex>',`
        float fold=blade.w<1.?lodFold.x:0.;
        float width=1.35*mix(1.-lodFold.y,1.,foldRoot.z);
        vec2 edge=blade.xz+(foldRoot.xy-blade.xz)*width;
        transformed=mix(transformed,vec3(edge.x,0.,edge.y),fold);
        ${depth?'':'vColor.rgb=mix(vColor.rgb,foldColor,fold);'}
        #include <project_vertex>
      `);
  }
  // Submit the surviving triangles first. A shared draw drops a whole
  // range only when its last instance has finished contracting.
  function order(view,geo,grass){
    const a=geo.index.array,stem=geo.userData.solidCount;
    const {blade,foldRoot,position}=geo.attributes;
    const keep=[],small=[],bands=[];
    if(grass){
      // meadow.mbt emits both windings. In the viewer a two-sided surface
      // needs only the ascending triangles. Wireframe uses the original.
      for(let i=0;i<a.length;i+=3){
        const h=blade.getW(a[i+2]);
        if(h<=blade.getW(a[i]))continue;
        const list=h<1?bands:foldRoot.getZ(a[i])?keep:small;
        list.push(a[i],a[i+1],a[i+2]);
      }
    }else{
      // Keep scattered accents at every lobe, including the silhouette.
      // leafEdges appends one quad (six indices) per anchor.
      const accent=new T.BufferAttribute(new Float32Array(position.count),1);
      view.setAttribute('accent',accent);
      for(let i=0;i<stem;i++)keep.push(a[i]);
      for(let i=stem;i<a.length;i+=6){
        const sparse=((i-stem)/6*.61803399)%1<.44;
        for(let j=i;j<i+6;j++){
          (sparse?small:bands).push(a[j]);
          if(sparse)accent.setX(a[j],1);
        }
      }
    }
    view.setIndex(keep.concat(small,bands));
    return [keep.length,keep.length+small.length];
  }
  function install(world,meshes){
    for(const source of meshes){
      const geo=source.geometry,{items:rows,kind}=source.userData;
      const grass=kind==='meadow';
      if(grass){
        if(!geo.hasAttribute('foldRoot')||geo.userData.unfoldable||
          rows.some(r=>r.source!=='forge/grass@1.1.0'))continue;
      }else if(kind!=='grove'||!geo.userData.solidCount||
        rows.some(r=>!['forge/tree@1.4.0','forge/tree@1.5.0'].includes(r.source)))continue;
      const view=new T.BufferGeometry();
      for(const [k,a] of Object.entries(geo.attributes))view.setAttribute(k,a);
      const [low,mid]=order(view,geo,grass);
      if(grass)source.material.side=T.DoubleSide;
      const attr=new T.InstancedBufferAttribute(new Float32Array(rows.length*2),2);
      view.setAttribute('lodFold',attr);
      // The untouched mesh remains the selection proxy. Share poses,
      // vertex buffers, light and print materials, including --keep.
      const mesh=new T.InstancedMesh(view,source.material,rows.length);
      // For large meadows only the visible prefix goes to the camera.
      // The light still draws *all* patches, including off-screen casters.
      const cull=grass&&rows.length>=16;
      if(cull){
        mesh.onBeforeRender=()=>{mesh.count=mesh.userData.visibleCount};
        mesh.onAfterRender=()=>{mesh.count=rows.length};
      }else mesh.instanceMatrix=source.instanceMatrix;
      mesh.castShadow=mesh.receiveShadow=true;
      mesh.customDepthMaterial=source.customDepthMaterial;
      // Edge strokes have zero area in the sun's view.
      if(!grass){
        let end;
        mesh.onBeforeShadow=()=>{end=view.drawRange.count;view.setDrawRange(0,low)};
        mesh.onAfterShadow=()=>view.setDrawRange(0,end);
      }
      source.computeBoundingSphere();
      mesh.boundingSphere=source.boundingSphere.clone();
      const diameter=geo.boundingBox.getSize(new T.Vector3()).length();
      let margin=0;
      world.add(mesh);
      const entries=rows.map(({pose,row})=>{
        const centre=geo.boundingBox.getCenter(new T.Vector3()).applyMatrix4(pose);
        const scale=new T.Vector3().setFromMatrixColumn(pose,1).length();
        const height=scale*((grass?row.params?.length:row.params?.height)??geo.boundingBox.max.y);
        // Include bent tips. Use the undeformed bounds, never the last frame.
        const swept=diameter*pose.getMaxScaleOnAxis();
        margin=Math.max(margin,swept*(grass ? .5 : .12));
        return {centre,height,pose,sphere:cull?new T.Sphere(centre,swept):null};
      });
      mesh.boundingSphere.radius+=margin;
      groups.push({grass,cull,entries,source,mesh,attr,low,mid});
    }
  }
  const last=new T.Matrix4(),transform=new T.Matrix4(),frustum=new T.Frustum();
  let zoom=-1,lines;
  function update(camera,height){
    if(!groups.length)return false;
    const pixels=height*.5*camera.projectionMatrix.elements[5];
    const wire=groups[0].source.material.wireframe;
    camera.updateMatrixWorld();
    transform.multiplyMatrices(camera.projectionMatrix,camera.matrixWorldInverse);
    const changed=zoom!==pixels||!last.equals(transform)||wire!==lines;
    if(changed)frustum.setFromProjectionMatrix(transform);
    for(const {grass,cull,entries,source,mesh,attr,low,mid} of groups){
      mesh.material=source.material;
      // A finish can be applied after LOD installation, with a stationary
      // camera. Keep the same ID-based grain when visibility reorders grass.
      const attrs=source.geometry.attributes;
      for(const name of ['surfaceSize','surfaceLocal']){
        if(attrs[name]&&!mesh.geometry.hasAttribute(name))mesh.geometry.setAttribute(name,attrs[name]);
      }
      const shifts=attrs.finishShift;
      const added=shifts&&mesh.geometry.attributes.finishShift===shifts&&cull;
      const missing=shifts&&!mesh.geometry.hasAttribute('finishShift');
      if(added||missing)mesh.geometry.setAttribute('finishShift',cull?shifts.clone():shifts);
      if(!changed&&!added&&!missing)continue;
      source.visible=!!wire;
      mesh.visible=!wire;
      if(wire)continue;
      let end=low,front=0,back=entries.length;
      for(let i=0;i<entries.length;i++){
        const item=entries[i];
        const size=pixels*item.height/Math.max(.0001,item.centre.distanceTo(camera.position));
        // In projected pixels, fold the inner rings before narrowing the
        // secondary strips. For crowns withdraw fine accents last.
        const a=1-(grass?T.MathUtils.smoothstep(size,30,56):T.MathUtils.smoothstep(size,128,248));
        const b=1-(grass?T.MathUtils.smoothstep(size,4,10):T.MathUtils.smoothstep(size,28,72));
        const slot=cull?(frustum.intersectsSphere(item.sphere)?front++:--back):i;
        if(cull)mesh.setMatrixAt(slot,item.pose);
        if(cull&&shifts)mesh.geometry.attributes.finishShift.copyAt(slot,shifts,i);
        attr.setXY(slot,a,b);
        if(a<1)end=Infinity;
        else if(b<1&&end<mid)end=mid;
      }
      if(cull){
        if(shifts)mesh.geometry.attributes.finishShift.needsUpdate=true;
        mesh.userData.visibleCount=front;
        mesh.instanceMatrix.needsUpdate=true;
      }
      mesh.geometry.setDrawRange(0,end);
      attr.needsUpdate=true;
    }
    last.copy(transform);
    zoom=pixels;
    lines=wire;
    return changed;
  }
  // A local probe sees all directions. Use one full source per batch so
  // that camera culling or the order of edits cannot change the reflection.
  function capture(draw){
    const state=groups.map(({source,mesh})=>[source.visible,mesh.visible]);
    try{
      for(const {source,mesh} of groups){source.visible=true;mesh.visible=false}
      return draw();
    }finally{
      groups.forEach(({source,mesh},i)=>{[source.visible,mesh.visible]=state[i]});
    }
  }
  return {roots,deform,install,update,capture};
}
