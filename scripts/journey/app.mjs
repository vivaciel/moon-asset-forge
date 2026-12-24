const last = stages.length - 1;
let current = last, comparing = null, selected = null, walking = false;
let firstTouch, preset, noticeTimer, seen = -1;
const canvas = gl.domElement;
const stageIndex = key => stages.findIndex(s => s.id === key);
const keyOf = value => 'forge.journey.v1/' + value + '/' + options.project;
const ordinal = index => String(index + 1).padStart(2,'0');
const label = (index, id) => {
  for (let key = id; key; key = shots[index].parents.get(key)) {
    if (Object.hasOwn(options.labels,key)) return options.labels[key];
  }
  return shots[index].items.get(id).row.asset;
};
const press = (b,on) => b.setAttribute('aria-pressed',String(on));
function button(parent, text, action) {
  const b = document.createElement('button');
  b.textContent = text;
  b.onclick = action;
  parent.append(b);
  return b;
}
function announce(message) {
  clearTimeout(noticeTimer);
  $('notice').textContent = message;
  $('notice').hidden = false;
  noticeTimer = setTimeout(() => $('notice').hidden = true, 3400);
}
function closePanels() {
  $('pick').hidden = $('journal').hidden = $('marker').hidden = true;
  selected = null;
}
function placeMarker() {
  if (!selected) return;
  const p = v(...selected.point).project(camera);
  $('marker').hidden = Math.abs(p.z)>1 || comparing !== null;
  $('pick').classList.toggle('left',p.x>.21);
  $('pick').classList.toggle('above',p.y<-.16);
  $('marker').style.left = (1+p.x)*50+'%';
  $('marker').style.top = (1-p.y)*50+'%';
}
function show(index) {
  for (let i=0; i<shots.length; i++) {
    shots[i].group.visible = i === index;
    press($('steps').children[i],i === index);
  }
  $('edition').textContent = '第 '+ordinal(index)+' 稿'+(index === last ? ' · 最新' : '');
  $('summary').textContent = stages[index].summary;
  gl.shadowMap.needsUpdate = true;
  schedule();
}
function sinceLastVisit() {
  return current===last && seen>=0 && seen<last;
}
function jump(index) {
  closePanels();
  comparing = null;
  current = index;
  $('compare').disabled = current === 0;
  $('compare').querySelector('span').textContent = sinceLastVisit() ? '按住看上次' : '按住看上稿';
  press($('compare'),false);
  show(index);
  const b = $('steps').children[current];
  $('steps').scrollLeft = b.offsetLeft + (b.offsetWidth - $('steps').clientWidth)/2;
}
function previous() {
  if (!current || comparing !== null) return;
  comparing = sinceLastVisit() ? seen : current - 1;
  press($('compare'),true);
  show(comparing);
}
function release() {
  if (comparing === null) return;
  comparing = null;
  press($('compare'),false);
  show(current);
}
$('compare').onpointerdown = e => {
  if (e.button !== 0) return;
  e.currentTarget.setPointerCapture(e.pointerId);
  previous();
};
$('compare').onlostpointercapture = release;
$('compare').onkeydown = e => { if (e.key===' ' || e.key==='Enter') previous(); };
$('compare').onkeyup = $('compare').onblur = release;
document.title = $('title').textContent = options.title;
stages.forEach((s,i) => {
  const b = button($('steps'),s.title,() => jump(i));
  const n = document.createElement('span');
  n.textContent = ordinal(i);
  b.prepend(n);
  b.title = s.summary;
});

