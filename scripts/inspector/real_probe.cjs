// Native pack → offline WebGL. Use a static pack with a single ordinary
// material under the centre of the camera, and real@1 as the first art card.
const {chromium}=require('playwright-core');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const fs=require('node:fs');
const assert=require('node:assert/strict');

(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROME,
    args:process.platform==='darwin'?['--use-angle=metal']:[]});
  try{
    const page=await browser.newPage({viewport:{width:960,height:640},offline:true});
    const failures=[];
    page.on('pageerror',e=>failures.push(e.message));
    page.on('console',m=>{if(m.type()==='error'||/CONTEXT_LOST|GL_INVALID/.test(m.text()))failures.push(m.text())});
    page.on('request',r=>{if(/^https?:/.test(r.url()))failures.push(r.url())});
    await page.goto(pathToFileURL(resolve(process.argv[2])).href);
    await page.waitForFunction(()=>window.inspectPack!==undefined);
    await page.mouse.click(480,320);
    const result=await page.evaluate(()=>{
      const {camera,orbit,draw,stats}=window.inspectPack;
      const byId=id=>document.getElementById(id);
      const canvas=document.querySelector('canvas'),surface=byId('surface'),light=byId('lighting');
      const key=()=>JSON.stringify([camera.position,camera.quaternion,camera.fov,orbit.target,
        stats().instances,stats().meshes]);
      const start=key();
      const capture=()=>{
        draw();
        if(!stats().calls||stats().triangles<=0||start!==key())throw Error('invalid geometry or camera');
        return canvas.toDataURL();
      };
      const select=(node,value)=>{node.value=value;node.onchange();return capture()};
      if(!surface.offsetWidth)throw Error('click missed a paintable instance');
      const base=capture(),frames=new Set();
      for(const opt of [...surface.options].slice(2))frames.add(select(surface,opt.value));
      const wet=select(surface,'wetConcrete');
      const sky=new Set(['day','dusk','night'].map(k=>select(light,k)));
      const toggle=document.querySelector('#prints>button');
      toggle.click();const plain=capture();toggle.click();
      if(select(light,'day')!==wet||plain===wet||select(surface,'')!==base)
        throw Error('failed to recover a saved material or period');
      select(surface,'steel');select(light,'night');
      return {maps:frames.size,periods:sky.size};
    });
    assert.deepEqual(result,{maps:7,periods:3});
    const saved=page.waitForEvent('download');
    await page.getByText('保存时段与材质').click();
    const settings=JSON.parse(fs.readFileSync(await (await saved).path()));
    assert.equal(settings.lighting,'night');
    assert.equal(settings.finishes.default,'steel');
    assert.ok(!settings.prints);
    assert.deepEqual(failures,[]);
    console.log('OK  7 materials, 3 periods, reset, unchanged camera and geometry, offline settings');
  } finally {await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1});
