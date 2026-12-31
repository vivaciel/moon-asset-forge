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
    const make=(name,settings,render=false)=>{
      const output=join(dir,name);
      execFileSync('_build/native/debug/build/cmd/forge/forge.exe',
        ['pack',source,output,'--art','real@1','--views',save(name+'.json',settings),...(render?['--render','relief@1']:[])]);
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
    // Two copies still share one mesh and slot. A numeric single-part pin
    // must split only the draw batch and survive print lighting and reopen.
    await page.locator('#finish-age').fill('83');
    const aged=await shot(),pinned=await settings();
    assert(aged!==before);
    assert.deepEqual(pinned.weathering.paths,{窗框1:{age:.83}});
    assert.equal(pinned.weathering.age,.52);
    await page.click('#finish-inherit');
    assert(before===await shot());
    await open('pin-reload',pinned);
    assert(aged===await shot());
    await page.mouse.click(360,340);
    await page.click('#finish-inherit');
    await page.selectOption('#surface','timber');
    assert(await page.isVisible('#finish-grainDirection'));
    const wood=await shot();
    await page.locator('#finish-grainDirection').fill('50');
    assert(wood!==await shot());
    await page.selectOption('#surface','ceramic');
    assert(await page.isVisible('#finish-glaze'));
    assert(!await page.isVisible('#finish-grainDirection'));
    await page.selectOption('#surface','fabric');
    const cloth=await shot();
    await page.locator('#finish-transmission').fill('90');
    assert(cloth!==await shot());
    await open('reset',views);
    await page.mouse.click(360,340);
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
    const render=async(name,opts)=>{
      const url=make(name,opts,true);
      await page.goto(url);await page.waitForFunction(()=>!!window.inspectPack);
      assert(await page.isVisible('#edit-materials'));
      return shot();
    };
    const lit=await render('lit',views);
    assert(lit!==await render('lit-part',doc));
    assert(lit!==await render('lit-pin',pinned));
    await page.selectOption('#print-render','');
    assert(aged===await shot());
    await open('stale',{...views,finishPaths:{旧件:'timber'},weathering:{paths:{旧件:{age:.5}}}});
    await page.click('#edit-materials');
    assert.match(await page.innerText('#finish-warning'),/未匹配.*旧件/);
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
    // A clear pane and a receiver can both be split off a shared box.
    await edit({finishPaths:{窗框1:'clearGlass',窗框2:'interior',外墙:'lightStrip'}});
    assert(await page.isVisible('#finish-transmission'));
    assert(await page.isVisible('#finish-power'));
    const mixed=await shot();
    await page.locator('#finish-transmission').fill('0');
    assert(mixed!==await shot());
    await page.click('#finish-undo');
    assert(mixed===await shot());
    async function display(name,config,file='examples/glazing.json'){
      const output=join(dir,name);
      execFileSync('_build/native/debug/build/cmd/forge/forge.exe',[
        'pack',file,output,'worlds/glazing.json','--art','real@1',
        '--views',save(name+'.json',config)]);
      await page.goto(pathToFileURL(join(output,'preview.html')).href);
      await page.waitForFunction(()=>!!window.inspectPack);
    }
    await display('case',{lighting:'night',views:[{name:'展柜',eye:[1.65,1.52,3.65],
      target:[0,1.28,0],fov:41,near:.04}],fixedViews:true,weathering:{age:.2,spots:.1},
      finishes:{clearGlass:'clearGlass'}});
    const light=await shot();
    const sampleWall=()=>page.evaluate(()=>{
      const canvas=document.querySelector('canvas'),gl=canvas.getContext('webgl2');
      const pixels=new Uint8Array(4);
      window.inspectPack.draw();
      // Interior back panel, away from the luminous strip and frame.
      gl.readPixels(Math.round(.39*canvas.width),Math.round(.60*canvas.height),1,1,
        gl.RGBA,gl.UNSIGNED_BYTE,pixels);
      return pixels[0];
    });
    const wall=await sampleWall();
    await page.click('#edit-materials');
    await page.selectOption('#finish-slot','lightStrip');
    assert(!await page.isVisible('#finish-transmission'));
    await page.locator('#finish-power').fill('0');
    assert((await sampleWall())+20<wall,'strip must light the lining');
    await page.click('#finish-undo');
    assert(light===await shot());
    await page.selectOption('#finish-slot','clearGlass');
    assert(!await page.isVisible('#finish-power'));
    await page.locator('#finish-transmission').fill('12');
    const tinted=await shot();
    assert(tinted!==light);
    const saved=await settings();
    assert.equal(saved.weathering.slots.clearGlass.transmission,.12);
    await edit({weathering:{slots:{lightStrip:{power:.24}}}});
    const merged=await settings();
    assert.equal(merged.weathering.slots.clearGlass.transmission,.12);
    assert.equal(merged.weathering.slots.lightStrip.power,.24);
    assert.equal(merged.weathering.age,.2);
    const pickFile=page.waitForEvent('filechooser');
    await page.click('#finish-replace');
    await (await pickFile).setFiles({name:'patch.json',mimeType:'application/json',
      buffer:Buffer.from(JSON.stringify({weathering:{age:.6}}))});
    await page.waitForFunction(()=>document.getElementById('finish-message').textContent.includes('整套替换'));
    assert.deepEqual((await settings()).weathering,{age:.6});
    await page.click('#finish-undo');
    assert.deepEqual((await settings()).weathering,merged.weathering);
    await page.click('#finish-undo');
    await edit({weathering:{power:2}});
    assert.match(await page.innerText('#finish-message'),/weathering.power/);
    assert(tinted===await shot());
    await display('saved',saved);
    assert(tinted===await shot());
    await page.click('#prints>button');
    await page.click('#prints>button');
    assert(tinted===await shot());
    // Reuse the same exhibit placements in a taller case on a higher base.
    const taller=JSON.parse(fs.readFileSync('examples/glazing.json'));
    taller.assets.find(a=>a.id==='case').params.height+=.4;
    taller.assets.find(a=>a.id==='plinth').params.size[1]+=.1;
    await display('taller',saved,save('resized.json',taller));
    const exhibits=name=>JSON.parse(fs.readFileSync(join(dir,name,'pack.json')))
      .instances.filter(row=>['瓶','瓶二'].includes(row.id));
    const initial=exhibits('case'),resized=exhibits('taller');
    assert.equal(resized.length,2);
    for(const row of resized){
      const before=initial.find(r=>r.id===row.id);
      assert.deepEqual(row.rotation,[0,0,0,1]);
      assert.equal(row.seed,before.seed);
      assert(Math.abs(row.position[1]-before.position[1]-(row.id==='瓶'?.1:.3))<1e-8);
    }
    assert.deepEqual(errors,[]);
    console.log('OK  pair gap and depth, isolated finish, pending group, undo, reload, shared geometry, clear panes and local strip illumination');
  }finally{
    await browser.close();
    fs.rmSync(dir,{recursive:true,force:true});
  }
})().catch(error=>{console.error(error);process.exitCode=1});
