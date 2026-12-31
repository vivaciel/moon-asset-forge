// A tile has the same physical footprint at every resolution. No random
// input, network or engine dependency: the viewer and exporter share it.
import finishCatalog from './finishes.json' with {type:'json'};
export const forgeSurfaces = Object.freeze(finishCatalog.surfaces);

// RGBA8, first row at v=0 (bottom). Multiply the sRGB colour map in linear
// light. Paint alpha is coverage of the tint, NOT opacity of the surface.
// Normals point along +Z with green = +V. ORM stores occlusion, perceptual
// roughness and metalness. All heights below are in millimetres.
export function makeSurfaceMaps(id, size=256, weathering=0) {
  if(typeof id!=='string'||!Object.hasOwn(forgeSurfaces,id))
    throw new RangeError('Unknown surface: '+String(id));
  if(!Number.isInteger(size)||size<16||size>1024)
    throw new RangeError('Surface size must be an integer from 16 to 1024');
  // Numeric recipes retain their original maps byte-for-byte. In the
  // editable variant, age changes the finish and spots changes local damage.
  const edit=typeof weathering==='object'&&weathering!==null;
  const unit=x=>Number.isFinite(x)&&x>=0&&x<=1;
  const hasGloss=edit&&Object.hasOwn(weathering,'gloss');
  if(edit?(Array.isArray(weathering)||!Object.hasOwn(weathering,'age')||!Object.hasOwn(weathering,'spots')||
    Object.entries(weathering).some(([key,value])=>!Object.hasOwn(finishCatalog.controls,key)||!unit(value))):!unit(weathering))
    throw new RangeError('weathering expects a number or age, spots and optional finish controls from 0 to 1');
  // The three newer metals read the same starting values that the editor
  // shows when opening a numeric recipe. The first nine keep their v1 path.
  const years=edit?weathering.age:weathering, spots=edit?weathering.spots:.35;
  const detail=edit?weathering.detail??0:0;
  const gloss=hasGloss&&forgeSurfaces[id].gloss?weathering.gloss:0;
  const facade=edit&&forgeSurfaces[id].bays;
  const count=size*size, color=new Uint8Array(4*count), normal=new Uint8Array(4*count),
    orm=new Uint8Array(4*count), height=new Float32Array(count);
  const bed=edit&&id==='wetConcrete'?new Float32Array(count):null;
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
    let pool=0,damp=0,margin=0;
    if(id==='wetConcrete'){
      const depth=.61*grain(x,y,333,4,5)+.51*grain(x,y,33,7,9)
        +.26*grain(x,y,34,17)+.14*grain(u,v,35,37)+.062*grain(u,v,36,96)-.016*h;
      pool=ramp(.2,.29,depth);
      damp=ramp(-.13,.245,depth);
      if(edit)margin=ramp(-.29,.18,depth+.048*drag+.029*sand)*(1-pool);
    }
    const value=l*(1-.21*damp-.19*pool);
    const rough=mix(.814+.07*sand+.054*fine-.19*damp,.078+.023*stain,pool);
    if(edit){
      // Preserve all texels used by the reflection pass. The damp margin
      // spreads beyond that mask and picks up silt in the depressions.
      if(bed)bed[i]=h;
      if(rough<=.505){
        pixel(i,value,value*(.993+.009*stain),value*(.98+.019*stain),h,rough,0,1-.22*pit);
        return;
      }
      const dry=ramp(.505,.66,rough);
      const silt=spots*ramp(.21,.76,.37*stain-.48*cloud+.23*sand+.16*fine);
      const pore=pit*(.23+spots*1.1);
      const chalk=.948-.108*years+dust*(.64+years)+(.047+.04*years)*fine
        -.26*pore+.072*salt-.22*silt;
      const tone=mix(value,chalk*(1-.17*damp-.147*margin),dry);
      const fade=dry*(.02*years+.047*silt);
      const grit=mix(h,.92*cloud+.43*drag+.64*sand+(.75+.54*years)*fine-4*pore,dry);
      pixel(i,tone,tone*(.995-.4*fade),tone*(.99-fade),grit,
        Math.max(.505,rough+dry*(.12*(years-.45)-.088*margin+.05*silt)),0,1-.21*mix(pit,pore,dry));
      if(detail&&id==='concrete'){
        const lime=ramp(.33,.85,sand+.52*cloud+.28*fine);
        const soot=spots*ramp(.17,.58,.44*drag+.51*stain-.29*cloud+.14*fine);
        const shade=detail*(.075*lime-.32*soot-.14*pore);
        for(let c=0;c<3;c++)color[4*i+c]=byte(color[4*i+c]/255+shade*(.93+.064*c));
        height[i]+=detail*(1.52*lime-2*pore);
        orm[4*i+1]=byte(orm[4*i+1]/255-detail*.20*soot);
      }
      return;
    }
    pixel(i,value,value*(.993+.009*stain),value*(.98+.019*stain),h,
      rough,0,1-.22*pit);
  }

  function paint(i,u,v,fine){
    const wear=grain(u,v,41,7),sand=grain(u,v,42,94);
    const metal=id==='paintedMetal';
    if(edit||metal){
      // The same flakes spread as spots grows. Only the remaining film
      // takes the authored colour. Exposed concrete and iron differ in ORM.
      const x=u+.037*wear,y=v+.028*grain(u,v,46,8);
      const patch=.7*grain(x,y,47,5,6)+.32*wear+.19*grain(x,y,43,19,26)
        +.125*grain(u,v,44,47)+.083*sand+.044*fine;
      const edge=metal?patch+.48*spots-.84:patch+.63*spots-.77;
      const gain=ramp(0,.17,spots);
      const chip=gain*ramp(-.036,.038,edge);
      const lip=gain*ramp(-.105,-.024,edge)*(1-chip);
      if(metal){
        // Shallow orange peel in the enamel; cooler, reflective metal below.
        const peel=.62*sand+.38*fine, brush=grain(u,v,48,5,171);
        const film=.981-.112*years+.024*peel+.046*years*wear;
        const iron=.766-.105*years+.081*brush+.054*wear;
        const c=mix(film,iron,chip);
        pixel(i,c-.03*chip,c-.012*chip,c,.047*peel+.062*lip+chip*(.054*brush-.315),
          mix(.268+.294*years+.063*peel,.224+.205*years+.079*brush,chip),
          chip*(.975-.081*years),1-.17*lip,1-chip);
        return;
      }
      const coat=.973-.127*years+(.02+.061*years)*wear+.035*grain(u,v,45,113,5)
        +.024*fine-.034*lip;
      const base=.557+.073*wear+.12*sand+.112*fine-.15*ramp(.76,1,fine-.26*sand);
      const c=mix(coat,base,chip), tint=.022*years+.024*chip;
      pixel(i,c,c-.35*tint,c-tint,.055*fine+.21*lip+chip*(.36*sand+.26*fine-1.06),
        mix(.31+.29*years+.062*wear,.838,chip)+.043*sand+.039*fine,0,1-.31*lip,1-chip);
      return;
    }
    const edge=.55*wear+.56*grain(u,v,43,22,29)+.32*grain(u,v,44,47)
      +.24*sand+.12*fine;
    const cover=1-ramp(.42,.5,edge);
    const lip=ramp(.31,.45,edge)*cover;
    const primer=.934+.094*sand+.081*fine;
    const l=mix(.65+.08*wear, .93-.051*wear+.033*grain(u,v,45,113,5),cover)*primer;
    pixel(i,l,l-.013,l-.034,.054*fine+.79*cover+.22*lip+.29*sand*(1-cover),
      mix(.84,.46,cover)+.087*sand+.052*fine,0,1-.22*lip,cover);
  }

  // Long, nearly parallel mill marks along U. The roughness controls the
  // broad reflection; shallow V-facing ridges catch the light up close.
  function sheetMetal(i,u,v,fine){
    const roll=grain(u,v,141,3,6),band=grain(u,v,142,3,26);
    const y=v+.0017*roll;
    const brush=.74*grain(u,y,143,6,207)+.45*grain(u,y,144,3,108);
    const smudge=spots*ramp(.12,.77,.39*roll+.59*grain(u,v,145,12,9)+.22*band+.08*fine);
    const c=.959-.078*years+.025*brush+.015*band+.016*roll-.111*smudge;
    pixel(i,c-.018,c-.007,c,.084*brush+.036*band+.009*fine+.044*roll,
      .417+.188*years+.062*brush+.033*band+.024*roll+.16*smudge,
      .968-.098*years-.112*smudge);
  }

  // Dark scale on the steel, ochre at the advancing edge, pitted oxide in
  // the centre. The rust obscures the metal reflection, not just its colour.
  function oxidizedSteel(i,u,v,fine){
    const scale=grain(u,v,151,6,7),run=grain(u,v,152,47,5);
    const x=u+.029*scale,y=v+.034*grain(u,v,153,7);
    const grit=grain(u,v,154,91);
    const corrosion=.61*grain(x,y,155,5)+.41*grain(x,y,156,15,18)
      +.22*run+.212*grit+.126*fine;
    const edge=corrosion+.67*spots-.506;
    const rust=ramp(0,.23,spots)*ramp(-.13,.065,edge);
    const deep=ramp(.018,.427,edge);
    const pit=rust*ramp(.48,.91,deep+.46*grit+.23*fine);
    const c=.768-.181*years+.077*scale+.033*run+.034*fine;
    const dust=.071*grit+.053*fine-.103*pit-.083*years;
    pixel(i,mix(c-.042,.714-.213*deep+dust,rust),
      mix(c-.016,.466-.216*deep+dust,rust),mix(c,.253-.089*deep+dust,rust),
      .072*grit+.043*fine+.137*scale+rust*(.215+.173*grit+.09*fine)-.58*pit,
      mix(.441+.256*years+.073*scale,.784+.098*deep,rust)+.046*fine,
      (.899-.224*years)*(1-rust),1-.22*pit);
  }

  // Wrap the nearest crystal centres, but measure the distance to their
  // unwrapped copies so that the boundary is seamless.
  function crystal(u,v,n,border=false){
    const x=n*u,y=n*v;
    let nearest=3,second=3,zinc=0,px=0,py=0,qx=0,qy=0;
    for(let j=Math.floor(y)-1;j<=Math.floor(y)+1;j++){
      for(let k=Math.floor(x)-1;k<=Math.floor(x)+1;k++){
        const a=(k+n)%n,b=(j+n)%n;
        const dx=x-k-.5-.46*hash(a,b,50),dy=y-j-.5-.46*hash(a,b,51);
        const dist=dx*dx+dy*dy;
        if(dist<nearest){
          if(border){second=nearest;qx=px;qy=py;px=dx;py=dy}
          else zinc=hash(a,b,52);
          nearest=dist;
        }else if(border&&dist<second){second=dist;qx=dx;qy=dy}
      }
    }
    // Perpendicular distance to the bisector. Nearby pairs should not
    // create thicker cracks than distant pairs.
    return border?(second-nearest)/(2*Math.sqrt((qx-px)**2+(qy-py)**2)):zinc;
  }

  // A broken zinc reflection under islands of oily film. Rubbing crosses
  // the grain. On paint the film has an orange peel instead of zinc facets.
  // Preserve the exposed-metal and rust masks authored by the spots dial.
  function metalDetail(i,u,v,fine){
    const k=i*4,metal=orm[k+2]/255,paint=id==='paintedMetal';
    const roll=grain(u,v,161,6,4),mottle=grain(u,v,162,19,15);
    const x=u+.027*grain(u,v,163,11),y=v+.019*mottle;
    const drag=grain(x,y,164,38,6);
    const oil=spots*ramp(.26,.65,.58*roll+.42*drag+.29*mottle+.13*fine);
    const scratch=(.23+.77*years)*ramp(.61,.89,grain(u,v+.034*roll,165,8,201)-.17*mottle);
    const peel=.65*grain(u,v,166,77)+.35*fine;
    // The diagonal coordinates preserve the repeat while avoiding rows of
    // square facets parallel to the brush. Use finer spangles on pipework.
    const graininess=paint?.37*peel:
      (.43*crystal(x+y,1+y-x,id==='sheetMetal'?18:24)+.30*mottle+.42*peel)*metal;
    const strength=detail*(paint?1-.72*metal:.36+.64*metal);
    const tone=strength*(.245*graininess+.023*mottle-.34*oil+(paint?-.21:.18)*scratch);
    for(let c=0;c<3;c++)color[k+c]=byte(color[k+c]/255+tone-.033*c*strength*oil);
    height[i]+=strength*(.30*graininess+.052*drag-.16*scratch);
    orm[k+1]=byte(Math.max(.09,orm[k+1]/255+strength*(.335*graininess-.23*oil+.23*scratch)));
  }

  function steel(i,u,v,fine){
    const zinc=crystal(u,v,37);
    const brush=grain(u,v,53,7,196),oxide=grain(u,v,54,11)+.46*grain(u,v,55,52);
    const scuff=ramp(.78,.96,grain(u,v+.08*grain(u,v,56,2),57,6,193));
    if(edit){
      const haze=grain(u,v,58,4,3),stain=grain(u,v,59,41,5);
      const film=.5*haze+.31*stain+.44*oxide+.17*fine;
      const rust=spots*ramp(.27-.18*spots,.695,film);
      const patina=spots*ramp(.03,.46,film+.35*stain);
      const c=.966-.098*years+.045*haze+.041*oxide+.026*zinc+.021*brush-.028*scuff-.079*patina;
      const abrasion=.31+.28*years+.078*haze-.063*oxide+.036*zinc+.043*brush;
      pixel(i,mix(c-.023,.59,rust),mix(c-.009,.347,rust),mix(c,.193,rust),
        .019*zinc+.015*brush+.024*fine-.047*scuff+.069*oxide+.17*rust,
        mix(abrasion+.094*scuff+.114*patina,.86,rust),(.97-.126*years)*(1-rust));
      return;
    }
    const l=.93+.026*zinc+.026*brush+.035*oxide-.05*scuff;
    pixel(i,l-.02,l-.01,l,.015*zinc+.015*brush+.021*fine-.063*scuff+.046*oxide,
      .35+.041*zinc+.04*brush-.047*oxide+.19*scuff,.94-.12*scuff);
  }

  function glass(i,u,v,fine){
    const pane=grain(u,v,60,2,3),trail=grain(u,v,61,84,5);
    if(edit){
      const rain=grain(u+.0034*grain(u,v,63,9),v,64,139,4);
      const dirt=spots*ramp(.13,.77,.46*rain+.38*trail+.41*grain(u,v,62,13)+.18*fine);
      const c=.456+.074*years+.027*pane+.167*dirt;
      pixel(i,c-.088+.045*years,c,c+.014,2.7*pane+.03*trail+.15*dirt,
        .061+.065*years+.014*trail+.139*dirt);
      return;
    }
    const dust=ramp(.55,.9,.62*trail+.38*grain(u,v,62,13)+.37*fine);
    const l=.47+.025*pane+.05*dust;
    pixel(i,l-.084,l,l+.012,2.7*pane+.03*trail,.081+.015*trail+.117*dust);
  }

  // Fine matte liner or opal diffuser. Light is evaluated in world space,
  // independent of these maps and the local UV phase of an instance.
  function liner(i,u,v,fine){
    const mottling=grain(u,v,311,9),dust=spots*ramp(.12,.72,grain(u,v,312,24,5)+.26*fine);
    const c=.969+.012*mottling+.013*fine-.11*years-.096*dust;
    pixel(i,c,c-.02*years,c-.04*years,.016*fine,
      (id==='lightStrip'?.34:.62)+.12*years+.073*dust+.024*fine);
  }

  function fabric(i,u,v,fine){
    // Two over, two under. The phase shifts by one yarn for each row.
    const n=40,x=u*n+.09*grain(u,v,71,6),y=v*n+.085*grain(u,v,72,7);
    const vertical=Math.cos(2*Math.PI*x),horizontal=Math.cos(2*Math.PI*y);
    const phase=.5+.5*Math.cos(.5*Math.PI*(x-y-.5));
    const thread=mix(horizontal,vertical,ramp(.24,.76,phase));
    const valley=ramp(.35,1,-thread);
    const l=.846+.092*thread+.034*phase+.069*fine+.055*grain(u,v,73,55,8);
    if(edit){
      const soil=spots*ramp(.12,.68,grain(u,v,74,5)+.23*thread+.18*fine);
      const c=l-.038+.132*years-.247*soil;
      pixel(i,c,c-.011*years,c-.038*years,.137*thread*(1-.36*years)+.035*fine,
        .78+.087*years-.07*thread+.058*fine-.25*soil,0,1-.28*valley);
      return;
    }
    pixel(i,l,l,l,.137*thread+.028*fine,.8-.07*thread+.062*fine,0,1-.28*valley);
  }

  function rubber(i,u,v,fine){
    const stipple=grain(u,v,81,79),bloom=grain(u,v,82,8)+.55*grain(u,v,83,29);
    const worn=ramp(.35,.92,bloom+.18*fine);
    if(edit){
      const polish=spots*ramp(.13,.9,bloom+.25*fine);
      const c=.812+.129*years+.036*stipple+.03*fine-.146*polish;
      pixel(i,c,c,c,(.104*stipple+.045*fine)*(1-.43*years)*(1-.68*polish),
        .709-.19*years-.24*polish+.075*stipple);
      return;
    }
    const l=.908+.034*stipple+.028*fine+.04*bloom-.08*worn;
    pixel(i,l,l,l,(.089*stipple+.045*fine)*(1-.63*worn),.674-.25*worn+.07*stipple);
  }

  // Local U follows the grain at zero. A half turn is the same axis.
  const setting=key=>weathering[key]??forgeSurfaces[id][key];
  const direction=id==='timber'?setting('grainDirection')%1:0;
  const cos=direction===.5?0:Math.cos(Math.PI*direction),sin=Math.sin(Math.PI*direction);
  const groove=setting('groove'),cracks=setting('cracks'),moisture=setting('damp');
  function timber(i,u,v,fine){
    // Rotating an ordinary tile breaks the repeat. Crossfade the matching
    // edge samples only in a narrow margin, skipping them for axial grain.
    const tilted=cos!==0&&sin!==0;
    const a=tilted?ramp(.86,1,u):0,b=tilted?ramp(.86,1,v):0;
    let light=0,relief=0,rough=0,shadow=0;
    for(let j=0;j<4;j++){
      const weight=(j&1?a:1-a)*(j&2?b:1-b);
      if(!weight)continue;
      const p=u-(j&1),q=v-(j>>1),x=p*cos+q*sin,y=q*cos-p*sin;
      // Bow the growth rings and open them around an elliptical knot.
      // Strands, grooves and the drying checks all follow that bend.
      const dx=x-Math.floor(x)-.36,dy=y-Math.floor(y)-.61;
      const distance=Math.sqrt(42*dx*dx+172*dy*dy)*(1+.14*grain(x,y,180,15));
      const knot=1-ramp(.16,.58,distance);
      const bend=.056*grain(x,y,181,2,4)+.013*grain(x,y,182,6,7);
      const t=y+bend-dy*(1-ramp(.22,1.44,distance));
      const ribbon=grain(x,t,183,2,13),strand=grain(x,t,184,8,169);
      const wave=2*Math.PI*(41*t+.53*ribbon+.091*grain(x,t,185,4,47));
      const late=(.61+.27*ribbon)*ramp(.47,.99,Math.cos(wave)+.24*strand)
        +.39*ramp(.54,.96,Math.cos(2*wave+3*ribbon));
      const pore=ramp(.36,.92,.71*strand+.36*fine+.33*late);
      const check=9*t+.29*grain(x,t,186,3,7)+.036*grain(x,t,189,11,17)+.027*strand;
      const line=1-ramp(.004,.023+.012*cracks,Math.abs(check-Math.round(check)));
      const split=cracks*line*ramp(.59-.66*cracks,.93-.63*cracks,grain(x,t,187,4,8));
      const patch=.71*grain(x,t,188,4,5)+.37*grain(x,t,190,6,21);
      // Small offcuts can miss broad patches. Fine marks collect in pores too.
      const soil=spots*(.8*ramp(.18,.78,patch+.23*strand+.16*fine)
        +.48*ramp(.25,.83,.64*grain(x,t,198,55)+.62*fine+.31*pore));
      const wet=moisture*(.41+.59*ramp(-.42,.52,patch+.34*ribbon+.25*late));
      const cut=groove*(.71*late+.48*pore);
      const eye=knot*(.19+.09*strand+.063*Math.cos(33*distance))+.26*(1-ramp(.08,.26,distance));
      light+=weight*(.952-.115*years+.087*ribbon+.078*strand+.033*fine
        -.12*late-.117*cut-.48*split-.18*soil-.23*wet-eye);
      relief+=weight*(.09*strand+.038*fine-.91*cut-1.79*split-.44*eye-.11*pore);
      rough+=weight*(.45+.22*years+.07*strand+.16*cut+.25*split+.11*soil-.28*wet);
      shadow+=weight*(1-.21*cut-.39*split);
    }
    // Keep the bulk of the wood colour in the author's vertex tint.
    pixel(i,light,light*(.887+.052*years),light*(.732+.127*years),relief,rough,0,shadow);
  }

  const glaze=setting('glaze'),crazing=setting('crazing');
  function ceramic(i,u,v,fine){
    const body=grain(u,v,191,8,6),sand=grain(u,v,192,103);
    const speck=ramp(.59,.91,.66*sand+.77*fine+.13*body);
    const fleck=spots*ramp(.13,.72,body+.39*sand+.23*fine);
    // The glaze softens throwing marks and pinholes. Hairlines gather in
    // the gaps between adjacent cells, with smaller cracks inside them.
    const ripple=grain(u,v+.005*body,193,6,53);
    let seam=0;
    if(crazing){
      const x=u+.026*grain(u,v,194,6)+.006*grain(u,v,195,17);
      const y=v+.025*grain(u,v,196,6)+.006*grain(u,v,197,15);
      const main=1-ramp(.001,.028,crystal(x,y,7,true));
      const branch=1-ramp(.001,.039,crystal(x+.31,y+.16,13,true));
      seam=crazing*Math.max(main,branch*crazing*.58*ramp(-.61,.38,body));
    }
    const grit=.63*fine+.37*sand;
    const base=.925+.052*glaze-.093*years+.024*body+(.058-.04*glaze)*grit;
    const c=base-.085*fleck-(.068+.21*spots)*speck-(.25+.25*years)*seam;
    const relief=(.107*grit+.042*ripple-.153*speck)*(1-.85*glaze)+.03*body-.066*seam;
    const rough=.79-.69*glaze+.098*years+(.09-.062*glaze)*grit+.09*fleck+.22*seam;
    const earth=.049*(1-glaze)+.026*years+.072*fleck+.044*seam;
    pixel(i,c,c-.43*earth,c-earth,relief,rough,0,1-.1*speck-.16*seam);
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
      // Rain gathers at the sill ends and trails into the storey below.
      const depth=b<.29?.29-b:1.29-b;
      const runoff=detail*spots*(1-ramp(0,.57,depth))*ramp(-.25,.73,drip+.46*fine)
        *(.26+.57*(1-ramp(0,.17,Math.abs(side))));
      const c=w-(b<.052?.17:0)-.14*ramp(.81,.986,b)-.095*ramp(.3,.96,drip)-runoff;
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

  const sample=({concrete:slab,wetConcrete:slab,chippedPaint:paint,paintedMetal:paint,
    steel,sheetMetal,oxidizedSteel,glass,clearGlass:glass,interior:liner,lightStrip:liner,
    fabric,rubber,apartments:wall,curtainWall:wall,timber,ceramic})[id];
  const metal=detail&&['sheetMetal','paintedMetal','steel','oxidizedSteel'].includes(id);
  for(let y=0;y<size;y++)for(let x=0;x<size;x++){
    const u=(x+.5)/size,v=(y+.5)/size;
    const fine=grain(u,v,100,247);
    sample(y*size+x,u,v,fine);
    if(metal)metalDetail(y*size+x,u,v,fine);
    if(gloss){
      // Sharpen the reflected environment without repainting the surface.
      // Zinc retains a wider highlight than rolled sheet. Enamel can shine
      // over an intact film, but oxide must stay matte even at full polish.
      const k=4*(y*size+x),rough=orm[k+1]/255,metallic=orm[k+2]/255;
      const enamel=id==='paintedMetal';
      const mask=enamel?1:ramp(.16,.79,metallic);
      const floor=id==='sheetMetal'?.045:enamel?.095-.046*metallic:.122;
      const polished=Math.min(rough,floor+.16*rough);
      orm[k+1]=byte(mix(rough,polished,gloss*mask));
    }
    if(facade){
      // Keep the pane mask used for occupancy and the frame relief intact.
      const k=4*(y*size+x),pane=orm[k+1]<76;
      const streak=.65*grain(u,v,131,43,4)+.35*grain(u,v,132,149,14)+.25*fine;
      const film=spots*ramp(.115,.681,streak);
      const fade=pane?.036-.121*years-.227*film:.067-.179*years-.248*film;
      for(let c=0;c<3;c++)color[k+c]=byte(color[k+c]/255*(1+fade-.026*years*c));
      if(pane)orm[k+1]=Math.min(65,byte(orm[k+1]/255+.071*years+.081*film));
      else orm[k+1]=byte(orm[k+1]/255+.068*years+.064*film);
    }else if(!edit&&weathering&&(id==='concrete'||id==='chippedPaint'||id==='steel'))age(y*size+x,u,v,fine);
  }
  // Centred, periodic differences. Preserve feature slope across texture sizes.
  const slope=size/(2000*forgeSurfaces[id].meters);
  for(let y=0;y<size;y++)for(let x=0;x<size;x++){
    const i=y*size+x,k=4*i;
    const s=id==='wetConcrete'?slope*ramp(28,120,orm[k+1]):slope;
    // A reflected texel at the waterline still reads neighbouring heights.
    const field=bed&&orm[k+1]<=127?bed:height;
    const nx=s*(field[y*size+(x+size-1)%size]-field[y*size+(x+1)%size]);
    const ny=s*(field[(y+size-1)%size*size+x]-field[(y+1)%size*size+x]);
    const half=.5/Math.sqrt(nx*nx+ny*ny+1);
    normal[k]=byte(.5+nx*half);normal[k+1]=byte(.5+ny*half);
    normal[k+2]=byte(.5+half);normal[k+3]=255;
  }
  return {color,normal,orm};
}
