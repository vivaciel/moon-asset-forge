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
    await page.selectOption('#finish-slot','default');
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
    assert.deepEqual(result,{maps:15,periods:3});
    if(!await page.isVisible('#finish-save'))await page.click('#edit-materials');
    const saved=page.waitForEvent('download');
    await page.getByText('保存时段与材质').click();
    const settings=JSON.parse(fs.readFileSync(await (await saved).path()));
    assert.equal(settings.lighting,'night');
    assert.equal(settings.finishes.default,'steel');
    assert.ok(!settings.prints);
    const slide=(key,n)=>page.locator('#finish-'+key).fill(String(n));
    const shot=()=>page.evaluate(()=>{
      const {draw}=window.inspectPack;
      draw();
      return document.querySelector('canvas').toDataURL();
    });
    const read=async data=>{
      await page.locator('#finish-file').setInputFiles({name:'views.json',mimeType:'application/json',
        buffer:Buffer.from(JSON.stringify(data))});
      await page.waitForFunction(()=>document.querySelector('#finish-message').innerText.length>0);
    };
    const start=await shot();
    await slide('detail',92);
    assert(start!==await shot(),'local texture control must affect steel');
    const closeUp=page.waitForEvent('download');
    await page.click('#finish-save');
    const closeDoc=JSON.parse(fs.readFileSync(await (await closeUp).path()));
    assert.equal(closeDoc.weathering.slots.default.detail,.92);
    await page.click('#finish-undo');
    assert(start===await shot(),'texture undo');
    await slide('gloss',84);
    const polished=await shot();
    assert(start!==polished,'gloss must affect the reflection');
    const glossSave=page.waitForEvent('download');
    await page.click('#finish-save');
    const glossDoc=JSON.parse(fs.readFileSync(await (await glossSave).path()));
    assert.equal(glossDoc.weathering.slots.default.gloss,.84);
    await page.click('#finish-undo');
    assert(start===await shot(),'gloss undo');
    await read(glossDoc);
    assert(polished===await shot(),'gloss round trip');
    await page.click('#finish-undo');
    await slide('age',79);
    const aged=await shot();
    assert(start!==aged,'age must change the image');
    await slide('spots',93);
    const spotted=await shot();
    assert(aged!==spotted,'spots must change the image independently');
    await page.click('#finish-undo');
    assert(aged===await shot(),'undo needs to restore the previous finish');
    await page.selectOption('#finish-slot','');
    await slide('age',15);await slide('spots',7);
    await page.selectOption('#finish-slot','default');
    const dials=()=>page.locator('#finish-dials input').evaluateAll(inputs=>inputs.map(el=>Number(el.value)));
    assert.deepEqual(await dials(),[79,7,0,0,76,72]);
    const savedEdit=page.waitForEvent('download');
    await page.click('#finish-save');
    const doc=JSON.parse(fs.readFileSync(await (await savedEdit).path()));
    assert.deepEqual(doc.weathering,{age:.15,spots:.07,slots:{default:{age:.79}}});
    const before=await shot();
    await page.click('#finish-inherit');
    assert.deepEqual(await dials(),[15,7,0,0,76,72]);
    await read({...doc,lighting:'day',views:[]});
    assert.equal(await page.inputValue('#lighting'),'night');
    assert(before===await shot(),'read only material settings');
    await page.selectOption('#surface','glass');
    assert(!await page.isVisible('#finish-gloss'));
    const glass=await shot();
    await read({finishes:{default:'steel'},weathering:{spots:-2}});
    assert.match(await page.innerText('#finish-message'),/weathering.spots/);
    assert(glass===await shot(),'rejected input must be atomic');
    await page.selectOption('#surface','apartments');
    assert(await page.isVisible('#windows'));
    await page.selectOption('#surface','fabric');
    assert(!await page.isVisible('#windows'));
    await page.selectOption('#surface','sheetMetal');
    assert(await page.isVisible('#finish-gloss'));
    await page.setViewportSize({width:390,height:844});
    assert(await page.evaluate(()=>{
      const box=id=>document.getElementById(id).getBoundingClientRect();
      return box('tip').right<=innerWidth&&box('tip').bottom<box('prints').top&&
        box('finish-save').right<=box('tip').right;
    }));
    assert.deepEqual(failures,[]);
    console.log('OK  15 materials, 3 periods, camera, reset, wear and gloss controls, undo, slot inheritance, save/load, narrow layout');
  } finally {await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1});
