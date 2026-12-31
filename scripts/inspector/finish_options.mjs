// Shared by the offline material controls, preview shaders and GLB export.
// A number is the exact v1 finish. A partial edit retains that number for
// untouched slots until the author explicitly changes the scene defaults.
export const finishDefaults=Object.freeze({age:.4,spots:.35});

export function validateWeathering(value){
  const object=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
  function unit(v,path){
    if(!Number.isFinite(v)||v<0||v>1)throw RangeError(path+' 需要 0 到 1 的数值');
  }
  function fields(v,path,global){
    if(!object(v))throw TypeError(path+' 需要对象');
    for(const [k,n] of Object.entries(v)){
      if(global&&k==='slots')continue;
      if(!['detail','gloss','transmission','power'].includes(k)&&!Object.hasOwn(finishDefaults,k)&&!(global&&k==='legacy'))
        throw TypeError(path+'.'+k+' 未知设置');
      unit(n,path+'.'+k);
    }
  }
  if(value===undefined)return;
  if(typeof value==='number')return unit(value,'weathering');
  fields(value,'weathering',true);
  if('legacy' in value&&Object.keys(value).some(k=>k!=='slots'&&k!=='legacy'))
    throw TypeError('weathering.legacy 与整场材质设置不能同时使用');
  if('slots' in value){
    if(!object(value.slots))throw TypeError('weathering.slots 需要对象');
    for(const [slot,v] of Object.entries(value.slots)){
      if(!slot.trim())throw TypeError('weathering.slots 需要材质槽名');
      fields(v,'weathering.slots.'+slot,false);
    }
  }
}

export function resolveWeathering(value=0,slot){
  if(typeof value==='number')return value;
  const override=slot!==undefined&&value.slots&&Object.hasOwn(value.slots,slot)?value.slots[slot]:null;
  if(!override&&value.legacy!==undefined)return value.legacy;
  const detail=override?.detail??value.detail, gloss=override?.gloss??value.gloss;
  const transmission=override?.transmission??value.transmission, power=override?.power??value.power;
  return {
    ...(transmission===undefined?{}:{transmission}),
    ...(power===undefined?{}:{power}),
    ...(detail?{detail}:{}),
    ...(gloss?{gloss}:{}),
    age:override?.age??value.age??value.legacy??finishDefaults.age,
    spots:override?.spots??value.spots??finishDefaults.spots
  };
}

// Sixteen shared phases suffice even for city batches. A persistent ID,
// rather than draw order or world position, keeps the grain attached.
// Do not shift the standing water or the floor and sill grid.
export function finishOffset(id,instanceKey){
  if(id==='wetConcrete'||id==='apartments'||id==='curtainWall')return [0,0];
  let h=2166136261;
  for(let i=0;i<instanceKey.length;i++)h=Math.imul(h^instanceKey.charCodeAt(i),16777619);
  const phase=(h^(h>>>16))&15;
  return [phase/16,((phase*7)&15)/16];
}

// Only the edited axis is pinned. A global edit keeps slot-specific choices,
// and clearing an override goes back to the inherited (possibly v1) finish.
export function changeWeathering(value,slot,patch){
  const base=typeof value==='object'?value:{legacy:value??0};
  if(slot===undefined){
    const {legacy,...scene}=base;
    if(legacy!==undefined)scene.age=legacy;
    return {...scene,...patch};
  }
  const slots={...base.slots};
  if(patch===null)delete slots[slot];
  else return {...base,slots:{...slots,[slot]:{
    ...(Object.hasOwn(slots,slot)?slots[slot]:{}),...patch
  }}};
  if(Object.keys(slots).length)return {...base,slots};
  const {slots:unused,...rest}=base;
  return rest.legacy??rest;
}

// A visual exception targets an exact drawable, including its zone. Keep
// the slot for tint and weathering. Never match a prefix during playback.
export function finishPath(zone,id){
  return zone?zone+'/'+id:id;
}

