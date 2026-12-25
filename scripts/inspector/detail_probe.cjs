// Optional offline check of the exact camera/pack pairs emitted by inspect_detail.py.
const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const fs=require('node:fs');
const assert=require('node:assert/strict');
(async()=>{
  const dir=resolve(process.argv[2]);
  const {views}=JSON.parse(fs.readFileSync(resolve(dir,'views.json'),'utf8'));
  const browser=await chromium.launch({executablePath:process.env.CHROME || undefined,
    args:process.platform==='darwin' ? ['--use-angle=metal'] : []});
  try{
    const page=await browser.newPage({deviceScaleFactor:1});
    page.setDefaultTimeout(15000);
    await page.route(/^https?:/,route=>route.abort());
    const errors=[], measurements={browser:browser.version()};
    page.on('pageerror',e=>errors.push(e.message));
    for(const side of ['before','after']){
      await page.goto(pathToFileURL(resolve(dir,side+'.html')).href);
      await page.waitForFunction(()=>!!window.inspectPack);
      await page.keyboard.press('h');
      const results=[];
      for(const [i,v] of views.entries()){
        await page.setViewportSize({width:v.width,height:v.height});
        const data=await page.evaluate(async i=>{
          const {camera,orbit,view,draw,stats}=window.inspectPack;
          view(i);
          for(let j=0;j<3;j++)await new Promise(requestAnimationFrame);
          draw();
          return {eye:camera.position.toArray(),target:orbit.target.toArray(),fov:camera.fov,
                  near:camera.near,aspect:camera.aspect,stats:stats()};
        },i);
        for(const k of ['eye','target'])assert(data[k].every((x,j)=>Math.abs(x-v[k][j])<1e-6));
        assert.equal(data.fov,v.fov);
        assert.equal(data.near,v.near);
        assert.equal(data.aspect,v.width/v.height);
        assert.equal(data.stats.missing,0);
        assert(data.stats.calls>0);
        const image='host-'+String(i+1).padStart(3,'0')+'-'+side+'.png';
        await page.screenshot({path:resolve(dir,image)});
        results.push({...data,name:v.name,image});
      }
      measurements[side]=results;
    }
    assert.deepEqual(errors,[]);
    fs.writeFileSync(resolve(dir,'host.json'),JSON.stringify(measurements,null,2)+'\n');
  }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