// 漫游使用水平平移与原地转头。没有地面检测、碰撞或游戏角色。
const keys = new Set();
const street = views.reduce((a,b) => a.eye[1] <= b.eye[1] ? a : b);
function moving(on) {
  walking = on;
  keys.clear();
  orbit.enabled = !on;
  $('walkpad').hidden = !on;
  press($('walk'),on);
  $('hint').hidden = !on;
  if (on) $('hint').textContent = 'WASD 移动 · 拖动转头 · 无碰撞 · Esc 退出';
}
function selectView(view) {
  closePanels();
  moving(false);
  preset = view;
  aim(view);
  Array.from($('views').children).forEach((b,i) => press(b,views[i]===view));
}
views.forEach(view => button($('views'),view.name,() => selectView(view)));
$('walk').onclick = () => {
  if (walking) { moving(false);return; }
  selectView(street);
  moving(true);
};
let previousTime, walkingFrame;
function move(time) {
  walkingFrame = 0;
  if (!walking || !keys.size) return;
  const z = camera.getWorldDirection(v()).setY(0).normalize();
  const x = z.clone().cross(camera.up);
  const delta = z.multiplyScalar(+keys.has('w') - +keys.has('s'))
    .addScaledVector(x,+keys.has('d') - +keys.has('a')).normalize();
  delta.multiplyScalar(Math.min(.05,(time-previousTime)/1000)*3);
  previousTime = time;
  camera.position.add(delta);
  orbit.target.add(delta);
  preset = null;
  schedule();
  walkingFrame = requestAnimationFrame(move);
}
function start(key) {
  if (!walking) return;
  keys.add(key);
  if (!walkingFrame) {
    previousTime = performance.now();
    walkingFrame = requestAnimationFrame(move);
  }
}
for (const b of $('walkpad').children) {
  b.onpointerdown = e => { b.setPointerCapture(e.pointerId);start(b.dataset.key); };
  b.onlostpointercapture = () => keys.delete(b.dataset.key);
}
canvas.addEventListener('pointerdown',e => {
  if (!e.isPrimary || e.button!==0) { firstTouch=null;return; }
  firstTouch = {x:e.clientX,y:e.clientY,dir:orbit.target.clone().sub(camera.position)};
  if (walking) canvas.setPointerCapture(e.pointerId);
});
canvas.addEventListener('pointermove',e => {
  if (!walking || !firstTouch) return;
  const {x,y,dir} = firstTouch;
  const a = new T.Spherical().setFromVector3(dir);
  a.theta -= (e.clientX-x)*.005;
  a.phi = T.MathUtils.clamp(a.phi + (e.clientY-y)*.005,.15,Math.PI-.15);
  orbit.target.setFromSpherical(a).add(camera.position);
  camera.lookAt(orbit.target);
  schedule();
});
canvas.addEventListener('pointercancel',() => firstTouch = null);
canvas.addEventListener('pointerup',e => {
  const start = firstTouch;
  firstTouch = null;
  if (!start || comparing!==null || Math.hypot(e.clientX-start.x,e.clientY-start.y)>4) return;
  const target = pickAt(e.clientX,e.clientY);
  if (target) choose(target); else closePanels();
});
addEventListener('keydown',e => {
  if (e.key==='Escape') { closePanels();moving(false);document.body.classList.remove('clean');return; }
  if (e.target.tagName==='INPUT' || e.metaKey || e.ctrlKey || e.altKey) return;
  const key = e.key.toLowerCase();
  if (key==='h') document.body.classList.toggle('clean');
  if (key==='arrowleft') jump(Math.max(0,current-1));
  if (key==='arrowright') jump(Math.min(last,current+1));
  if ('wasd'.includes(key)) start(key);
});
addEventListener('keyup',e => keys.delete(e.key.toLowerCase()));
addEventListener('blur',() => { keys.clear();release();firstTouch=null; });
orbit.addEventListener('start',() => { preset=null;$('hint').hidden=true; });
orbit.addEventListener('change',schedule);
addEventListener('resize',() => {
  resize();
  if (preset && !walking) aim(preset);
});

