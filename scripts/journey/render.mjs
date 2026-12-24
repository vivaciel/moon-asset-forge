const $ = id => document.getElementById(id);
addEventListener('unhandledrejection', event => {
  $('loading').hidden = false;
  $('loading').textContent = '请用支持 WebGL 2 的浏览器打开 · ' + event.reason;
});
const [options, inputs, sources, [core, rendererModule, orbitModule]] = JSON.parse($('data').textContent);
$('data').remove();
const {views, stages} = options, model = false;
/* INIT */
orbit.maxPolarAngle = Math.PI;
// 轮廓线会把高频波纹描成密集白点。沿用 pack 的水面颜色和实际高光图案。
for (const key of Object.keys(options.finishes)) {
  if (options.finishes[key]==='water') delete options.finishes[key];
}

// 一个快照只用一个场景组。切换时只改变可见性，镜头和控制目标保持原位。
const bounds = new T.Box3(), prototypes = new Map(), materials = new Map();
function snapshot(pack) {
  const world = new T.Group(), packs = [pack];
  const buckets = new Map(), unresolved = new Map();
  /* BATCHES */
  const items = new Map();
  for (const batch of renderables) for (const item of batch.userData.items) {
    items.set(item.row.id, {box:batch.geometry.boundingBox.clone().applyMatrix4(item.pose), ...item});
  }
  const parents = new Map(pack.nodes.map(r => [r.id, r.parent]));
  world.visible = false;
  return {group:world, bounds, renderables, items, parents};
}
const shots = inputs.map(snapshot);
for (const shot of shots) {
  world.add(shot.group);
  bounds.union(shot.bounds);
}
/* LIGHT */

// 海面可能比要看的小镇大很多。按首个镜头的取景范围调节阴影分辨率、远雾和笔触。
const overview = views[0];
const focus = v(...overview.target);
const reach = v(...overview.eye).distanceTo(focus);
if (!views.some(view => view.name==='俯视')) {
  views.push({name:'俯视',eye:focus.clone().add(v(0,reach,reach*.0001)).toArray(),
    target:focus.toArray(),fov:overview.fov});
}
const area = Math.min(width, reach * .76);
sun.position.sub(center).add(focus);
sun.target.position.copy(focus);
Object.assign(sun.shadow.camera, {left:-area, right:area, top:area, bottom:-area});
sun.shadow.camera.updateProjectionMatrix();
sun.shadow.normalBias = area * .00044;
sun.shadow.bias = -.000018;
camera.near = Math.min(camera.near, .067);
camera.far = Math.max(camera.far, reach * 5);
orbit.maxDistance = Math.max(orbit.maxDistance, reach * 4);
world.fog = null;
uniforms.clip.value.set(camera.near, camera.far);
uniforms.screen = {value: new T.Vector2()};
uniforms.reach = {value: reach};
const finishing = new T.ShaderMaterial({uniforms, depthTest:false, depthWrite:false,
  vertexShader: 'varying vec2 uv0; void main(){uv0=uv;gl_Position=vec4(position.xy,0.,1.);}',
  fragmentShader: `/* LOOK */`});
post.add(new T.Mesh(new T.PlaneGeometry(2,2), finishing));

let pending = false;
function draw() {
  pending = false;
  gl.info.reset();
  dome.position.copy(camera.position);
  uniforms.reach.value = Math.max(reach,camera.position.distanceTo(orbit.target));
  gl.setRenderTarget(target);
  gl.render(world,camera);
  gl.setRenderTarget(null);
  gl.render(post,ortho);
  placeMarker();
  $('loading').hidden = true;
}
function schedule() {
  if (!pending) requestAnimationFrame(draw);
  pending = true;
}
function resize() {
  camera.aspect = innerWidth / innerHeight;
  camera.updateProjectionMatrix();
  gl.setSize(innerWidth,innerHeight);
  target.setSize(gl.domElement.width,gl.domElement.height);
  uniforms.screen.value.set(target.width,target.height);
  schedule();
}
const ray = new T.Raycaster();
function pickAt(x,y) {
  camera.updateMatrixWorld();
  ray.setFromCamera(new T.Vector2(2*x/innerWidth-1, 1-2*y/innerHeight),camera);
  const hit = ray.intersectObjects(shots[current].renderables, false)[0];
  if (!hit) return null;
  const {row,zone} = hit.object.userData.items[hit.instanceId];
  return {stage:stages[current].id,revision:stages[current].revision,id:row.id,...(zone ? {zone} : {}),
    point:hit.point.toArray(),camera:pose()};
}
const pose = () => ({eye:camera.position.toArray(),target:orbit.target.toArray(),
  fov:camera.fov,aspect:camera.aspect});
function aim(view) {
  camera.fov = view.fov || 43;
  orbit.target.set(...view.target);
  camera.position.set(...view.eye);
  if (view === overview || view.name === '俯视') {
    // 窄屏放远，首屏和鸟瞰尽可能保留横向内容。街景和复访使用原始机位。
    camera.position.sub(orbit.target).multiplyScalar(Math.max(1,1.36/camera.aspect)).add(orbit.target);
  }
  camera.updateProjectionMatrix();
  orbit.update();
  schedule();
}
