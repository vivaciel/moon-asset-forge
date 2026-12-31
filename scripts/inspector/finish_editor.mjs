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
  const open=document.createElement('button'),box=document.createElement('section');
  open.id='edit-materials';open.textContent='调材质';panel.append(open);
  box.id='finish-editor';box.hidden=true;
  box.innerHTML=`
    <div class="finish-title"><b>材质</b>
      <button id="finish-load" title="从 views.json 读入同名材质和整套做旧参数，保留当前机位和时段">读入材质</button>
      <input id="finish-file" type="file" accept=".json,application/json" hidden>
      <button id="finish-close" aria-label="关闭材质面板">×</button>
    </div>
    <label>范围<select id="finish-slot" aria-label="编辑范围"></select></label>
    <label>表面<select id="surface" aria-label="写实材质"></select></label>
    <div id="finish-dials">
      <label title="0% 全新，100% 陈旧">做旧程度<input id="finish-age" aria-label="新旧程度" type="range" min="0" max="100" step="1"><output for="finish-age"></output></label>
      <label>斑点多少<input id="finish-spots" aria-label="斑点多少" type="range" min="0" max="100" step="1"><output for="finish-spots"></output></label>
    </div>
    <div id="finish-info"></div>
    <div id="finish-message" role="status"></div>
    <div class="finish-row"><button id="finish-inherit">跟随整场</button><button id="finish-undo">撤销</button><button id="finish-save">保存时段与材质</button></div>`;
  tip.prepend(box);
  const range=id('finish-slot'),pick=id('surface'),dials=id('finish-dials');
  const hints={chippedPaint:'漆面褪色 · 露底',concrete:'水泥风化 · 斑驳',wetConcrete:'表面磨耗 · 水渍',
    steel:'金属氧化 · 锈斑',glass:'玻璃雾化 · 水迹',fabric:'织物褪色 · 污渍',
    rubber:'橡胶磨损 · 擦痕',apartments:'外墙风化 · 污渍',curtainWall:'玻璃老化 · 污迹'};
  range.add(new Option('整场默认',''));
  for(const [k,n] of counts)range.add(new Option(k+' · 整槽 '+pretty(n)+' 件',k));
  pick.add(new Option('沿用原稿',''));
  pick.add(new Option('基础材质','base'));
  for(const [k,entry] of Object.entries(forgeSurfaces))pick.add(new Option(entry.label,k));
  let active=false,slot,dragging=false,timer;
  function update(){
    open.hidden=!active||!counts.size;
    box.hidden=!active||(slot!==undefined&&!counts.has(slot));
    if(box.hidden){
      if(tip.classList.contains('finish-only'))tip.hidden=true;
      return;
    }
    range.value=slot??'';
    const global=slot===undefined,bound=surface(slot),name=choices.get(slot)??bound;
    pick.parentNode.hidden=global;
    pick.options[0].textContent='沿用'+(forgeSurfaces[bound]?.label??'原稿');
    pick.value=choices.get(slot)??'';
    const wear=options.weathering;
    const resolved=resolveWeathering(wear,slot);
    const old=typeof resolved==='number';
    const value=old?{age:resolved,spots:finishDefaults.spots}:resolved;
    const pins=wear?.slots&&Object.hasOwn(wear.slots,slot)&&!global?wear.slots[slot]:null;
    dials.hidden=!global&&!Object.hasOwn(forgeSurfaces,name);
    for(const key of ['age','spots']){
      const input=id('finish-'+key);
      input.value=Math.round(value[key]*100);
      input.nextElementSibling.value=input.value+'%';
      input.closest('label').classList.toggle('pinned',!!pins&&key in pins);
    }
    const desc=global?'调整全场写实材质，保留单独设置的数值。':hints[name];
    const pinned=pins&&['age','spots'].filter(k=>k in pins);
    const scope=pinned?.length===2?'两项独立':pinned?.length?(pinned[0]==='age'?'做旧独立':'斑点独立'):'随整场';
    id('finish-info').textContent=dials.hidden?'先选一种写实表面，再调新旧和斑点。':
      (old?'原版纹理 · 拖动启用新设置':desc)+(global?'':'　·　'+scope);
    id('finish-inherit').hidden=!pins;
    id('finish-undo').disabled=!undo.length;
  }
  function remember(){
    id('finish-message').textContent='';
    undo.push({wear:options.weathering,choices:new Map(choices),slot});
    if(undo.length>30)undo.shift();
  }
  function commit(){
    clearTimeout(timer);timer=null;dragging=false;
    refresh(true);
  }
  function show(value,only){
    slot=value;
    id('finish-message').textContent='';
    tip.hidden=false;
    tip.classList.toggle('finish-only',only);
    update();
  }
  open.onclick=()=>{
    if(!tip.hidden&&!box.hidden){tip.hidden=true;return}
    const first=Object.keys(options.weathering?.slots??{}).find(k=>counts.has(k))??counts.keys().next().value;
    show(counts.has(slot)?slot:first,true);
  };
  id('finish-close').onclick=()=>{tip.hidden=true};
  range.onchange=()=>show(range.value||undefined,true);
  pick.onchange=()=>{
    remember();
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
  for(const key of ['age','spots']){
    const input=id('finish-'+key);
    input.oninput=()=>{
      if(!dragging)remember();
      dragging=true;
      options.weathering=changeWeathering(options.weathering,slot,{[key]:Number(input.value)/100});
      update();
      // Coalesce expensive all-scene texture updates during a rapid drag.
      if(!timer)timer=setTimeout(()=>{timer=null;refresh()},slot===undefined?120:32);
    };
    input.onchange=commit;
  }
  id('finish-inherit').onclick=()=>{
    remember();
    options.weathering=changeWeathering(options.weathering,slot,null);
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
    if(slot!==state.slot)show(state.slot,true);
    commit();
  };
  const file=id('finish-file');
  id('finish-load').onclick=()=>file.click();
  file.onchange=async()=>{
    const input=file.files[0],message=id('finish-message');
    if(!input)return;
    file.value='';
    try{
      const doc=JSON.parse(await input.text());
      if(!doc||typeof doc!=='object'||Array.isArray(doc))throw Error('需要 views.json');
      validateWeathering(doc.weathering);
      const names=doc.finishes===undefined?{}:doc.finishes;
      if(!names||typeof names!=='object'||Array.isArray(names)||
         Object.values(names).some(v=>typeof v!=='string'||!v))throw Error('finishes 需要材质名到表面名的映射');
      const matches=Object.entries(names).filter(([k,v])=>counts.has(k)&&(v==='base'||Object.hasOwn(forgeSurfaces,v)));
      if(!matches.length&&doc.weathering===undefined)throw Error('没有同名写实材质或做旧参数');
      remember();
      for(const [k,v] of matches)choices.set(k,v);
      if(doc.weathering!==undefined)options.weathering=doc.weathering;
      commit();
      const applied=[doc.weathering!==undefined?'做旧参数':'',matches.length?matches.length+' 个同名材质':''];
      message.textContent='已读入'+applied.filter(Boolean).join('和')+'。机位与时段保留。';
    }catch(error){
      message.textContent='读取失败 · '+(error instanceof SyntaxError?'请检查 JSON 格式':error.message);
    }
  };
  id('finish-save').onclick=save;
  return {onPick:slot=>show(slot,false),sync(enabled){active=enabled;update()}};
}
