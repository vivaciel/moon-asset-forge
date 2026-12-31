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
      if(!Object.hasOwn(finishDefaults,k)&&!(global&&k==='legacy'))
        throw TypeError(path+'.'+k+' 未知设置');
      unit(n,path+'.'+k);
    }
  }
  if(value===undefined)return;
  if(typeof value==='number')return unit(value,'weathering');
  fields(value,'weathering',true);
  if('legacy' in value&&('age' in value||'spots' in value))
    throw TypeError('weathering.legacy 与整场 age、spots 不能同时使用');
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
  return {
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
