// A tile has the same physical footprint at every resolution. No random
// input, network or engine dependency: the viewer and exporter share it.
export const forgeSurfaces = Object.freeze({
  concrete:     {label:'水泥',     meters:4},
  wetConcrete:  {label:'雨后水泥', meters:4},
  chippedPaint: {label:'剥落旧漆', meters:.64},
  steel:        {label:'镀锌钢',   meters:.5},
  glass:        {label:'幕墙玻璃', meters:2},
  fabric:       {label:'斜纹织物', meters:.064},
  rubber:       {label:'橡胶',     meters:.16},
  apartments:   {label:'住宅外墙', meters:12,   bays:4},
  curtainWall:  {label:'玻璃塔楼', meters:14.4, bays:8},
});

// RGBA8, first row at v=0 (bottom). Multiply the sRGB colour map in linear
// light. Paint alpha is coverage of the tint, NOT opacity of the surface.
// Normals point along +Z with green = +V. ORM stores occlusion, perceptual
// roughness and metalness. All heights below are in millimetres.
export function makeSurfaceMaps(id, size=256, weathering=0) {
  if(typeof id!=='string'||!Object.hasOwn(forgeSurfaces,id))
    throw new RangeError('Unknown surface: '+String(id));
  if(!Number.isInteger(size)||size<16||size>1024)
    throw new RangeError('Surface size must be an integer from 16 to 1024');
  if(!Number.isFinite(weathering)||weathering<0||weathering>1)
    throw new RangeError('weathering must be a number from 0 to 1');
  const count=size*size, color=new Uint8Array(4*count), normal=new Uint8Array(4*count),
    orm=new Uint8Array(4*count), height=new Float32Array(count);
  const byte=x=>Math.max(0,Math.min(255,Math.round(255*x)));
  const mix=(a,b,t)=>a+(b-a)*t;
  const ease=t=>t*t*(3-2*t);
  const ramp=(a,b,x)=>ease(Math.max(0,Math.min(1,(x-a)/(b-a))));
  function hash(x,y,seed){
    let n=Math.imul(x,0x1f1f1f1f)^Math.imul(y,0x59f2599d)^Math.imul(seed,0x72b09a91);
    n=Math.imul(n^(n>>>16),0x7feb352d);
    n=Math.imul(n^(n>>>15),0x846ca68b);
    return (n^(n>>>16))/2147483648;
  }
  // Wrap the lattice itself, including domain distortion and long streaks.
  function grain(u,v,seed,n,m=n){
    const x=(u-Math.floor(u))*n,y=(v-Math.floor(v))*m;
    const i=Math.floor(x),j=Math.floor(y),a=(i+1)%n,b=(j+1)%m;
    const t=ease(x-i);
    return mix(mix(hash(i,j,seed),hash(a,j,seed),t),
               mix(hash(i,b,seed),hash(a,b,seed),t),ease(y-j));
  }
  function pixel(i,r,g,b,h,rough,metal=0,ao=1,paint=1){
    height[i]=h;
    const k=4*i;
    color[k]=byte(r);color[k+1]=byte(g);color[k+2]=byte(b);color[k+3]=byte(paint);
    orm[k]=byte(ao);orm[k+1]=byte(rough);orm[k+2]=byte(metal);orm[k+3]=255;
  }

  // A patch of standing water covers the same slab and grain as the dry
  // option. The dark damp margin carries grit; the centre levels it out.
  function slab(i,u,v,fine){
    const stain=grain(u,v,21,8),drag=grain(u,v,27,126,11);
    const x=u+.027*stain,y=v+.021*grain(u,v,28,6);
    const cloud=grain(x,y,11,5)+.61*grain(x,y,12,17)+.36*grain(u,v,13,54);
    const sand=grain(u,v,14,119),pit=ramp(.72,.96,fine-.2*sand+.095*stain);
    const salt=ramp(.79,1,-fine-.24*drag);
    const dust=.052*cloud+.033*drag+.045*sand;
    const l=.91+dust+.071*fine-.24*pit+.09*salt;
    const h=1.4*cloud+.61*drag+.79*sand+.93*fine-3.4*pit;
    let pool=0,damp=0;
    if(id==='wetConcrete'){
      const depth=.61*grain(x,y,333,4,5)+.51*grain(x,y,33,7,9)
        +.26*grain(x,y,34,17)+.14*grain(u,v,35,37)+.062*grain(u,v,36,96)-.016*h;
      pool=ramp(.2,.29,depth);
      damp=ramp(-.13,.245,depth);
    }
    const value=l*(1-.21*damp-.19*pool);
    pixel(i,value,value*(.993+.009*stain),value*(.98+.019*stain),h,
      mix(.814+.07*sand+.054*fine-.19*damp,.078+.023*stain,pool),0,1-.22*pit);
  }

  function paint(i,u,v,fine){
    const wear=grain(u,v,41,7),sand=grain(u,v,42,94);
    const edge=.55*wear+.56*grain(u,v,43,22,29)+.32*grain(u,v,44,47)
      +.24*sand+.12*fine;
    const cover=1-ramp(.42,.5,edge);
    const lip=ramp(.31,.45,edge)*cover;
    const primer=.934+.094*sand+.081*fine;
    const l=mix(.65+.08*wear, .93-.051*wear+.033*grain(u,v,45,113,5),cover)*primer;
    pixel(i,l,l-.013,l-.034,.054*fine+.79*cover+.22*lip+.29*sand*(1-cover),
      mix(.84,.46,cover)+.087*sand+.052*fine,0,1-.22*lip,cover);
  }

  // Galvanised sheet: small facets differ mainly in roughness. Brushing
  // and abrasion run across them instead of following each crystal.
  function steel(i,u,v,fine){
    const n=37,x=n*u,y=n*v;
    let nearest=3,zinc=0;
    for(let j=Math.floor(y)-1;j<=Math.floor(y)+1;j++){
      for(let k=Math.floor(x)-1;k<=Math.floor(x)+1;k++){
        const a=(k+n)%n,b=(j+n)%n;
        const dx=x-k-.5-.46*hash(a,b,50),dy=y-j-.5-.46*hash(a,b,51);
        const dist=dx*dx+dy*dy;
        if(dist<nearest){nearest=dist;zinc=hash(a,b,52)}
      }
    }
    const brush=grain(u,v,53,7,196),oxide=grain(u,v,54,11)+.46*grain(u,v,55,52);
    const scuff=ramp(.78,.96,grain(u,v+.08*grain(u,v,56,2),57,6,193));
    const l=.93+.026*zinc+.026*brush+.035*oxide-.05*scuff;
    pixel(i,l-.02,l-.01,l,.015*zinc+.015*brush+.021*fine-.063*scuff+.046*oxide,
      .35+.041*zinc+.04*brush-.047*oxide+.19*scuff,.94-.12*scuff);
  }

  function glass(i,u,v,fine){
    const pane=grain(u,v,60,2,3),trail=grain(u,v,61,84,5);
    const dust=ramp(.55,.9,.62*trail+.38*grain(u,v,62,13)+.37*fine);
    const l=.47+.025*pane+.05*dust;
    pixel(i,l-.084,l,l+.012,2.7*pane+.03*trail,.081+.015*trail+.117*dust);
  }

  function fabric(i,u,v,fine){
    // Two over, two under. The phase shifts by one yarn for each row.
    const n=40,x=u*n+.09*grain(u,v,71,6),y=v*n+.085*grain(u,v,72,7);
    const vertical=Math.cos(2*Math.PI*x),horizontal=Math.cos(2*Math.PI*y);
    const phase=.5+.5*Math.cos(.5*Math.PI*(x-y-.5));
    const thread=mix(horizontal,vertical,ramp(.24,.76,phase));
    const valley=ramp(.35,1,-thread);
    const l=.846+.092*thread+.034*phase+.069*fine+.055*grain(u,v,73,55,8);
    pixel(i,l,l,l,.137*thread+.028*fine,.8-.07*thread+.062*fine,0,1-.28*valley);
  }

  function rubber(i,u,v,fine){
    const stipple=grain(u,v,81,79),bloom=grain(u,v,82,8)+.55*grain(u,v,83,29);
    const worn=ramp(.35,.92,bloom+.18*fine);
    const l=.908+.034*stipple+.028*fine+.04*bloom-.08*worn;
    pixel(i,l,l,l,(.089*stipple+.045*fine)*(1-.63*worn),.674-.25*worn+.07*stipple);
  }

  // Four floors per repeat. The low-roughness areas also tell the
  // real-time lights which texels are panes. No extra mask or window meshes.
  function wall(i,u,v,fine){
    const tower=id==='curtainWall',columns=forgeSurfaces[id].bays;
    const x=u*columns,y=v*4,j=Math.floor(x),k=Math.floor(y);
    const a=x-j,b=y-k,lane=Math.min(a,1-a);
    const tint=hash(j,k,101), shade=hash(j,k,102);
    const wide=tower?.42:hash(j,1,103)>.26?.386:.276;
    const side=lane+wide-.5, row=Math.min(b-(tower?.18:.29),(tower?.935:.85)-b);
    const edge=Math.min(side,row);
    const drip=grain(u,v,104,103,5)+.48*grain(u,v,105,32,3);
    const w=.92+.066*drip+.03*fine+.047*grain(u,v,106,13);
    const trim=lane<.051||Math.min(b,1-b)<.038;
    if(edge>0){
      const frame=Math.abs(a-.5)<(tower?.012:.011)||(!tower&&Math.abs(b-.701)<.011);
      if(frame){pixel(i,.47,.46,.45,3,.42,0,.85);return}
      const blind=shade>.14&&b>.83-shade*.46;
      const light=(tower?.58:.39)+.14*tint+.13*(b-.5)+.04*drip;
      const glow=light+(blind?.19:0)-.12*(a>.5&&tint<.1?1:0);
      const shadow=.54+.46*ramp(0,.105,Math.min(edge*2,.855+(tower?.08:0)-b));
      pixel(i,glow*.81,glow*.94,glow,-19+5*tint,blind?.24:.1+.037*shade,0,shadow);
    }else if(edge>-.028){
      const sill=row<0&&b<.5;
      const c=sill?.88:.34+.07*fine;
      pixel(i,c,c,c,sill?21:3,.52);
    }else if(tower){
      const c=trim?.83:.36+.16*b+.07*tint;
      pixel(i,c*.86,c*.93,c,trim?9:-4,.51);
    }else if(tint>.18&&a>.53&&a<.84&&b>.064&&b<.252){
      const grill=Math.hypot(a-.728,b-.158)<.079;
      const l=grill?.24+.16*Math.cos(b*117):.76+.09*fine;
      pixel(i,l,l,l-.035,38,.58);
    }else{
      const c=w-(b<.052?.17:0)-.14*ramp(.81,.986,b)-.095*ramp(.3,.96,drip);
      pixel(i,c,c*.983,c*.955,5*fine,.83,0,.93);
    }
  }

  function age(i,u,v,fine){
    const k=4*i, stain=grain(u,v,124,6,3),sand=grain(u,v,125,73);
    const streak=.55*grain(u,v,121,55,3)+.37*grain(u,v,122,23,2)
      +.24*grain(u,v,123,134,13)+.25*stain;
    const deep=ramp(.15,.58,streak+.13*sand);
    if(id==='chippedPaint'){
      const crack=Math.abs(grain(u,v,127,6)+.22*grain(u,v,128,23)+.06*sand);
      const chip=.67*ramp(.64,.95,deep-.84*crack+.24*fine);
      color[k+3]*=1-weathering*chip;
      height[i]-=weathering*chip*1.4;
    }
    const steel=id==='steel', paint=id==='chippedPaint';
    const rust=steel?ramp(.4,.78,.46*stain+.31*sand+.4*streak+.24*fine):0;
    const scar=steel?ramp(.69,.96,grain(u,v,126,2,192)):0;
    const dirt=weathering*((paint?.22:steel?.18:.225)*deep+.084*stain+.055*fine+.04*sand);
    const strength=rust*weathering;
    const oxide=[145,81,42];
    for(let ch=0;ch<3;ch++)color[k+ch]=byte(mix(color[k+ch]*(1-dirt*(1+ch*.09)),oxide[ch],strength)/255);
    orm[k+1]=byte(mix(orm[k+1]/255,.9,strength)+.12*dirt-.15*scar*weathering);
    orm[k+2]*=1-strength;
    height[i]+=weathering*(steel?.059:.47)*(sand-fine+strength*4-scar);
  }

  const sample=({concrete:slab,wetConcrete:slab,chippedPaint:paint,steel,glass,fabric,rubber,apartments:wall,curtainWall:wall})[id];
  for(let y=0;y<size;y++)for(let x=0;x<size;x++){
    const u=(x+.5)/size,v=(y+.5)/size;
    const fine=grain(u,v,100,247);
    sample(y*size+x,u,v,fine);
    if(weathering&&(id==='concrete'||id==='chippedPaint'||id==='steel'))age(y*size+x,u,v,fine);
  }
  // Centred, periodic differences. Preserve feature slope across texture sizes.
  const slope=size/(2000*forgeSurfaces[id].meters);
  for(let y=0;y<size;y++)for(let x=0;x<size;x++){
    const i=y*size+x,k=4*i;
    const s=id==='wetConcrete'?slope*ramp(28,120,orm[k+1]):slope;
    const nx=s*(height[y*size+(x+size-1)%size]-height[y*size+(x+1)%size]);
    const ny=s*(height[(y+size-1)%size*size+x]-height[(y+1)%size*size+x]);
    const half=.5/Math.sqrt(nx*nx+ny*ny+1);
    normal[k]=byte(.5+nx*half);normal[k+1]=byte(.5+ny*half);
    normal[k+2]=byte(.5+half);normal[k+3]=255;
  }
  return {color,normal,orm};
}