// 一条手记锚定点选时的稿次、实例和世界坐标。只有用户主动导出才会产生文件。
const verbs = {like:'喜欢', keep:'请求保留', comment:'留言', build:'建造提议'};
const historyStack = [];
let notes = [], canStore = true;
function payload() {
  return {format:1,project:options.project,title:options.title,stage:stages[current].id,notes};
}
function decode(data) {
  const vec = p => Array.isArray(p) && p.length===3 && p.every(Number.isFinite);
  if (data?.format!==1 || data.project!==options.project || stageIndex(data.stage)<0 ||
      !Array.isArray(data.notes) || data.notes.length>1000) throw Error('版本、项目或稿次不符');
  return data.notes.map(n => {
    const {stage,id,zone,revision,point,intent,text,camera:c} = n;
    const i = stageIndex(stage), hit = shots[i]?.items.get(id);
    if (!hit || zone!==hit.zone || revision!==stages[i].revision)
      throw Error('找不到原稿中的目标，或稿件内容已变');
    if (!vec(point) || hit.box.distanceToPoint(v(...point))>.001 ||
        !Object.hasOwn(verbs,intent) || typeof intent!=='string' ||
        typeof text!=='string' || text.length>500 ||
        (['comment','build'].includes(intent) && !text.trim())) throw Error('点位或意图无效');
    const note = {stage,revision,id,...(zone ? {zone} : {}),point,intent,text};
    if (c!==undefined) {
      if (!vec(c?.eye) || !vec(c.target) || !(v(...c.eye).distanceTo(v(...c.target))>0) ||
          !Number.isFinite(c.fov) || c.fov<=1 || c.fov>=170 ||
          !Number.isFinite(c.aspect) || c.aspect<=0) throw Error('镜头无效');
      note.camera = {eye:c.eye,target:c.target,fov:c.fov,aspect:c.aspect};
    }
    return note;
  });
}
function same(n,verb) {
  return n.id===selected.id && n.stage===selected.stage && n.intent===verb;
}
function update() {
  $('total').textContent = notes.length || '';
  document.querySelectorAll('.undo').forEach(b => b.disabled = !historyStack.length);
  if (selected) {
    const liked = notes.some(n => same(n,'like'));
    press($('like'),liked);
    $('like').textContent = liked ? '♥ 喜欢' : '♡ 喜欢';
    press($('keep'),notes.some(n => same(n,'keep')));
  }
  if ($('journal').hidden) return;
  $('intro').textContent = (notes.length ? '点一条可回到原稿现场。' : '点模型或地面，留下喜欢、想法或建造位置。') +
    (canStore ? '手记只存于当前浏览器。' : '本页未能自动保存，请先导出。') +
    '导出交给作者，保留请求仍待确认。导入会替换手记，可撤销。';
  $('list').replaceChildren();
  notes.forEach((n,i) => {
    const item = document.createElement('article');
    item.className = 'row';
    const index = stageIndex(n.stage);
    const open = button(item,ordinal(index)+' · '+label(index,n.id)+' · '+verbs[n.intent],() => {
      jump(index);
      selectView(n.camera || overview);
      choose(n);
    });
    const detail = document.createElement('span');
    detail.textContent = n.text || n.id;
    open.append(detail);
    button(item,'移除',() => change(notes.filter((_,j) => j!==i),'已移除'));
    $('list').prepend(item);
  });
}
function change(next,message,saveUndo=true) {
  if (next.length>1000) { announce('手记已满，请先导出并移除一部分');return; }
  if (saveUndo) historyStack.push(notes);
  if (historyStack.length>30) historyStack.shift();
  notes = next;
  if (canStore) {
    try { localStorage.setItem(keyOf('notes'),JSON.stringify(payload())); }
    catch { canStore = false; }
  }
  update();
  announce(message+(canStore ? '' : ' · 仅在本页有效，请导出'));
}
function choose(item) {
  closePanels();
  selected = item;
  $('hint').hidden = true;
  $('pick').hidden = false;
  $('object').textContent = label(current,item.id);
  $('where').textContent = [item.zone,item.id].filter(Boolean).join(' / ');
  $('coords').textContent = '落点 '+item.point.map(x=>x.toFixed(2)).join('，')+' 米';
  $('text').value = '';
  formMode(false);
  update();
  placeMarker();
}
function record(intent,text='') {
  if (!selected) return;
  const single = intent==='keep' || intent==='like';
  if (single && notes.some(n => same(n,intent))) {
    change(notes.filter(n => !same(n,intent)),'已取消'+verbs[intent]);
    return;
  }
  const note = {...selected,intent,text};
  change([...notes,note],intent==='keep' ? '请求已记下，尚未锁定' : '已写进手记');
}
$('like').onclick = () => record('like');
$('keep').onclick = () => record('keep');
function formMode(building) {
  $('note').dataset.intent = building ? 'build' : 'comment';
  $('text').placeholder = building ? '想在这里建什么？' : '这个位置可以……';
  $('text').setAttribute('aria-label',building ? '建造建议' : '点位留言');
  $('submit-note').textContent = building ? '记下' : '留言';
  $('build').textContent = building ? '改为留言' : '在这里建…';
}
$('build').onclick = () => {
  formMode($('note').dataset.intent!=='build');
  $('text').focus();
};
$('note').onsubmit = e => {
  e.preventDefault();
  if (!$('text').value.trim()) return;
  record($('note').dataset.intent,$('text').value.trim());
  $('text').value = '';
};
document.querySelectorAll('.undo').forEach(b => b.onclick = () => {
  if (historyStack.length) change(historyStack.pop(),'已撤销',false);
});
document.querySelectorAll('.close').forEach(b => b.onclick = closePanels);
$('book').onclick = () => {
  const open = $('journal').hidden;
  closePanels();
  $('journal').hidden = !open;
  update();
};
$('export').onclick = () => {
  const a = document.createElement('a');
  a.download = 'journey-notes.json';
  a.href = URL.createObjectURL(new Blob([JSON.stringify(payload(),null,2)+'\n'],{type:'application/json'}));
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href),3000);
};
$('restore').onclick = () => $('file').click();
$('file').onchange = async () => {
  const file = $('file').files[0];
  $('file').value = '';
  if (!file) return;
  try {
    if (file.size>8*1024*1024) throw Error('文件超过 8 MiB');
    const next = decode(JSON.parse(await file.text()));
    change(next,'已恢复 '+next.length+' 条手记');
  } catch (e) { announce('导入失败，原有手记未改变 · '+e.message); }
};

if (matchMedia('(pointer:coarse)').matches) $('hint').textContent = '单指环顾，双指缩放 · 轻点留下想法';
resize();
jump(last);
selectView(overview);
$('hint').hidden = false;
try {
  const old = localStorage.getItem(keyOf('notes'));
  if (old) notes = decode(JSON.parse(old));
  seen = stageIndex(localStorage.getItem(keyOf('seen')));
  if (seen>=0 && seen<last) {
    jump(last);
    announce('上次来过第 '+ordinal(seen)+' 稿，此后新增 '+(last-seen)+' 稿');
  }
  localStorage.setItem(keyOf('seen'),stages[last].id);
} catch {
  canStore = false;
  announce('无法恢复本地手记，本次内容请导出留存');
}
update();
