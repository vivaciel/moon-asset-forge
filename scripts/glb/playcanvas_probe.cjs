// Optional import and rendering test with local playcanvas and playwright-core.
// No server or remote assets. This measures a static model under one light.
const { chromium }=require('playwright-core');
const assert=require('node:assert/strict');
const { readFileSync,writeFileSync }=require('node:fs');
const { resolve }=require('node:path');

async function run() {
  const [file,views,png]=process.argv.slice(2);
  const raw=readFileSync(file);
  const gltf=JSON.parse(raw.subarray(20,20+raw.readUInt32LE(12)));
  const view=views&&views!=='-'?JSON.parse(readFileSync(views)).views?.[0]:null;
  const browser=await chromium.launch({executablePath:process.env.CHROME,
    args:process.platform==='darwin'?['--use-angle=metal']:[]});
  try {
    const errors=[];
    const page=await browser.newPage({viewport:{width:1280,height:720}});
    page.on('pageerror',e=>errors.push(e.message));
    page.on('console',e=>{if(e.type()==='error')errors.push(e.text())});
    await page.route('**/*',route=>{
      const url=route.request().url();
      if(url==='http://forge.test/')return route.fulfill({contentType:'text/html',body:
        '<link rel="icon" href="data:,"><body style="margin:0"><canvas width="1280" height="720"></canvas></body>'});
      if(url==='http://forge.test/model.glb')return route.fulfill({contentType:'model/gltf-binary',body:raw});
      return route.abort();
    });
    await page.goto('http://forge.test/');
    await page.addScriptTag({path:require.resolve('playcanvas')});
    const batchMetres=Number(process.env.BATCH_METRES||0);
    assert(Number.isFinite(batchMetres)&&batchMetres>=0);
    const result=await page.evaluate(async ({view,batchMetres})=>{
      const app=new pc.Application(document.querySelector('canvas'));
      const model=await new Promise((ok,fail)=>{
        setTimeout(()=>fail(Error('GLB load timeout')),20000);
        app.assets.loadFromUrl('model.glb','container',(err,asset)=>err?fail(Error(err)):ok(asset.resource));
      });
      const root=model.instantiateRenderEntity();
      app.root.addChild(root);
      const draws=root.findComponents('render').flatMap(r=>r.meshInstances);
      const box=draws[0].aabb.clone();
      for(const d of draws)box.add(d.aabb);
      const span=box.halfExtents.length()*2;
      const camera=new pc.Entity('camera');
      camera.addComponent('camera',{fov:view?.fov||43,farClip:span*8+20,nearClip:.01,
        clearColor:new pc.Color(.66,.72,.8)});
      app.root.addChild(camera);
      if(view) {
        camera.setPosition(...view.eye);
        camera.lookAt(...view.target);
      } else {
        camera.setPosition(new pc.Vec3(.42,.58,.84).mulScalar(span*1.25).add(box.center));
        camera.lookAt(box.center);
      }
      const light=new pc.Entity('sun');
      light.addComponent('light',{type:'directional',intensity:2});
      light.setEulerAngles(44,30,0);
      app.root.addChild(light);
      app.scene.ambientLight=new pc.Color(.46,.53,.61);
      if(batchMetres) {
        const group=app.batcher.addGroup('static',false,batchMetres);
        for(const component of root.findComponents('render'))component.batchGroupId=group.id;
      }
      app.start();
      const samples=[];
      let last;
      for(let i=-15;i<90;i++) {
        const now=await new Promise(requestAnimationFrame);
        if(i>=0)samples.push(now-last);
        last=now;
      }
      samples.sort((a,b)=>a-b);
      const maps=model.materials.filter(({resource:m})=>m.diffuseMap&&m.normalMap&&m.aoMap&&
        m.glossMap===m.aoMap&&m.metalnessMap===m.aoMap);
      return {engine:pc.version,batchMetres,device:app.graphicsDevice.deviceType,instances:draws.length,
        meshes:model.renders.length,materials:model.materials.length,textured:maps.length,
        textures:model.textures.length,calls:app.stats.drawCalls.total,
        span,p50ms:samples[44],p95ms:samples[85]};
    },{view,batchMetres});
    assert.equal(result.instances,gltf.nodes.filter(n=>n.mesh!==undefined).length);
    assert.equal(result.meshes,gltf.meshes.length);
    assert.equal(result.materials,gltf.materials.length);
    assert.equal(result.textures,gltf.textures?.length||0);
    assert.equal(result.textured,gltf.materials.filter(m=>m.normalTexture).length);
    assert(result.calls>0&&result.span>0);
    assert.deepEqual(errors,[]);
    if(png)writeFileSync(resolve(png),await page.screenshot(),{flag:'wx'});
    console.log(JSON.stringify({chrome:browser.version(),...result}));
  } finally {
    await browser.close();
  }
}

run().catch(e=>{ console.error(e);process.exitCode=1; });
