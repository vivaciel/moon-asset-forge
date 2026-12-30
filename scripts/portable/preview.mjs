// Static, CPU-only counterpart to scripts/preview.py. Input is the exported
// triangle mesh, including vertex paint. No browser, Python or temporary files.
import * as pictureFS from 'node:fs';
import * as picturePath from 'node:path';
import * as pictureZlib from 'node:zlib';

// Older sandbox runtimes provide deflateSync but lack zlib.crc32.
function pictureCRC(block) {
  if (pictureZlib.crc32) return pictureZlib.crc32(block);
  let crc = -1;
  for (const byte of block) {
    crc ^= byte;
    for (let i=0;i<8;i++) crc=(crc>>>1) ^ ((crc&1) ? 0xedb88320 : 0);
  }
  return (crc ^ -1) >>> 0;
}

function portablePreview(job, picked) {
  const {input, output, view, flags, lights, ranges} = job;
  const read = p => JSON.parse(pictureFS.readFileSync(p));
  const flag = key => flags.find(s => s.startsWith('--' + key + '='))?.slice(key.length+3);
  const relative = name => picturePath.relative(picturePath.dirname(view), name).split(picturePath.sep).join('/');
  const like = flag('like'), compare = flag('compare'), eyeIndex = flags.indexOf('--eye');
  const previous = like ? read(like) : {};
  if (like && previous?.format !== 'forge-preview@1') throw Error('需要已有的 preview.json');

  function card(key) {
    const name = flag(key);
    if (!name) return previous[key] ?? null;
    if (name === 'none') return null;
    const stock = key === 'art' ? picked.get(name) : Object.hasOwn(lights, name) && lights[name];
    const doc = pictureFS.existsSync(name) ? read(name) : stock ? JSON.parse(stock) : null;
    if (!doc) throw Error('无效的画法文件 ' + name);
    return doc;
  }

  function color(value, key) {
    if (typeof value !== 'string' || !/^#[a-f\d]{6}$/i.test(value)) throw Error(key + ' 需要 #RRGGBB');
    return [...Buffer.from(value.slice(1), 'hex')];
  }

  function lighting(s) {
    const keys = ['line','dots','grain','shadow'];
    if (!Number.isInteger(s?.bands) || s.bands < 2 || s.bands > 8 ||
        Object.keys(s).some(k => ![...keys,'bands','relief'].includes(k)) ||
        [...keys, ...('relief' in s ? ['relief'] : [])].some(k => !Number.isFinite(s[k]) || s[k]<0 || s[k]>1))
      throw Error('需要有效的 forge-render@1 光影参数');
    return s;
  }

  function finish(spec) {
    if (spec === undefined) return {};
    const weights=['source','blend','separation','height','contact','edgeLight','fiber','pigment','glow','haze','brush','valley','defocus'];
    const keys=['settings','sky','layers','pixel',...weights];
    if (!spec || typeof spec!=='object' || Object.keys(spec).some(k=>!keys.includes(k)) ||
        weights.some(k=>k in spec && !(Number.isFinite(spec[k]) && spec[k]>=0 && spec[k]<=1)) ||
        ('pixel' in spec && !(Number.isInteger(spec.pixel) && spec.pixel>=2 && spec.pixel<=16)) ||
        ('layers' in spec) !== ('blend' in spec) || (('separation' in spec || 'height' in spec) && !spec.layers))
      throw Error('无效的 art.print');
    function ramp(name,min,max) {
      if (!(name in spec)) return;
      const list=spec[name];
      if (!Array.isArray(list) || list.length<min || list.length>max) throw Error('无效的 art.print.'+name);
      return list.map(v=>color(v,name));
    }
    return {...spec,settings:lighting(spec.settings),sky:ramp('sky',2,2),layers:ramp('layers',2,8)};
  }

  function look({art, render, paletteOnly}) {
    const paint = {};
    if (art != null) {
      const keys = 'paper ink dark wood ground leaf red gold light shade'.split(' ');
      if (art.format !== 'forge-art@1' || Object.keys(art.palette ?? {}).length !== keys.length)
        throw Error('画风需要 forge-art@1 配色');
      for (const key of keys) paint[key] = color(art.palette[key],key);
    }
    if (render != null && render.format !== 'forge-render@1') throw Error('需要 forge-render@1 光影参数');
    const profile = finish(art?.print);
    const style = paletteOnly ? {} : profile;
    return {paint, style, settings:render == null ? style.settings : lighting(render.settings)};
  }

  const clamp = x => Math.max(0, Math.min(255, x));
  const dot = (a,b) => a[0]*b[0] + a[1]*b[1] + a[2]*b[2];
  const sub = (a,b) => [a[0]-b[0], a[1]-b[1], a[2]-b[2]];
  const cross = (a,b) => [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]];
  const vector = a => Array.isArray(a) && a.length===3 && a.every(Number.isFinite);
  function unit(v) {
    if (!vector(v) || !Math.hypot(...v)) throw Error('需要非零方向，请检查机位和模型三角面');
    const length = Math.hypot(...v);
    return v.map(x => x/length);
  }
  const sun = unit([-.55,.93,.34]);
  function axes(eye) {
    const z = unit(eye);
    const x = unit(cross(z[0] || z[2] ? [0,1,0] : [0,0,-1], z));
    return [x,cross(x,z),z];
  }

  function load(path) {
    const points = [], colors = [], faces = [], normals = [];
    const invalid = () => { throw Error(path + ' 需要 Forge 带顶点色的三角形 OBJ'); };
    if ((job.obj?.length ?? pictureFS.statSync(path).size) > 128*1024*1024) throw Error('轻量预览只支持 128 MiB 以内的 OBJ');
    for (const row of (job.obj ?? pictureFS.readFileSync(path, 'utf8')).split(/\r?\n/)) {
      if (!row || row.startsWith('#')) continue;
      const [op,...args] = row.trim().split(/\s+/);
      const values = args.map(Number);
      if (op === 'v') {
        if (values.length !== 6 || !values.every(Number.isFinite) ||
            values.slice(3).some(x=>x<0 || x>1)) invalid();
        points.push(values.slice(0,3));
        colors.push(values.slice(3).map(x => Math.round(x*255)));
      } else if (op === 'f') {
        const indices = values.map(i => i-1);
        if (indices.length !== 3 || indices.some(i => !Number.isInteger(i) || !points[i])) invalid();
        const [a,b,c] = indices.map(i => points[i]);
        normals.push(unit(cross(sub(b,a),sub(c,a))));
        faces.push(indices);
      } else invalid();
      if (points.length>500000 || faces.length>1000000) throw Error('轻量预览请拆分模型或使用原生版');
    }
    if (!faces.length) invalid();
    return {points, colors, faces, normals};
  }

  function frame(objects, eye, aspect, fixed) {
    if (fixed) {
      if (!vector(fixed.eye) || !vector(fixed.center) || !Number.isFinite(fixed.width) || fixed.width<=0)
        throw Error('无效的预览机位');
      return fixed;
    }
    const basis = axes(eye);
    const min = [Infinity,Infinity,Infinity], max = min.map(x => -x);
    for (const {points} of objects) for (const p of points) for (let i=0;i<3;i++) {
      const value = dot(p,basis[i]);
      min[i] = Math.min(min[i],value);
      max[i] = Math.max(max[i],value);
    }
    const mid = min.map((v,i) => (v+max[i])/2);
    const center = mid.map((_,i) => dot(mid,basis.map(axis=>axis[i])));
    return {eye,center,width:Math.max(max[0]-min[0], (max[1]-min[1])*aspect)/.91};
  }

  function project(points, camera, w, h) {
    const basis = axes(camera.eye), ratio = w/camera.width;
    return points.map(p => {
      const r = sub(p,camera.center);
      return [dot(r,basis[0])*ratio+w/2, dot(r,basis[1])*ratio+h/2, dot(r,basis[2])*ratio];
    });
  }

  // A shadow pass needs depth only. The camera pass also tracks the winning
  // face and a real in-frame sample per owner, prior to depth testing.
  function raster(obj, camera, w, h, shadow, probe) {
    const pixels = project(obj.points,camera,w,h);
    const z = new Float32Array(w*h).fill(-Infinity);
    const ids = shadow ? null : new Int32Array(w*h).fill(-1);
    const u = shadow ? null : new Float32Array(w*h);
    const v = shadow ? null : new Float32Array(w*h);
    let owner=0;
    for (let i=0;i<obj.faces.length;i++) {
      if (probe && i>=ranges[owner][0]) owner++;
      if (probe) probe.owners[i]=owner;
      const [ia,ib,ic]=obj.faces[i], a=pixels[ia], b=pixels[ib], c=pixels[ic];
      const e=sub(b,a), f=sub(c,a), det=e[0]*f[1]-e[1]*f[0];
      if (Math.abs(det)<1e-9) continue;
      const x0=Math.max(0,Math.ceil(Math.min(a[0],b[0],c[0]))), x1=Math.min(w-1,Math.max(a[0],b[0],c[0]));
      const y0=Math.max(0,Math.ceil(Math.min(a[1],b[1],c[1]))), y1=Math.min(h-1,Math.max(a[1],b[1],c[1]));
      for(let y=y0;y<=y1;y++) for(let x=x0;x<=x1;x++) {
        const s=((x-a[0])*f[1]-(y-a[1])*f[0])/det;
        const t=((y-a[1])*e[0]-(x-a[0])*e[1])/det;
        if (s < -1e-8 || t < -1e-8 || s+t>1.00000001) continue;
        const k=y*w+x, d=a[2]+s*e[2]+t*f[2];
        if (probe && probe.samples[owner]<0) probe.samples[owner]=k;
        if (d<=z[k]) continue;
        z[k]=d;
        if (!shadow) { ids[k]=i; u[k]=s; v[k]=t; }
      }
    }
    return {pixels,z,ids,u,v};
  }

  function hidden({owners,samples}, ids) {
    const seen = new Set();
    for(const id of ids) if(id>=0) seen.add(owners[id]);
    if (info.selected) {
      if ([...seen].some(i=>ranges[i][1]===info.selected)) {
        info.visibility='visible';
        return;
      }
      info.visibility='unsampled';
    }
    const groups=new Map();
    let count=0;
    samples.forEach((k,i) => {
      if (k<0 || seen.has(i) || ids[k]<0) return;
      const id=ranges[i][1], behind=ranges[owners[ids[k]]][1];
      if (info.selected) {
        if (id!==info.selected) return;
        info.visibility='hidden';
      }
      const key=id.replace(/(?:[_/-]-?[0-9]+)+$/, '');
      if (!groups.has(key)) groups.set(key,{count:0,front:new Map()});
      const group=groups.get(key);
      if (!group.front.has(behind)) group.front.set(behind,{id,behind,n:0});
      group.front.get(behind).n++;
      group.count++; count++;
    });
    if (!count) return;
    const examples=[...groups.values()].sort((a,b)=>b.count-a.count).slice(0,3).map(group=>{
      const {id,behind}=[...group.front.values()].sort((a,b)=>b.n-a.n)[0];
      return {id,behind,count:group.count};
    });
    return {count,examples,hint:'本机位有投影但未露出。按编号归组，behind 是示例采样点前方的物件。贴面搜「贴在上面」。'};
  }

  // Match the RGB families and lighting parameters in print_shading.py.
  function block(rgb, p, style) {
    if (!p.paper || style.source===1) return rgb;
    const [r,g,b]=rgb, value=r*.28+g*.58+b*.14;
    let out=value>146 ? p.ground : p.wood;
    if (g>r*1.05 || b>r*1.1) out=p.leaf;
    if (r>165 && r>g*1.95) out=p.red;
    if (r>198 && g>124 && b<g*.62) out=p.gold;
    if (value<70 && b<96) out=p.dark;
    if (r>175 && g>90 && g<130 && b<82) out=p.wood.map((c,i)=>.46*c+.54*p.gold[i]);
    if (value>211) out=p.light;
    const scale=.89+.13*Math.max(-.9,Math.min(1,(value-72)/90));
    if (style.source===undefined) return out.map((c,i)=>clamp(c*scale+.05*(rgb[i]-c)));
    return out.map((c,i)=>clamp(c*scale*(1-style.source)+style.source*rgb[i]));
  }

  const info = {format:'forge-preview@1', model:relative(input), art:card('art'), render:card('render')};
  // A new complete look replaces inherited lighting. A light supplied on
  // this call still wins. Snapshots carry all data, never an external path.
  if (info.art?.print) {
    if (flag('art') && !flag('render')) info.render=null;
    if (flag('render')==='none' || (!flag('art') && !flag('render') && previous.paletteOnly))
      info.paletteOnly=true;
  }
  if (job.recipe) info.recipe=relative(job.recipe);
  else if (like && typeof previous.model==='string' && typeof previous.recipe==='string' &&
           picturePath.resolve(picturePath.dirname(like),previous.model)===picturePath.resolve(input))
    info.recipe=relative(picturePath.resolve(picturePath.dirname(like),previous.recipe));

  const kept = flags.filter(s=>s.startsWith('--keep=')).map(s=>s.slice(7));
  const keep = kept.length ? (kept.length===1 && kept[0]==='none' ? [] : kept) : previous.keep??[];
  const level = flag('mist')==null ? previous.mist??0 : Number(flag('mist'));
  if (level) info.mist=level;
  if (keep.length) info.keep=keep;
  const same = compare && pictureFS.realpathSync(compare)===pictureFS.realpathSync(input);
  if (compare) info.comparison = same && (flag('art') || flag('render') || flag('mist')!=null || kept.length) ? 'looks' : 'models';
  const current=look(info), left=info.comparison==='looks' ? look(previous) : current;
  const model=load(input);
  const objects=compare ? [same ? model : load(compare),model] : [model];
  const fixed=like && eyeIndex<0;
  if (fixed && (!previous.camera || !previous.light)) throw Error('缺少机位或光源');
  const eye=eyeIndex<0 ? [.39,.88,1] : flags.slice(eyeIndex+1,eyeIndex+4).map(Number);
  info.camera=frame(objects,eye,4/3,fixed && previous.camera);
  const detail=flag('detail-view');
  if (detail) {
    const {id,center,width}=JSON.parse(detail);
    info.camera={eye:info.camera.eye,center,width};
    info.selected=id;
  }
  info.light=frame(objects,sun,1,fixed && previous.light);
  const size=job.obj ? 1024 : 2048;
  if (fixed && objects.some(obj=>project(obj.points,info.light,size,size)
      .some(([x,y])=>x<1||y<1||x>=size-1||y>=size-1))) info.light=frame(objects,sun,1);

  const width=job.obj ? 400 : compare ? 1800 : 1200, height=width/(objects.length*4/3);
  const stride=width*3+1, data=Buffer.alloc(stride*height);
  function layers(obj, report) {
    const old = !report && info.comparison==='looks';
    const mist=old ? previous.mist??0 : level, keys=old ? previous.keep??[] : keep;
    if (!Number.isFinite(mist) || mist<0 || mist>1) throw Error('--mist 应在 0 到 1 之间');
    if (!Array.isArray(keys) || keys.some(k=>typeof k!=='string'||!k)) throw Error('invalid --keep IDs');
    let rows = report || same ? ranges : [];
    if (rows.length || keys.length || previous.faceRanges) {
      const hash = shelfHash('sha256').update(pictureFS.readFileSync(report ? input : compare)).digest('hex');
      if (!rows.length && hash===previous.modelHash) rows=previous.faceRanges??[];
      if (!Array.isArray(rows) || rows.length>20000) throw Error('invalid face ranges');
      if (rows.length && report) Object.assign(info,{modelHash:hash,faceRanges:rows});
    }
    if (!keys.length) return {mist};
    if (!rows.length) throw Error('--keep 需要从配方出图，或沿用同一 OBJ 的预览记录');
    const mask=new Uint8Array(obj.faces.length), found=new Set();
    let start=0;
    for (const [end,name] of rows) {
      if (!Number.isInteger(end) || end<=start || end>mask.length || typeof name!=='string')
        throw Error('面范围与模型不符');
      for (const key of keys) if (key===name || name.startsWith(key+'/')) {
        mask.fill(1,start,end);
        found.add(key);
      }
      start=end;
    }
    if (start!==mask.length) throw Error('面范围与模型不符');
    for (const key of keys) if (!found.has(key)) throw Error('--keep 找不到可绘制的主体 '+key);
    return {mist,mask};
  }
  // Sample only nearby geometry above the visible tangent plane. A planar
  // surface tilted toward the camera must not cast a shadow on itself.
  function contacts(w,h,z) {
    const taps=[];
    for (const r of [w/380,w/120]) for (let n=0;n<8;n++) {
      const x=Math.round(r*Math.cos(n*Math.PI/4)), y=Math.round(r*Math.sin(n*Math.PI/4));
      taps.push([x,y,x+y*w]);
    }
    return (k,normal)=>{
      const x=k%w, y=Math.floor(k/w);
      let total=0;
      for (const [dx,dy,step] of taps) {
        if (x+dx<0 || x+dx>=w || y+dy<0 || y+dy>=h) continue;
        const dz=z[k+step]-z[k], reach=w/45;
        if (Math.abs(dz)>=reach) continue;
        const rise=normal[0]*dx+normal[1]*dy+normal[2]*dz;
        total+=Math.max(0,rise/Math.sqrt(dx*dx+dy*dy+dz*dz+1)-.06)*(1-Math.abs(dz)/reach);
      }
      return Math.min(1,total/5);
    };
  }

  // Only distant samples contribute to the background focus plane. Keep
  // front silhouettes and protected details sharp, even at depth breaks.
  function defocus(pixels,w,h,z,ids,mask,amount) {
    const far=new Uint8Array(z.length);
    for (let k=0;k<z.length;k++) far[k]=z[k]<-.08*w && !mask?.[ids[k]] ? 1 : 0;
    const radius=Math.max(1,Math.round(w*amount/120));
    const temp=new Uint8ClampedArray(pixels.length);
    for (let pass=0;pass<2;pass++) {
      const src=pass ? temp : pixels, dst=pass ? pixels : temp;
      const step=pass ? w : 1, len=pass ? h : w;
      for (let l=0;l<(pass ? w : h);l++) {
        let n=0, r=0, g=0, b=0;
        const start=pass ? l : l*w;
        for (let i=-radius;i<len;i++) {
          const u=start+(i+radius)*step, v=start+(i-radius-1)*step;
          if (i+radius<len && far[u]) { n++; r+=src[3*u]; g+=src[3*u+1]; b+=src[3*u+2]; }
          if (i>radius && far[v]) { n--; r-=src[3*v]; g-=src[3*v+1]; b-=src[3*v+2]; }
          const k=start+i*step;
          if (i<0 || !far[k]) continue;
          const t=Math.min(1,(-z[k]/w-.08)*7);
          dst[3*k]=src[3*k]*(1-t)+r*t/n;
          dst[3*k+1]=src[3*k+1]*(1-t)+g*t/n;
          dst[3*k+2]=src[3*k+2]*(1-t)+b*t/n;
        }
      }
    }
  }

  // A repeatable lattice for paper fibres and marks anchored to the mesh.
  // Use the same integer permutation as the NumPy renderer.
  const lattice=Float32Array.from({length:65536},(_,i)=>{
    let a=Math.imul(i^(i>>>7),0x45d9f3b);
    a=Math.imul(a^(a>>>16),0x45d9f3b);
    return ((a^(a>>>16))>>>0)/2147483648-1;
  });
  function noise(x,y) {
    const a=Math.floor(x), b=Math.floor(y);
    const i=a&255, j=(a+1)&255, k=(b&255)*256, l=((b+1)&255)*256;
    const u=x-a, v=y-b;
    return (lattice[k+i]*(1-u)+lattice[k+j]*u)*(1-v)+(lattice[l+i]*(1-u)+lattice[l+j]*u)*v;
  }

  // The support is visible on bare paper too. Light from behind is
  // interrupted by broad clouds, with finer diffusion on the far plane.
  function ground(x,y,w,style) {
    const u=x/w, v=y/w;
    let light=0;
    if (style.fiber) {
      const flecks=noise(u*521,v*514)+.6*noise(u*1251,v*1148);
      const thread=noise(u*14,v*570)+noise(u*622,v*21);
      light=style.fiber*(22*flecks+10*thread+11*noise(u*22,v*33)+8*noise(u*86,v*62));
    }
    if (style.haze) {
      const fog=noise(6*u,2*v)+.31*noise(16*u,7*v)+.13*noise(31*u,19*v);
      const distance=(u-.63)**2+(v-.41)**2;
      light+=style.haze*(47*fog-171*distance+12*noise(841*u,822*v));
    }
    return light;
  }

  // Collect only visible light sources. Scatter from a small irradiance
  // grid so a covered window cannot glow through the roof that hides it.
  function scatter(pixels,w,h,ids,gain) {
    const step=Math.max(1,Math.round(w/200));
    const cols=Math.ceil(w/step), rows=Math.ceil(h/step);
    const field=new Float32Array(cols*rows);
    for (let k=0;k<ids.length;k++) {
      if (ids[k]<0) continue;
      const energy=Math.min(1,(pixels[3*k]+pixels[3*k+1]-338)/100);
      if (energy>0) field[Math.floor(k%w/step)+Math.floor(k/w/step)*cols]+=energy/(step*step);
    }
    const light=new Float32Array(field.length);
    for(let k=0;k<field.length;k++) if(field[k]) {
      const x=k%cols,y=Math.floor(k/cols);
      for(let b=Math.max(-9,-y);b<=Math.min(9,rows-1-y);b++)
        for(let a=Math.max(-9,-x);a<=Math.min(9,cols-1-x);a++)
          light[k+b*cols+a]+=field[k]*.42/(1+.37*(a*a+b*b))**2;
    }
    for(let k=0;k<ids.length;k++) {
      const x=Math.max(0,(k%w+.5)/step-.5), y=Math.max(0,(Math.floor(k/w)+.5)/step-.5);
      const i=Math.floor(x), j=Math.floor(y), u=x-i, v=y-j;
      const a=j*cols+i, b=j*cols+Math.min(i+1,cols-1), d=j+1<rows?cols:0;
      const f=(light[a]*(1-u)+light[b]*u)*(1-v)+(light[a+d]*(1-u)+light[b+d]*u)*v;
      if (f>0) for (let c=0;c<3;c++) pixels[3*k+c]+=(255-pixels[3*k+c])*gain*f/(1+f);
    }
  }

  function render(obj, {paint,settings,style}, offset, report) {
    const {mist,mask}=layers(obj,report);
    // Pixel art samples actual faces, their normals and light visibility on
    // a coarse grid. Never sample a resized photograph of a shaded scene.
    const panel=width/objects.length;
    const w=style.pixel ? 4*Math.round(panel/(4*style.pixel)) : 2*panel, h=w*3/4;
    const probe=report && ranges.length ? {owners:new Int32Array(obj.faces.length),
      samples:new Int32Array(ranges.length).fill(-1)} : null;
    if (probe && ranges.at(-1)[0]!==obj.faces.length) throw Error('面范围与模型不符');
    const shadow=raster(obj,info.light,size,size,true);
    const {z,ids,u,v}=raster(obj,info.camera,w,h,false,probe);
    if (probe) info.occlusion=hidden(probe,ids);
    const colors=obj.colors.map(rgb=>block(rgb,paint,style));
    const strength=obj.normals.map(n=>Math.max(0,Math.min(1,dot(n,sun))));
    const basis=axes(info.camera.eye);
    const viewNormals=style.contact || style.edgeLight ? obj.normals.map(n=>basis.map(a=>dot(a,n))) : null;
    const ambient=style.contact ? contacts(w,h,z) : null;
    let low=Infinity, high=-Infinity;
    if (style.height || style.valley) for (const p of obj.points) { low=Math.min(low,p[1]); high=Math.max(high,p[1]); }
    const paper=paint.paper??[247,245,238], ink=paint.ink??[39,29,51], shade=paint.shade??[55,52,87];
    const air=paper.map((v,i)=>.72*v+.28*[130,192,235][i]);
    const neighbours=[[-w,.83],[w,-.83],[-1,.55],[1,-.55]];
    const pixels=new Uint8ClampedArray(w*h*3);
    for (let k=0;k<ids.length;k++) {
      const i=ids[k], a=3*k;
      const texture=style.fiber || style.haze ? ground(k%w,Math.floor(k/w),w,style) : 0;
      if (i<0) {
        if (!style.sky) { pixels[a]=paper[0]; pixels[a+1]=paper[1]; pixels[a+2]=paper[2]; continue; }
        const y=2*Math.floor(k/w)/h-1, x=2*(k%w)/w-1;
        const top=style.sky[0], end=style.sky[y<0 ? 0 : 1], side=.24*x*x*(1-y*y);
        for(let j=0;j<3;j++) pixels[a+j]=paper[j]+(end[j]-paper[j])*y*y+(top[j]-paper[j])*side+texture;
        continue;
      }
      const [p,q,r]=obj.faces[i], b=u[k], c=v[k], t=1-b-c;
      const l=shadow.pixels[p], m=shadow.pixels[q], n=shadow.pixels[r];
      const sx=Math.round(l[0]*t+m[0]*b+n[0]*c), sy=Math.round(l[1]*t+m[1]*b+n[1]*c);
      const lit=l[2]*t+m[2]*b+n[2]*c+2.2>=shadow.z[sy*size+sx] ? 1 : 0;
      let edge=0, rim=0, tint=0, light=0, grain=0;
      const normal=obj.normals[i], vn=viewNormals?.[i];
      const occluded=ambient ? style.contact*ambient(k,vn) : 0;
      const grazing=vn ? (1-Math.min(1,Math.abs(vn[2])))**3 : 0;
      const bounce=(style.edgeLight??0)*grazing*(.25+.75*lit*strength[i]);
      // Stretch the bristles down the slope. A slower field turns them
      // together, so marks bunch up at folds instead of repeating stripes.
      let dry=0, deposit=0, pool=0, cloud=0;
      if (style.brush || style.pigment) {
        const A=obj.points[p], B=obj.points[q], C=obj.points[r];
        const x=(A[0]*t+B[0]*b+C[0]*c)/info.light.width;
        const y=(A[1]*t+B[1]*b+C[1]*c)/info.light.width;
        const z0=(A[2]*t+B[2]*b+C[2]*c)/info.light.width;
        const u=x+.26*z0, v=y+.17*z0;
        const fold=noise(19*u,16*v)+.28*noise(49*u,32*v);
        const drag=u+.027*fold+.004*noise(90*u,72*v);
        dry=noise(drag*294,v*26)+.48*noise(drag*836,v*119);
        const vein=noise(54*u,168*v+5*fold);
        const slope=1-.87*Math.max(0,normal[1])**5;
        pool=slope*(.56*fold+.43*dry+.35*vein);
        deposit=slope*Math.max(0,1-Math.abs(dry+.22)*6)*Math.max(0,vein+.43);
        if (style.valley) {
          const wind=noise(x*9,z0*7);
          cloud=noise(x*19,z0*46+3*wind)+.55*noise(x*53,z0*112+5*wind)+.68*wind;
        }
      }
      if (settings) {
        if (settings.line || settings.relief) for (const [step,sign] of neighbours) for (let d=1;d<=(style.pixel?1:2);d++) {
          if (style.settings && Math.abs(step)===1 && ((step<0 && k%w<d) || (step>0 && k%w>=w-d))) continue;
          const j=k+step*d, other=ids[j]??-1;
          if (other===i) continue;
          const gap=z[k]-z[j];
          const mark=(other<0 || gap>3.5*d ? 1 : gap>=0 && dot(normal,obj.normals[other])<.58 ? .52 : 0)
            *(d===1 ? 1 : .72);
          edge=Math.max(edge,mark);
          if (Math.abs(mark*sign)>Math.abs(rim)) rim=mark*sign;
        }
        const bands=settings.bands-1;
        const x=k%w, y=Math.floor(k/w);
        const screen=style.pixel ? ((x+y)%2 ? .072 : -.072) : 0;
        light=(.33+.67*Math.round(strength[i]*bands+screen)/bands)*lit;
        const dots=settings.dots && Math.cos(.59*x+.31*y)+Math.cos(.59*y-.31*x)>.65;
        tint=(1-light)*settings.shadow*(dots ? 1+settings.dots : 1);
        grain=((Math.imul(k^41,0x9e3779b1)>>>0)/2147483648-1)*255*settings.grain;
        if (style.brush) {
          edge*=Math.min(1,1-style.brush*Math.max(0,.42+dry*.39));
          tint*=1+style.brush*dry*.12;
        }

      }
      const source=mask?.[i] ? obj.colors : colors;
      const ramp=style.layers;
      const fade=(mist || ramp || style.brush || style.pigment || style.haze || style.valley) && !mask?.[i] ? Math.max(0,Math.min(1,.5-1.6*z[k]/w)) : 0;
      const amount=mist*fade*fade*(3-2*fade);
      // Facing separates upright forms from the ground at the same distance.
      const shift=(style.separation??0)*(Math.max(0,normal[1])-.64);
      let depth=fade;
      let fog=0;
      if ((style.height || style.valley) && high>low) {
        const y=obj.points[p][1]*t+obj.points[q][1]*b+obj.points[r][1]*c;
        const level=(y-low)/(high-low);
        depth+=(style.height??0)*(level-depth)+(style.pigment??0)*(.143*pool+.054*dry);
        // A low cloud bank follows world height, not a band on the image.
        if (style.valley && !mask?.[i]) {
          const f=Math.max(0,Math.min(1,1.03-2.84*level+.21*cloud+.064*dry));
          const cover=.38+.62*Math.max(0,normal[1]);
          fog=style.valley*f*f*(3-2*f)*(.58+.38*cover+.04*fade);
          fog*=.59+.41*Math.max(cover,fade);
        }
      }
      const layer=ramp ? Math.max(0,Math.min(1,depth+shift))*(ramp.length-1) : 0;
      const lo=Math.floor(layer);
      for(let channel=0;channel<3;channel++) {
        const rgb=source[p][channel]*t+source[q][channel]*b+source[r][channel]*c;
        let tone=rgb*(.63+lit*(.08+.52*strength[i]));
        if (settings) {
          tone=rgb*(1.06-.89*tint)+shade[channel]*.71*tint;
          const accent=(settings.relief??0)*rim;
          tone+=(255-tone)*Math.max(0,accent)*(.36+.64*light);
          tone*=1+.54*Math.min(accent,0);
          tone+=(ink[channel]-tone)*edge*settings.line+grain;
        }
        if (ramp && !mask?.[i]) {
          const start=ramp[lo][channel], end=ramp[Math.ceil(layer)][channel];
          // Preserve shadow modelling and fine creases under height pigments.
          const volume=1-(style.height??0)*(.28*tint+.42*edge*settings.line);
          tone+=((start+(end-start)*(layer-lo))*volume-tone)*style.blend;
        }
        if ((style.brush || style.pigment) && !mask?.[i]) {
          const pressure=(style.brush??style.pigment)*(1-.52*fade);
          tone+=pressure*(32*pool-55*deposit);
          if (style.brush) {
            const wash=style.brush*Math.max(0,.38-pool)*.38;
            tone+=(paint.ground[channel]-tone)*wash;
          }
        }
        tone*=1-occluded;
        tone+=bounce*(255-tone);
        if (fog) tone+=fog*(paper[channel]-9+12*cloud-tone);
        tone+=texture*(style.haze ? fade*fade : 1);
        pixels[a+channel]=tone+(air[channel]-tone)*amount;
      }
    }
    if (style.defocus) defocus(pixels,w,h,z,ids,mask,style.defocus);
    if (style.glow) scatter(pixels,w,h,ids,style.glow);
    if (style.pixel) {
      for(let y=0;y<height;y++) for(let x=0;x<panel;x++) {
        const pos=3*(Math.floor(y*h/height)*w+Math.floor(x*w/panel)), dst=y*stride+1+3*(offset+x);
        for (let j=0;j<3;j++) data[dst+j]=pixels[pos+j];
      }
      return;
    }
    for(let y=0;y<h;y+=2) for(let x=0;x<w;x+=2) {
      const pos=(y*w+x)*3, dst=y/2*stride+1+3*(offset+x/2);
      for(let i=pos;i<pos+3;i++) data[dst+i-pos]=
        (pixels[i]+pixels[i+3]+pixels[i+w*3]+pixels[i+w*3+3]+2)>>2;
    }
  }

  if (compare) render(objects[0],left,0,false);
  render(model,current,compare ? width/2 : 0,true);
  if (job.obj) return {width,height,stride,data};
  const png=portablePNG(width,height,data);
  pictureFS.writeFileSync(view,JSON.stringify(info,null,2)+'\n',{flag:'wx'});
  try { pictureFS.writeFileSync(output,png,{flag:'wx'}); }
  catch (error) { pictureFS.unlinkSync(view); throw error; }
}

function portablePNG(width, height, data) {
  function chunk(name, bytes) {
    const block=Buffer.alloc(12+bytes.length);
    block.writeUInt32BE(bytes.length);
    block.write(name,4);
    bytes.copy(block,8);
    block.writeUInt32BE(pictureCRC(block.subarray(4,-4)),block.length-4);
    return block;
  }
  const header=Buffer.alloc(13);
  header.writeUInt32BE(width);
  header.writeUInt32BE(height,4);
  header[8]=8;
  header[9]=2;
  return Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'), chunk('IHDR',header),
    chunk('IDAT',pictureZlib.deflateSync(data)),chunk('IEND',Buffer.alloc(0))]);
}

function portableContactSheet(tiles) {
  const {width:w,height:h,stride} = tiles[0];
  const width=(w+4)*tiles.length-4, row=width*3+1;
  const out=Buffer.alloc(row*h,214);
  for(let y=0;y<h;y++) {
    out[y*row]=0;
    tiles.forEach(({data},i)=>data.copy(out,y*row+1+i*(w+4)*3,y*stride+1,(y+1)*stride));
  }
  return portablePNG(width,h,out);
}
