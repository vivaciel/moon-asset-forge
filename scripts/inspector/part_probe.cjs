// Integration check for shared prototypes. Run at the repository root after
// a native build, with the same Three.js archive and Chrome as real_probe.
const {chromium}=require('playwright-core');
const {pathToFileURL}=require('node:url');
const {execFileSync}=require('node:child_process');
const {join}=require('node:path');
const fs=require('node:fs');
const assert=require('node:assert/strict');

(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROME,
    args:process.platform==='darwin'?['--use-angle=metal']:[]});
  const dir=fs.mkdtempSync('out/part-probe.');
  try{
    function save(name,data){
      const file=join(dir,name);
      fs.writeFileSync(file,JSON.stringify(data));
      return file;
    }
    const source=save('parts.json',{parts:{
      窗框1:{size:[1,1,.25],position:[-.8,0,0]},
      窗框2:{asset:'窗框1',position:[.8,0,0]},
      外墙:{asset:'窗框1',position:[-.25,0,-.55]}
    }});
    const views={lighting:'day',weathering:{age:.52,spots:.38},finishes:{default:'concrete'},
      views:[{name:'正面',eye:[0,.5,4],target:[0,.5,0],fov:40}]};
    const make=(name,settings)=>{
      const output=join(dir,name);
      execFileSync('_build/native/debug/build/cmd/forge/forge.exe',
        ['pack',source,output,'--art','real@1','--views',save(name+'.json',settings)]);
      return pathToFileURL(join(output,'preview.html')).href;
    };
    const page=await browser.newPage({offline:true,viewport:{width:1120,height:680}});
    const errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    page.on('console',m=>{if(m.type()==='error')errors.push(m.text().slice(-300))});
    async function open(name,settings){
      await page.goto(make(name,settings));
      await page.waitForFunction(()=>!!window.inspectPack);
    }
    const shot=()=>page.evaluate(()=>{
      window.inspectPack.draw();
      return document.querySelector('canvas').toDataURL();
    });
    const edit=async data=>{
      await page.locator('#finish-file').setInputFiles({name:'views.json',mimeType:'application/json',
        buffer:Buffer.from(JSON.stringify(data))});
      await page.waitForFunction(()=>document.getElementById('finish-message').textContent!=='');
    };
    const settings=async()=>{
      const download=page.waitForEvent('download');
      await page.click('#finish-save');
      return JSON.parse(fs.readFileSync(await (await download).path()));
    };
    await open('original',views);
    const before=await shot();
    assert.equal(await page.evaluate(()=>window.inspectPack.stats().meshes),1);
    await page.mouse.click(360,340);
    await page.click('#measure');
    await page.mouse.click(550,340);
    const gap=await page.textContent('#measurement');
    assert.match(gap,/Z 30.00 cm/);
    assert.match(gap,/先选件挡住后选件约 [1-9]/);
    assert(before===await shot(),'measurement must not edit the scene');
    await page.mouse.click(360,340);
    assert.match(await page.innerText('#finish-slot option:checked'),/仅此件/);
    await page.selectOption('#surface','oxidizedSteel');
    const one=await shot(),doc=await settings();
    assert(before!==one);
    assert.deepEqual(doc.finishPaths,{窗框1:'oxidizedSteel'});
    await page.click('#finish-review summary');
    const second=page.locator('#finish-list button').filter({hasText:'窗框'});
    assert.match(await second.innerText(),/窗框 × 1/);
    await second.click();
    await page.selectOption('#surface','paintedMetal');
    const two=await shot();
    assert(two!==one);
    assert.deepEqual((await settings()).finishPaths,{窗框1:'oxidizedSteel',窗框2:'paintedMetal'});
    await page.click('#finish-undo');
    assert(one===await shot());
    await page.click('#finish-undo');
    assert(before===await shot());
    await edit(doc);
    assert(one===await shot());
    await page.selectOption('#surface','glass');
    const glass=await shot();
    await edit({finishPaths:{外墙:'bad'},finishes:{default:'rubber'}});
    assert.match(await page.innerText('#finish-message'),/finishPaths/);
    assert(glass===await shot());
    await open('reopened',doc);
    assert(one===await shot());
    await open('bare',{...views,finishes:{},finishPaths:{窗框1:'oxidizedSteel'}});
    await page.mouse.click(360,340);
    await page.selectOption('#finish-slot','default');
    assert(await page.isVisible('#finish-dials'));
    const fresh=await shot();
    await page.locator('#finish-age').fill('91');
    assert(fresh!==await shot());
    assert.equal((await settings()).weathering.slots.default.age,.91);
    await page.click('#finish-undo');
    assert(fresh===await shot());
    assert.deepEqual(errors,[]);
    console.log('OK  pair gap and depth, isolated finish, pending group, undo, reload and shared geometry');
  }finally{
    await browser.close();
    fs.rmSync(dir,{recursive:true,force:true});
  }
})().catch(error=>{console.error(error);process.exitCode=1});
