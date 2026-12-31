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
});

// RGBA8, first row at v=0 (bottom). Multiply the sRGB colour map in linear
// light. Paint alpha is coverage of the tint, NOT opacity of the surface.
// Normals point along +Z with green = +V. ORM stores occlusion, perceptual
// roughness and metalness. All heights below are in millimetres.
export function makeSurfaceMaps(id, size=256) {
  if(typeof id!=='string'||!Object.hasOwn(forgeSurfaces,id))
    throw new RangeError('Unknown surface: '+String(id));
  if(!Number.isInteger(size)||size<16||size>1024)
    throw new RangeError('Surface size must be an integer from 16 to 1024');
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

  const sample=({concrete:slab,wetConcrete:slab,chippedPaint:paint,steel,glass,fabric,rubber})[id];
  for(let y=0;y<size;y++)for(let x=0;x<size;x++){
    const u=(x+.5)/size,v=(y+.5)/size;
    sample(y*size+x,u,v,grain(u,v,100,247));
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
