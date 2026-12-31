// Use local metres so a moved/repeated object carries the same pattern.
// The dominant axis of the *face* is stable even on smooth meshes. Derive the
// tangent frame from those UVs; the original buffers need no UV or tangent.
function forgeCoatings(T,renderer){
  const textures=new Map();
  function mapsFor(name){
    if(textures.has(name))return textures.get(name);
    const size=256;
    const maps=makeSurfaceMaps(name,size);
    for(const [key,bytes] of Object.entries(maps)){
      const texture=new T.DataTexture(bytes,size,size);
      if(key==='color')texture.colorSpace=T.SRGBColorSpace;
      texture.wrapS=texture.wrapT=T.RepeatWrapping;
      texture.magFilter=T.LinearFilter;
      texture.minFilter=T.LinearMipmapLinearFilter;
      texture.generateMipmaps=true;
      texture.anisotropy=Math.min(4,renderer.capabilities.getMaxAnisotropy());
      texture.needsUpdate=true;
      maps[key]={value:texture};
    }
    textures.set(name,maps);
    return maps;
  }
  return function coatMaterial(source,name){
    if(!Object.hasOwn(forgeSurfaces,name))return source;
    const m=source.clone(), wet=name==='wetConcrete';
    m.customProgramCacheKey=()=>source.customProgramCacheKey()+'/pbr/'+name;
    m.onBeforeCompile=(shader,renderer)=>{
      source.onBeforeCompile.call(m,shader,renderer);
      const {color,normal,orm}=mapsFor(name);
      Object.assign(shader.uniforms,{tileColor:color,tileNormals:normal,tileOrm:orm});
      shader.vertexShader='varying vec3 tilePos;\n'+shader.vertexShader.replace('#include <begin_vertex>',
        '#include <begin_vertex>\ntilePos=position;');
      shader.fragmentShader=`
        varying vec3 tilePos;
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
        vec4 coat=texture2D(tileColor,tile);
        vec3 orm=texture2D(tileOrm,tile).rgb;
        diffuseColor.rgb=mix(vec3(1.),diffuseColor.rgb,coat.a)*coat.rgb*orm.r;
      `).replace('#include <normal_fragment_maps>',`
        #include <normal_fragment_maps>
        roughnessFactor=orm.g;
        metalnessFactor=orm.b;
        vec3 dx=dFdx(-vViewPosition),dy=dFdy(-vViewPosition);
        vec3 ax=cross(dy,normal),ay=cross(normal,dx);
        vec3 u=ax*dFdx(tile.x)+ay*dFdy(tile.x);
        vec3 v=ax*dFdx(tile.y)+ay*dFdy(tile.y);
        float strength=inversesqrt(max(1.e-28,max(dot(u,u),dot(v,v))));
        vec3 fine=texture2D(tileNormals,tile).xyz*2.-1.;
        normal=normalize(normal*fine.z+strength*(u*fine.x+v*fine.y));
      `);
      if(wet)shader.fragmentShader=shader.fragmentShader.replace('#include <opaque_fragment>',`
        #include <opaque_fragment>
        float pool=(1.-smoothstep(.12,.50,orm.g))*smoothstep(.93,.985,dot(normal,viewMatrix[1].xyz));
        if(pool>.01)gl_FragColor.a=3.+pool;
      `);
    };
    return m;
  };
}
