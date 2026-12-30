// Optional real WebGL check. Run on a page made with at least two palettes and two
// render settings. The page stays offline and uses its bundled pack.
const {chromium} = require('playwright-core');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

async function verify(browser,file) {
  const page = await browser.newPage({viewport:{width:1060,height:760},deviceScaleFactor:1});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.on('console',m=>{if(m.type()==='error') errors.push(m.text())});
  page.on('request',r=>{if(/^https?:/.test(r.url()))errors.push('external request '+r.url())});
  try {
    await page.goto(pathToFileURL(resolve(file)).href);
    await page.waitForFunction(()=>!!window.inspectPack);
    const report = await page.evaluate(async()=>{
      const {camera,orbit,stats,view,draw}=window.inspectPack;
      const art=document.querySelector('#print-art'), light=document.querySelector('#print-render');
      const toggle=document.querySelector('#prints button');
      const choose=(pick,value)=>{pick.value=value;pick.dispatchEvent(new Event('change'))};
      const canvas=document.querySelector('canvas');
      const capture=()=>{draw();return canvas.toDataURL()};
      const pose=()=>JSON.stringify([camera.position, camera.quaternion, camera.fov, orbit.target]);
      const snapshots=[];
      // Exercise every bundled card with its own light. In particular, a
      // coarse target must not leak into the next card or the original.
      const originalPose=pose(), initial=capture(), geometry=JSON.stringify(stats());
      choose(light,'');
      const frames=new Set();
      for(const option of [...art.options].slice(1)){
        choose(art,option.value);
        frames.add(capture());
        if(originalPose!==pose() || JSON.stringify(stats())!==geometry)
          throw Error('changing the look changed the camera or meshes');
      }
      if(frames.size!==art.options.length-1)throw Error('indistinguishable art cards');
      choose(art,'0');choose(light,'0');
      if(initial!==capture())throw Error('original render target was not restored');
      for(const i of [0,1,2]){
        view(i);
        const original=pose();
        const styled=capture(), before=stats();
        toggle.click();
        const raw=capture(), after=stats();
        if(styled===raw || JSON.stringify(before)!==JSON.stringify(after)) throw Error('same appearance or changed geometry');
        toggle.click();
        if(styled!==capture())throw Error('failed to restore preset');
        choose(light,'');
        const palette=capture();
        choose(art,'');
        if(raw!==capture())throw Error('both off should reproduce original');
        choose(light,'0');
        const ink=capture();
        choose(art,'1');choose(light,'1');
        const second=capture();
        if(new Set([styled,raw,palette,ink,second]).size!==5)throw Error('independent controls lost');
        choose(art,'0');choose(light,'0');
        if(original!==pose() || styled!==capture())throw Error('moved camera or unstable colors');
        snapshots.push(before);
      }
      view(0);
      const timings={};
      for(const name of ['styled','original']){
        if(name==='original')toggle.click();
        const ticks=[];
        let last;
        for(let i=0;i<33;i++){
          const now=await new Promise(requestAnimationFrame);
          draw();
          if(i>=9)ticks.push(now-last);
          last=now;
        }
        ticks.sort((a,b)=>a-b);
        timings[name]={medianMs:+ticks[12].toFixed(1),p95Ms:+ticks[22].toFixed(1)};
      }
      toggle.click();
      return {looks:frames.size,snapshots,timings};
    });
    let selected=null;
    for(const [x,y] of [[530,380],[490,320],[500,455],[633,484],[436,396]]) {
      await page.mouse.click(x,y);
      if(await page.locator('#tip').isVisible()){selected=await page.locator('#item').textContent();break;}
    }
    assert.ok(selected, 'expected a visible pick');
    await page.locator('nav button').filter({hasText:'线框'}).click();
    await page.locator('nav button').filter({hasText:'线框'}).click();
    await page.setViewportSize({width:390,height:844});
    const ui=await page.evaluate(()=>{
      const a=document.querySelector('#prints').getBoundingClientRect();
      const b=document.querySelector('nav').getBoundingClientRect();
      return a.left>=0 && a.right<=innerWidth && a.bottom<b.top;
    });
    assert.ok(ui, 'palette controls outside viewport or covering nav');
    assert.deepEqual(errors,[]);
    console.log(JSON.stringify({file,selected,...report}));
  } finally { await page.close(); }
}
(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROME||undefined,
    args:process.platform==='darwin'?['--use-angle=metal']:[]});
  try {for(const file of process.argv.slice(2))await verify(browser,file)}
  finally {await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
