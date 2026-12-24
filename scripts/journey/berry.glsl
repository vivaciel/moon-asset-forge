// 输入是检查器的线性色彩和真实深度。线宽用屏幕像素定义，雾随首机位距离缩放。
varying vec2 uv0;
uniform sampler2D pixels, depthTex;
uniform vec2 clip, screen;
uniform mat4 invP;
uniform float reach, radius;
vec3 at(vec2 uv) {
  vec4 p = invP * vec4(uv*2.-1.,texture2D(depthTex,uv).x*2.-1.,1.);
  return p.xyz / p.w;
}
void main() {
  vec3 p=at(uv0), n=normalize(cross(dFdx(p),dFdy(p)));
  float z=-p.z;
  if(z>clip.y*.98) {
    vec3 air=mix(vec3(1.,.845,.794),vec3(.65,.836,.98),smoothstep(.35,1.14,uv0.y));
    gl_FragColor=vec4(air,1.);
    return;
  }
  vec2 frag=uv0*screen;
  float r=fract(52.982*fract(dot(frag,vec2(.06711,.00584))));
  float ao=0.;
  vec2 w=vec2(cos(r*6.28),sin(r*6.28))*.48*radius/z/vec2(invP[0][0],invP[1][1]);
  for(int j=0;j<10;j++) {
    float f=(float(j)+.8)*.1;
    vec3 d=at(clamp(uv0+w*(.05+f*f),0.,1.))-p;
    float l=max(.00002,length(d));
    ao+=max(0.,dot(n,d)/l-.1)*(1.-smoothstep(.03*radius,1.1*radius,l));
    w=mat2(-.73737,.67549,-.67549,-.73737)*w;
  }
  vec3 c=texture2D(pixels,uv0).rgb*(1.-min(.46,ao*.15)*vec3(1.,.93,.84));
  float pitch=max(.000001,2.*z*invP[1][1]/screen.y);
  float haze=smoothstep(.62,1.58,z/reach);
  float edge=0.,chrom=0.;
  for(int j=0;j<4;j++) {
    float a=float(j)*.785398;
    vec2 d=vec2(cos(a),sin(a))*mix(1.23,.62,haze)/screen;
    float s=abs(at(uv0+d).z+at(uv0-d).z-2.*p.z)/pitch;
    edge=max(edge,smoothstep(1.8,5.5,s));
    vec3 diff=texture2D(pixels,uv0+d).rgb-texture2D(pixels,uv0-d).rgb;
    chrom=max(chrom,smoothstep(.47,1.25,length(diff)));
  }
  float peak=max(.001,max(c.r,max(c.g,c.b)));
  vec3 ink=vec3(.224,.134,.26);
  vec3 tone=pow(clamp(c/peak,0.,1.),vec3(.48));
  float value=.44+.15*smoothstep(.05,.105,peak)+.18*smoothstep(.2,.32,peak)+.18*smoothstep(.62,.78,peak);
  vec3 wash=mix(ink,tone*value,.93)+vec3(.065,.029,.038);
  c=mix(wash,pow(c,vec3(.46)),.19);
  float dots=length(fract(mat2(.87,.5,-.5,.87)*frag/7.)-.5);
  c=mix(c,ink,.23*(1.-haze)*(1.-smoothstep(.16,.29,dots))*(1.-smoothstep(.12,.44,peak)));
  c=mix(c,ink,max(edge*.74,chrom*.45)*(1.-.66*haze));
  c=mix(c,vec3(1.,.843,.87),haze*.21);
  gl_FragColor=vec4(c+.014*(r-.5),1.);
}
