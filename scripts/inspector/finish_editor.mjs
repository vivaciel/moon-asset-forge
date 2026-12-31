// This is the same editor whether the author clicks an instance or chooses
// a hard-to-reach material by name. Only the view changes, never the pack.
function finishEditor({panel,options,meshes,choices,refresh,save}){
  const tip=id('tip'),initial=options.weathering,counts=new Map(),undo=[];
  const surface=slot=>Object.hasOwn(options.finishes??{},slot)?options.finishes[slot]:slot;
  for(const mesh of meshes){
    const slot=mesh.userData.items[0].row.material;
    const name=surface(slot);
    if(['lamp','windowLight'].includes(name)||
       (Object.hasOwn(options.finishes??{},slot)&&name!=='base'&&!Object.hasOwn(forgeSurfaces,name)))continue;
    counts.set(slot,(counts.get(slot)??0)+mesh.count);
  }
  const groups=finishGroups(packs,options.finishes??{},forgeSurfaces);
  const byPath=new Map();
  for(const group of groups)for(const path of group.paths)byPath.set(path,group);
  const warnings=finishWarnings(packs,options,byPath);
  for(const [key,value] of Object.entries(options.finishes??{})){
    if(value==='base'||Object.hasOwn(forgeSurfaces,value)||['lamp','windowLight'].includes(value))continue;
    const upgrade=({wood:'timber',glaze:'ceramic'})[value];
    warnings.push(key+' 的 '+value+' 不在写实表面清单中。'+
      (typeof upgrade==='string'?'保留旧预览，改用 '+upgrade+' 可编辑和导出。':'请核对表面名或旧画风。'));
  }
  const regroup=pathBatches(meshes,originals,byPath);
  const open=document.createElement('button'),box=document.createElement('section');
  open.id='edit-materials';open.textContent='调材质';panel.append(open);
  box.id='finish-editor';box.hidden=true;
  box.innerHTML=`
    <div class="finish-title"><b>材质</b>
      <button id="finish-load" title="只合并文件写明的材质与参数，保留其余设置">读入材质</button>
      <button id="finish-replace" title="读入同名表面，整套替换做旧参数及其单件设置">替换做旧</button>
      <input id="finish-file" type="file" accept=".json,application/json" hidden>
      <button id="finish-close" aria-label="关闭材质面板">×</button>
    </div>
    <details id="finish-review"><summary>检查材质</summary>
      <div class="finish-help">按名称提示可能混用或未分配的表面。选一组查看，换表面才会生效。</div>
      <div id="finish-list"></div>
    </details>
    <label>范围<select id="finish-slot" aria-label="编辑范围"></select></label>
    <label>表面<select id="surface" aria-label="写实材质"></select></label>
    <div id="finish-dials"></div>
    <div id="finish-warning" role="status"></div>
    <label hidden>楼间差异<input id="finish-facades" aria-label="全场楼间差异" type="range" min="0" max="100" step="1"><output for="finish-facades"></output></label>
    <div id="finish-info"></div>
    <div id="finish-message" role="status"></div>
    <div class="finish-row"><button id="finish-inherit">跟随整场</button><button id="finish-undo">撤销</button><button id="finish-save">保存时段与材质</button></div>`;
  tip.prepend(box);
  const range=id('finish-slot'),pick=id('surface'),dials=id('finish-dials');
  if(warnings.length){
    id('finish-warning').textContent=warnings.join('。');
    open.textContent+=' · '+warnings.length+' 条提示';
  }
  const axes=finishAxes;
  for(const [key,text] of Object.entries(axes)){
    const label=document.createElement('label'),input=document.createElement('input');
    input.type='range';input.min=0;input.max=100;input.step=1;input.id='finish-'+key;
    input.setAttribute('aria-label',text);
    const out=document.createElement('output');
    out.setAttribute('for',input.id);
    label.append(text,input,out);dials.append(label);
  }
  const hints={timber:'顺纹裂缝 · 方向按局部投影，90° 为纵纹',ceramic:'从哑陶到亮釉 · 开片可独立调节',chippedPaint:'漆面褪色 · 露底',concrete:'水泥风化 · 斑驳',wetConcrete:'表面磨耗 · 水渍',
    sheetMetal:'裸板 · 提高光泽可收窄亮带',paintedMetal:'漆面反光 · 斑点露铁',oxidizedSteel:'钢面反光 · 锈斑保持哑光',
    steel:'镀锌层 · 晶粒反光与锈斑',glass:'不透明幕墙 · 水迹',
    clearGlass:'透过真实开口看内景 · 斜看反光',interior:'接收附近室内灯带的光',lightStrip:'照亮附近的受光内饰 · 随时段变化',fabric:'织物褪色 · 薄布透光，褶皱在造型中调整',
    rubber:'橡胶磨损 · 擦痕',apartments:'外墙风化 · 污渍',curtainWall:'玻璃老化 · 污迹'};
  range.add(new Option('整场默认',''));
  for(const [k,n] of counts)range.add(new Option(k+' · 整槽 '+pretty(n)+' 件',k));
  pick.add(new Option('沿用原稿',''));
  pick.add(new Option('基础材质','base'));
  for(const [k,entry] of Object.entries(forgeSurfaces))pick.add(new Option(entry.label,k));
  let active=false,slot,dragging=false,timer;
  const review=id('finish-review'),list=id('finish-list'),facades=id('finish-facades');
  const label=k=>Object.hasOwn(forgeSurfaces,k)?forgeSurfaces[k].label:k==='default'?'默认':k;
  let picked,scope,reviewed;
  function reviewGroups(){
    const bindings={...options.finishes,...Object.fromEntries(choices)};
    const items=reviewFinishes(groups,bindings,options.finishPaths);
    review.querySelector('summary').textContent='检查材质 · '+items.length+' 组待看';
    reviewed=true;
    list.replaceChildren();
    if(!review.open)return;
    if(!items.length)list.textContent='未发现待检查的命名组。';
    for(const item of items){
      const b=document.createElement('button');
      b.textContent=(item.zone?item.zone+'/':'')+item.name+' × '+item.paths.length+' · '+label(item.current)+
        (item.suggested?' → '+label(item.suggested):'');
      b.title=item.paths.slice(0,5).join('、');
      b.onclick=()=>{
        review.open=false;
        show(item.slot,true,item.paths[0],item);
      };
      list.append(b);
    }
  }
  review.ontoggle=()=>{if(review.open)reviewGroups()};
  function localOptions(){
    for(const opt of range.querySelectorAll('[data-local]'))opt.remove();
    const group=byPath.get(picked);
    if(!group)return;
    const add=(text,g)=>{
      let key='@part'+range.querySelectorAll('[data-local]').length;
      while(counts.has(key))key+='-';
      const opt=new Option(text,key);
      opt.dataset.local='true';
      opt.scope=g;
      range.add(opt,0);
      if(g===scope)range.selectedIndex=0;
    };
    if(group.paths.length>1&&!(scope?.current&&scope.paths.length===group.paths.length))add('同名 · '+group.name+' × '+group.paths.length,group);
    if(scope&&scope!==group)add((scope.current?'检查组 · ':'仅此件 · ')+scope.name+
      (scope.paths.length>1?' × '+scope.paths.length:''),scope);
    if(!scope||scope===group||(scope.current&&scope.paths.length>1))add('仅此件 · '+picked,{slot:group.slot,name:picked,paths:[picked]});
  }
  function update(){
    open.hidden=!active||(!counts.size&&!warnings.length);
    box.hidden=!active||(slot!==undefined&&!counts.has(slot));
    if(box.hidden){
      if(tip.classList.contains('finish-only'))tip.hidden=true;
      return;
    }
    if(!scope)range.value=slot??'';
    if(!counts.size){
      for(const element of box.children)element.hidden=element!==id('finish-warning')&&!element.classList.contains('finish-title');
      id('finish-load').hidden=id('finish-replace').hidden=true;
      return;
    }
    if(!reviewed)reviewGroups();
    const global=slot===undefined,bound=surface(slot),parent=choices.get(slot)??bound;
    const paths=options.finishPaths??{};
    const targets=scope?new Set(scope.paths.map(k=>Object.hasOwn(paths,k)?paths[k]:'')):null;
    const mixed=targets?.size>1,local=targets?.values().next().value;
    const name=scope?(local||parent):parent;
    pick.parentNode.hidden=global;
    pick.options[0].textContent=scope?'随整槽 · '+label(parent):'沿用'+(Object.hasOwn(forgeSurfaces,bound)?label(bound):'原稿');
    pick.value=scope?(local??''):(choices.get(slot)??'');
    if(mixed)pick.selectedIndex=-1;
    facades.parentNode.hidden=mixed||!['apartments','curtainWall'].includes(name);
    facades.value=Math.round(100*(options.facadeVariation??0));
    facades.nextElementSibling.value=facades.value+'%';
    const wear=options.weathering;
    const path=scope?.paths.length===1?scope.paths[0]:undefined;
    const resolved=resolveWeathering(wear,slot,path);
    const old=typeof resolved==='number';
    const value=old?{age:resolved,spots:finishDefaults.spots}:resolved;
    const pins=scope?own(wear?.paths,path):own(wear?.slots,slot);
    // An unassigned slot can still have individually coated parts.
    let overrides=0,coated=false;
    const visible=new Set([name]);
    if(!scope&&!global&&options.finishPaths){
      for(const path of Object.keys(options.finishPaths)){
        if(byPath.get(path)?.slot!==slot)continue;
        overrides++;
        if(Object.hasOwn(forgeSurfaces,options.finishPaths[path]))coated=true;
        visible.add(options.finishPaths[path]);
      }
    }
    dials.hidden=!!(scope&&!path)||(!global&&!coated&&!Object.hasOwn(forgeSurfaces,name));
    for(const key of Object.keys(axes)){
      const input=id('finish-'+key);
      const match=[...visible].map(k=>forgeSurfaces[k]?.[key]).find(v=>v!==undefined);
      const supported=key in finishDefaults||(global?['gloss','detail'].includes(key):match!==undefined);
      input.parentNode.hidden=!supported;
      const n=value[key]??(typeof match==='number'?match:0);
      input.value=Math.round(n*100);
      input.nextElementSibling.value=key==='grainDirection'?Math.round(180*n)+'°':input.value+'%';
      input.closest('label').classList.toggle('pinned',!!pins&&Object.hasOwn(pins,key));
    }
    const desc=global?'调整全场写实材质，保留单独设置的数值。':hints[name]??'调整槽内已选写实表面的部件。';
    const pinned=pins&&Object.keys(axes).filter(k=>k in pins);
    const inheritance=pinned?.length?pinned.map(k=>axes[k]).join('、')+'独立':scope?'随整槽':'随整场';
    id('finish-info').textContent=dials.hidden?'先选一种写实表面，再调新旧和斑点。':
      (old?'原版纹理 · 拖动启用新设置':desc)+(global?'':'　·　'+inheritance);
    if(overrides)id('finish-info').textContent+=' '+overrides+' 件另选了表面。';
    if(scope&&dials.hidden)id('finish-info').textContent=(mixed?'多种表面。':scope.suggested?'建议试 '+label(scope.suggested)+'。':'')+
      (path?'先选表面，再调单件参数。':'选「仅此件」或「整槽」调参数。');
    if(!facades.parentNode.hidden)id('finish-info').textContent+=' 楼间差异影响全场住宅和塔楼。';
    id('finish-inherit').hidden=!pins;
    id('finish-inherit').textContent=scope?'随整槽':'跟随整场';
    id('finish-undo').disabled=!undo.length;
  }
  function remember(){
    id('finish-message').textContent='';
    undo.push({wear:options.weathering,paths:options.finishPaths,facades:options.facadeVariation,
      choices:new Map(choices),slot,picked,scope});
    if(undo.length>30)undo.shift();
  }
  function commit(){
    clearTimeout(timer);timer=null;dragging=false;
    refresh(true);
  }
  function show(value,only,path,local){
    slot=value;
    picked=path;
    scope=local;
    localOptions();
    id('finish-message').textContent='';
    tip.hidden=false;
    tip.classList.toggle('finish-only',only);
    update();
  }
  open.onclick=()=>{
    anchorPart=null;tip.classList.remove("measuring");
    if(!tip.hidden&&!box.hidden){tip.hidden=true;return}
    const first=Object.keys(options.weathering?.slots??{}).find(k=>counts.has(k))??counts.keys().next().value;
    show(counts.has(slot)?slot:first,true,picked,scope);
  };
  id('finish-close').onclick=()=>{tip.hidden=true};
  range.onchange=()=>{
    const group=range.selectedOptions[0].scope;
    show(group?.slot??(range.value||undefined),true,picked,group);
  };
  pick.onchange=()=>{
    remember();
    reviewed=false;
    if(scope){
      const paths=new Map(Object.entries(options.finishPaths??{}));
      for(const path of scope.paths){
        if(pick.value)paths.set(path,pick.value);
        else paths.delete(path);
      }
      if(paths.size)options.finishPaths=Object.fromEntries(paths);
      else delete options.finishPaths;
      commit();
      return;
    }
    if(pick.value)choices.set(slot,pick.value);
    else choices.delete(slot);
    const wear=options.weathering;
    if(Object.hasOwn(forgeSurfaces,pick.value)&&typeof resolveWeathering(wear,slot)==='number')
      options.weathering=changeWeathering(wear,slot,{});
    else if(!pick.value||pick.value==='base'){
      const saved=initial?.slots;
      options.weathering=changeWeathering(wear,slot,null);
      if(saved&&Object.hasOwn(saved,slot))
        options.weathering=changeWeathering(options.weathering,slot,saved[slot]);
      else if(options.weathering===0&&initial===undefined)delete options.weathering;
    }
    commit();
  };
  for(const key of Object.keys(axes)){
    const input=id('finish-'+key);
    input.oninput=()=>{
      if(!dragging)remember();
      dragging=true;
      options.weathering=changeWeathering(options.weathering,slot,{[key]:Number(input.value)/100},scope?.paths[0]);
      update();
      // Coalesce expensive all-scene texture updates during a rapid drag.
      if(!timer)timer=setTimeout(()=>{timer=null;refresh()},slot===undefined?120:32);
    };
    input.onchange=commit;
  }
  facades.oninput=()=>{
    if(!dragging)remember();
    dragging=true;
    options.facadeVariation=Number(facades.value)/100;
    refresh();
  };
  facades.onchange=commit;
  id('finish-inherit').onclick=()=>{
    remember();
    options.weathering=changeWeathering(options.weathering,slot,null,scope?.paths[0]);
    if(options.weathering===0&&initial===undefined)delete options.weathering;
    commit();
  };
  id('finish-undo').onclick=()=>{
    const state=undo.pop();
    if(!state)return;
    id('finish-message').textContent='';
    if(state.wear===undefined)delete options.weathering;
    else options.weathering=state.wear;
    choices.clear();
    for(const [k,v] of state.choices)choices.set(k,v);
    for(const [k,v] of [['finishPaths',state.paths],['facadeVariation',state.facades]]){
      if(v===undefined)delete options[k];else options[k]=v;
    }
    reviewed=false;
    if(slot!==state.slot||scope!==state.scope||picked!==state.picked)show(state.slot,true,state.picked,state.scope);
    commit();
  };
  const file=id('finish-file');
  let replaceWear=false;
  id('finish-load').onclick=()=>{replaceWear=false;file.click()};
  id('finish-replace').onclick=()=>{replaceWear=true;file.click()};
  file.onchange=async()=>{
    const input=file.files[0],message=id('finish-message');
    if(!input)return;
    const replace=replaceWear;replaceWear=false;file.value='';message.textContent='';
    try{
      const doc=JSON.parse(await input.text());
      if(!doc||typeof doc!=='object'||Array.isArray(doc))throw Error('需要 views.json');
      validateWeathering(doc.weathering);
      validateFinishPaths(doc.finishPaths,forgeSurfaces);
      validateFacadeVariation(doc.facadeVariation);
      const edits=Object.entries(doc.finishPaths??{}).filter(([k])=>byPath.has(k));
      const names=doc.finishes===undefined?{}:doc.finishes;
      if(!names||typeof names!=='object'||Array.isArray(names)||
         Object.values(names).some(v=>typeof v!=='string'||!v))throw Error('finishes 需要材质名到表面名的映射');
      const matches=Object.entries(names).filter(([k,v])=>counts.has(k)&&(v==='base'||Object.hasOwn(forgeSurfaces,v)));
      const notes=finishWarnings(packs,doc,byPath);
      for(const [k,v] of Object.entries(names))if(counts.has(k)&&v!=='base'&&!Object.hasOwn(forgeSurfaces,v))
        notes.push('跳过未知表面 '+v);
      const wear=doc.weathering;
      if(wear&&typeof wear==='object'){
        for(const [key,allowed] of [['slots',counts],['paths',byPath]])if(wear[key]){
          wear[key]=Object.fromEntries(Object.entries(wear[key]).filter(([name])=>allowed.has(name)));
          if(!Object.keys(wear[key]).length)delete wear[key];
        }
      }
      const hasWear=typeof wear==='number'||!!(wear&&(Object.keys(wear).length||!notes.length));
      if(!matches.length&&!edits.length&&!hasWear&&doc.facadeVariation===undefined)
        throw Error(notes.join('。')||'没有同名材质、可用部件或做旧参数');
      remember();
      reviewed=false;
      for(const [k,v] of matches)choices.set(k,v);
      if(edits.length)options.finishPaths={...options.finishPaths,...Object.fromEntries(edits)};
      if(doc.facadeVariation!==undefined)options.facadeVariation=doc.facadeVariation;
      if(hasWear)options.weathering=replace?wear:mergeWeathering(options.weathering,wear);
      commit();
      const applied=[hasWear?(replace?'整套替换做旧参数':'合并做旧参数'):'',matches.length?matches.length+' 个同名材质':''];
      if(edits.length)applied.push(edits.length+' 个部件');
      if(doc.facadeVariation!==undefined)applied.push('楼间差异');
      message.textContent=applied.filter(Boolean).join('，')+'。机位与时段保留。'+notes.join('。');
    }catch(error){
      message.textContent='读取失败 · '+(error instanceof SyntaxError?'请检查 JSON 格式':error.message);
    }
  };
  id('finish-save').onclick=save;
  return {
    onPick(slot,zone,name){
      const path=finishPath(zone,name);
      const local=byPath.has(path)&&(Object.hasOwn(options.finishPaths??{},path)||Object.hasOwn(options.weathering?.paths??{},path)||
        counts.get(slot)>1);
      review.open=false;
      show(slot,false,path,local?{slot,name:path,paths:[path]}:undefined);
    },
    sync(enabled){
      active=enabled;
      regroup(enabled?options.finishPaths:undefined,enabled?options.weathering?.paths:undefined);
      update();
    }
  };
}
// Keep print bindings, tree LOD and picking proxies untouched. Only split
// an instanced batch when it contains more than one effective finish.
// Each child shares vertex buffers but owns its transforms and UV phases.
function pathBatches(meshes,originals,eligible){
  const base=meshes.slice(),split=new Map();
  let previous,lastPins;
  return (paths,pins)=>{
    if(paths===previous&&pins===lastPins)return;
    previous=paths;lastPins=pins;
    const next=[];
    for(const mesh of base){
      const rows=mesh.userData.items;
      const names=new Map();
      if(paths||pins)for(const item of rows){
        const path=finishPath(item.zone,item.row.id);
        const name=eligible.has(path)?JSON.stringify([own(paths,path),own(pins,path)]):undefined;
        if(!names.has(name))names.set(name,[]);
        names.get(name).push(item);
      }
      const old=split.get(mesh);
      if(old){
        if(old.size===names.size&&[...names].every(([k,items])=>{
          const prev=old.get(k)?.userData.items;
          return prev?.length===items.length&&items.every((it,i)=>it===prev[i]);
        })){
          next.push(...old.values());
          continue;
        }
        for(const part of old.values()){
          world.remove(part);
          originals.delete(part);
          part.dispose();
          // Only delete this batch's private instanced attribute.
          const geo=part.geometry;
          geo.index=null;
          geo.attributes=Object.fromEntries(Object.entries(geo.attributes).filter(([,a])=>a.isInstancedBufferAttribute));
          geo.dispose();
        }
        split.delete(mesh);
        mesh.visible=true;
      }
      if(names.size<2){
        const path=finishPath(rows[0].zone,rows[0].row.id);
        mesh.userData.wearPath=names.size&&eligible.has(path)?path:undefined;
        mesh.userData.override=own(paths,mesh.userData.wearPath);
        next.push(mesh);
        continue;
      }
      mesh.visible=false;
      const children=new Map();
      for(const [name,items] of names){
        const g=mesh.geometry,view=new T.BufferGeometry();
        Object.assign(view,{attributes:{...g.attributes},index:g.index,drawRange:g.drawRange,
          boundingBox:g.boundingBox,boundingSphere:g.boundingSphere,userData:g.userData});
        for(const key of ['finishShift','stripA','stripB','stripRGB'])delete view.attributes[key];
        const part=new T.InstancedMesh(view,originals.get(mesh),items.length);
        const wearPath=name?finishPath(items[0].zone,items[0].row.id):undefined;
        part.userData={...mesh.userData,items,override:own(paths,wearPath),wearPath,baseBatch:mesh};
        part.userData.clearPane=false;
        part.castShadow=mesh.userData.clearPane||mesh.castShadow;
        part.receiveShadow=mesh.receiveShadow;
        items.forEach((item,i)=>part.setMatrixAt(i,item.pose));
        originals.set(part,originals.get(mesh));
        children.set(name,part);
        world.add(part);
        next.push(part);
      }
      split.set(mesh,children);
    }
    meshes.length=0;
    for(const mesh of next)meshes.push(mesh);
  };
}
