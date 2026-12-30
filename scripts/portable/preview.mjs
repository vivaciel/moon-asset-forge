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

  function look({art, render}) {
    const paint = {};
    if (art != null) {
      const keys = 'paper ink dark wood ground leaf red gold light shade'.split(' ');
      if (art.format !== 'forge-art@1' || Object.keys(art.palette ?? {}).length !== keys.length)
        throw Error('画风需要 forge-art@1 配色');
      for (const key of keys) {
        const color = art.palette[key];
        if (typeof color !== 'string' || !/^#[a-f\d]{6}$/i.test(color)) throw Error(key + ' 需要 #RRGGBB');
        paint[key] = [...Buffer.from(color.slice(1), 'hex')];
      }
    }
    if (render != null) {
      const s = render.settings;
      const keys = ['line','dots','grain','shadow'];
      if (render.format !== 'forge-render@1' || !Number.isInteger(s?.bands) || s.bands < 2 || s.bands > 8 ||
          Object.keys(s).some(k => ![...keys,'bands','relief'].includes(k)) ||
          [...keys, ...('relief' in s ? ['relief'] : [])].some(k => !Number.isFinite(s[k]) || s[k]<0 || s[k]>1))
        throw Error('需要有效的 forge-render@1 光影参数');
    }
    return {paint, settings:render?.settings};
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
  function block(rgb, p) {
    if (!p.paper) return rgb;
    const [r,g,b]=rgb, value=r*.28+g*.58+b*.14;
    let out=value>146 ? p.ground : p.wood;
    if (g>r*1.05 || b>r*1.1) out=p.leaf;
    if (r>165 && r>g*1.95) out=p.red;
    if (r>198 && g>124 && b<g*.62) out=p.gold;
    if (value<70 && b<96) out=p.dark;
    if (r>175 && g>90 && g<130 && b<82) out=p.wood.map((c,i)=>.46*c+.54*p.gold[i]);
    if (value>211) out=p.light;
    const scale=.89+.13*Math.max(-.9,Math.min(1,(value-72)/90));
    return out.map((c,i)=>clamp(c*scale+.05*(rgb[i]-c)));
  }

  const info = {format:'forge-preview@1', model:relative(input), art:card('art'), render:card('render')};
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
  function render(obj, {paint,settings}, offset, report) {
    const {mist,mask}=layers(obj,report);
    const w=2*width/objects.length, h=2*height;
    const probe=report && ranges.length ? {owners:new Int32Array(obj.faces.length),
      samples:new Int32Array(ranges.length).fill(-1)} : null;
    if (probe && ranges.at(-1)[0]!==obj.faces.length) throw Error('面范围与模型不符');
    const shadow=raster(obj,info.light,size,size,true);
    const {z,ids,u,v}=raster(obj,info.camera,w,h,false,probe);
    if (probe) info.occlusion=hidden(probe,ids);
    const colors=obj.colors.map(rgb=>block(rgb,paint));
    const strength=obj.normals.map(n=>Math.max(0,Math.min(1,dot(n,sun))));
    const paper=paint.paper??[247,245,238], ink=paint.ink??[39,29,51], shade=paint.shade??[55,52,87];
    const air=paper.map((v,i)=>.72*v+.28*[130,192,235][i]);
    const neighbours=[[-w,.83],[w,-.83],[-1,.55],[1,-.55]];
    const pixels=new Uint8ClampedArray(w*h*3);
    for (let k=0;k<ids.length;k++) {
      const i=ids[k], a=3*k;
      if (i<0) { pixels[a]=paper[0]; pixels[a+1]=paper[1]; pixels[a+2]=paper[2]; continue; }
      const [p,q,r]=obj.faces[i], b=u[k], c=v[k], t=1-b-c;
      const l=shadow.pixels[p], m=shadow.pixels[q], n=shadow.pixels[r];
      const sx=Math.round(l[0]*t+m[0]*b+n[0]*c), sy=Math.round(l[1]*t+m[1]*b+n[1]*c);
      const lit=l[2]*t+m[2]*b+n[2]*c+2.2>=shadow.z[sy*size+sx] ? 1 : 0;
      let edge=0, rim=0, tint=0, light=0, grain=0;
      if (settings) {
        if (settings.line || settings.relief) for (const [step,sign] of neighbours) for (let d=1;d<=2;d++) {
          const j=k+step*d, other=ids[j]??-1;
          if (other===i) continue;
          const gap=z[k]-z[j];
          const mark=(other<0 || gap>3.5*d ? 1 : gap>=0 && dot(obj.normals[i],obj.normals[other])<.58 ? .52 : 0)
            *(d===1 ? 1 : .72);
          edge=Math.max(edge,mark);
          if (Math.abs(mark*sign)>Math.abs(rim)) rim=mark*sign;
        }
        const bands=settings.bands-1;
        light=(.33+.67*Math.round(strength[i]*bands)/bands)*lit;
        const x=k%w, y=Math.floor(k/w);
        const dots=settings.dots && Math.cos(.59*x+.31*y)+Math.cos(.59*y-.31*x)>.65;
        tint=(1-light)*settings.shadow*(dots ? 1+settings.dots : 1);
        grain=((Math.imul(k^41,0x9e3779b1)>>>0)/2147483648-1)*255*settings.grain;
      }
      const source=mask?.[i] ? obj.colors : colors;
      const fade=mist && !mask?.[i] ? Math.max(0,Math.min(1,.5-1.6*z[k]/w)) : 0;
      const amount=mist*fade*fade*(3-2*fade);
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
        pixels[a+channel]=tone+(air[channel]-tone)*amount;
      }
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
