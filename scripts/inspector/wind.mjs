// One world-space field for ordinary, print and shadow materials. The clock
// also drives the tide, but a river can flow against the wind.
function windField(T, clock, velocity) {
  const speed=Math.hypot(...velocity);
  if(!speed)return null;
  const uniforms={
    windTime:clock,
    windVector:{value:new T.Vector2(...velocity).setLength(Math.min(speed,8))}
  };
  const common=`
    uniform float windTime;
    uniform vec2 windVector;
  `;
  // Broad gusts travel along the wind. A small transverse phase offset
  // breaks up rows, without assigning unrelated clocks to individual plants.
  const gust=`
    vec3 breeze(vec2 point,float delay){
      float speed=length(windVector);
      vec2 axis=windVector/speed;
      float crosswind=dot(point,vec2(-axis.y,axis.x));
      float along=dot(point,axis)-speed*(windTime-delay);
      float wave=along+.47*sin(1.13*crosswind+.46*along);
      float front=.5+.5*cos(wave*.98+.55*cos(.56*crosswind));
      float pulse=.09+.91*front*front*(.86+.14*sin(.48*along+.81*crosswind));
      float eddy=sin(3.1*wave+2.17*crosswind);
      return vec3(axis*(.19+.73*pulse+.14*eddy)
         +vec2(-axis.y,axis.x)*.18*sin(1.3*wave-1.62*crosswind),pulse)
         *min(1.37,speed*.5);
    }
  `;
  const grass=`
    // Rotate each strip about its own root. At zero height even the two
    // corners of a wide blade stay exactly fixed. Both sides bend together.
    vec2 foot=(pose*vec4(blade.x,0.,blade.z,1.)).xz;
    vec3 gust=breeze(foot,0.);
    float flutter=sin(dot(foot,vec2(19.67,8.42))-windTime*6.4);
    float angle=(.44*length(gust.xy)+.065*flutter*gust.z)*blade.w;
    vec2 dir=gust.xy/max(.0001,length(gust.xy));
    vec3 arm=basis*vec3(position.x-blade.x,position.y,position.z-blade.z);
    float lean=dot(arm.xz,dir);
    float s=sin(angle),c=cos(angle)-1.;
    offset.xz=dir*(arm.y*s+lean*c);
    offset.y=arm.y*c-lean*s;
    windTurn=angle*2.52;
  `;
  const leaves=`
    // crownY is a mask on tiered trees. Use real height for the lever arm.
    // All four corners of an edge stroke still share the same anchor.
    float mass=smoothstep(.28,.5,crownY);
    vec3 gust=breeze(mix(pose[3].xz,rest.xz,.43),.24);
    float height=clamp(length(basis[1])*position.y,0.,8.);
    float flutter=sin(dot(rest,vec3(4.9,3.4,2.3))-windTime*4.1);
    float curl=sin(dot(rest,vec3(2.29,-1.75,3.04))-windTime*2.63);
    vec2 tip=normalize(windVector)*flutter+vec2(-.3,1.)*curl;
    offset.xz=height*(.038*gust.xy+.0075*tip*gust.z);
    offset.y=height*gust.z*(.0065*curl-.0038);
    offset*=mass;
    windTurn=mass*gust.z*(.6+.4*curl);
  `;
  const turn='varying float windTurn;\n';
  function bend(shader,kind,depth=false){
    const meadow=kind==='meadow';
    const attr=depth&&meadow?'attribute vec4 blade;':'';
    Object.assign(shader.uniforms,uniforms);
    // The shadow pass needs identical geometry, but no glint varying.
    const output=depth?'':turn;
    shader.vertexShader=attr+output+common+gust+shader.vertexShader.replace('#include <begin_vertex>',`
      #include <begin_vertex>
      {
        mat4 pose=modelMatrix*instanceMatrix;
        mat3 basis=mat3(pose);
        vec3 rest=(pose*vec4(position,1.)).xyz;
        vec3 offset=vec3(0.);
        ${depth?'float windTurn;':''}
        ${meadow?grass:leaves}
        transformed+=inverse(basis)*offset;
      }
    `);
  }
  // Project along the sun, so a passing cloud crosses the canopy before the
  // soil below it. Slow cloud drift uses the same direction as the gusts.
  function shade(shader,kind){
    Object.assign(shader.uniforms,uniforms);
    const tips=kind==='meadow'||kind==='grove';
    const glint=kind==='meadow'?`
        // The light band follows the actual bend, brightest at the tips.
        vec3 sheen=mix(vec3(.89,.96,1.02),vec3(1.55,1.31,1.08),
                       smoothstep(.09,.82,windTurn));
        gl_FragColor.rgb*=mix(vec3(1.),sheen,grassLight);
      `:`
        gl_FragColor.rgb+=gl_FragColor.rgb*vec3(.19,.14,.065)*windTurn;
      `;
    shader.fragmentShader=(tips?turn:'')+common+shader.fragmentShader.replace('#include <tonemapping_fragment>',`
      #if NUM_DIR_LIGHTS > 0
      {
        vec3 sunRay=(vec4(directionalLights[0].direction,0.)*viewMatrix).xyz;
        vec3 pos=cameraPosition-(vec4(vViewPosition,0.)*viewMatrix).xyz;
        vec2 field=pos.xz-pos.y*sunRay.xz/max(.15,sunRay.y);
        vec2 uv=mat2(.19,.076,-.062,.24)*(field-.42*windTime*windVector);
        float cloud=n2(uv+vec2(6.64,13.52))+.33*n2(uv*2.3+4.7);
        float sunlit=smoothstep(.44,.81,cloud);
        vec3 cover=mix(vec3(.34,.53,.80),vec3(1.07,1.045,1.03),sunlit);
        ${tips?glint:''}
        gl_FragColor.rgb*=mix(vec3(1.),cover,${kind==='ground'||kind==='meadow'?'grassLight':'.82'});
      }
      #endif
      #include <tonemapping_fragment>
    `);
  }
  function drift(dome){
    Object.assign(dome.material.uniforms,uniforms);
    dome.material.fragmentShader=common+dome.material.fragmentShader.replace(
      '/* CLOUD DRIFT */', 'p-=windTime*windVector*.046;');
  }
  return {bend,shade,drift};
}