export function validateFinishPaths(value,surfaces){
  if(value===undefined)return;
  if(!value||typeof value!=='object'||Array.isArray(value))
    throw TypeError('finishPaths 需要实例路径到表面名的映射');
  for(const [path,name] of Object.entries(value))
    if(!path.trim()||typeof name!=='string'||(name!=='base'&&!Object.hasOwn(surfaces,name)))
      throw TypeError('finishPaths 需要完整路径与可用的写实表面名');
}

export function validateFacadeVariation(value){
  if(value!==undefined&&(!Number.isFinite(value)||value<0||value>1))
    throw RangeError('facadeVariation 需要 0 到 1 的数值');
}

// Names only suggest a direction. Even an explicit "steel" can be intentional
// on an enclosure. Require the author to select a surface before any change.
function finishSuggestion(name,current){
  if(current==='base')return;
  const plate=/(机箱|机柜|外机壳|通风管|风道|薄板|钣金|散热孔|空调|百叶片|duct|cabinet|vent|housing)$/i;
  const metal=/(铁栏|栏杆|扶手|防盗窗|窗框|金属框架|钢架|钢管|水管|铁管|竖杆|螺丝|铆钉|螺母|螺栓|锚栓|抱箍|法兰|弯头|pipe|rail|bolt|screw|rivet|flange)$/i;
  if(plate.test(name)&&['default','concrete','wetConcrete','steel'].includes(current))return 'sheetMetal';
  if(!['default','concrete','wetConcrete'].includes(current))return;
  if(metal.test(name))return 'steel';
  if(/(玻璃|窗片|glass|pane)$/i.test(name))return 'glass';
  if(/(胶垫|橡胶|密封圈|rubber|gasket)$/i.test(name))return 'rubber';
  if(/(车身|车门|喷漆|烤漆)$/i.test(name))return 'paintedMetal';
  if(current==='default'&&/(天台|屋面|楼板|水泥|石墙|混凝土|concrete)$/i.test(name))return 'concrete';
}

// The same grouping works on raw packs in Node and in the offline editor.
// A group is scoped to a zone, material and leaf name excluding copy numbers.
// Slot fallback and numbered parts remain intact until explicitly overridden.
export function finishGroups(packs,finishes,surfaces){
  const groups=new Map();
  for(const pack of packs){
    const zone=pack.zone?.id;
    const sources=pack.sources??Object.fromEntries((pack.assets??[]).map(a=>[a.id,a.source]));
    for(const row of pack.instances??pack.nodes){
      if(!row.mesh)continue;
      const slot=row.material;
      const explicit=Object.hasOwn(finishes,slot),surface=explicit?finishes[slot]:slot;
      if(['lamp','windowLight'].includes(surface)||
        (explicit&&surface!=='base'&&!Object.hasOwn(surfaces,surface))||
        /^forge\/(tree|grass|terrain|rock)@/.test(sources[row.asset]))continue;
      const tokens=row.id.split('/'),leaf=tokens.pop();
      const stem=s=>s.replace(/[-_ .]?\d+$/,'')||s;
      const name=tokens.length&&['rim','face'].includes(leaf)?stem(tokens.pop())+'/'+leaf:stem(leaf);
      const key=JSON.stringify([zone,slot,name]);
      if(!groups.has(key))groups.set(key,{zone,slot,name,paths:[]});
      groups.get(key).paths.push(finishPath(zone,row.id));
    }
  }
  return [...groups.values()];
}

export function reviewFinishes(groups,finishes={},paths={}){
  const findings=[];
  for(const group of groups){
    const {name,slot}=group;
    const current=Object.hasOwn(finishes,slot)?finishes[slot]:slot;
    const suggested=finishSuggestion(name.replace(/\/(face|rim)$/,''),current);
    if(current!=='default'&&!suggested)continue;
    const pending=group.paths.filter(path=>!Object.hasOwn(paths,path));
    if(pending.length)findings.push({...group,paths:pending,current,suggested});
  }
  return findings.sort((a,b)=>Number(!!b.suggested)-Number(!!a.suggested)||b.paths.length-a.paths.length);
}
