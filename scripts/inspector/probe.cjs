// Optional Chromium smoke test. Set CHROME if Playwright has no bundled browser.
const { chromium } = require('playwright');
const { pathToFileURL } = require('node:url');
const { resolve } = require('node:path');
const assert = require('node:assert/strict');
async function verify(){
  const browser = await chromium.launch({
    executablePath: process.env.CHROME || undefined,
    args: process.platform === 'darwin' ? ['--use-angle=metal'] : []
  });
  try {
    const page = await browser.newPage({viewport:{width:1360,height:810}});
    const errors=[];
    page.on('pageerror',err=>errors.push(err.message));
    page.on('console',msg=>{ if(msg.type()==='error')errors.push(msg.text()); });
    await page.goto(pathToFileURL(resolve(process.argv[2])).href);
    await page.waitForFunction(()=>!!window.inspectPack);
    await page.locator('nav button').nth(2).click();
    await page.mouse.click(680,405);
    assert(await page.locator('#item').textContent());
    // Capture the template without writing to the user's system clipboard.
    await page.evaluate(()=>{
      const writeText=async text=>{window.copied=JSON.parse(text)};
      Object.defineProperty(navigator,'clipboard',{value:{writeText}});
    });
    await page.locator('#copy').click();
    assert.match(await page.locator('#copy').textContent(),/已复制|params/);
    const pick=await page.locator('#item').textContent();
    const template=await page.evaluate(()=>window.copied);
    assert.ok(pick.endsWith('/'+template.id) && template.asset);
    assert.deepEqual(template.params,{});
    await page.locator('nav button').nth(3).click();
    const stats=await page.evaluate(async()=>{
      const {orbit,camera,draw,stats}=window.inspectPack;
      const start=camera.position.clone().sub(orbit.target);
      let last=0;
      const times=[];
      for(let i=-20;i<180;i++){
        const t=await new Promise(r=>requestAnimationFrame(r));
        camera.position.copy(start).applyAxisAngle({x:0,y:1,z:0},Math.sin(i*.025)*.35).add(orbit.target);
        camera.lookAt(orbit.target);
        draw();
        if(i>=0)times.push(t-last);
        last=t;
      }
      times.sort((a,b)=>a-b);
      return {...stats(),p50:times[90],p95:times[170],fps:180000/times.reduce((a,v)=>a+v)};
    });
    assert.equal(stats.missing,0);
    assert.ok(stats.instances>0 && stats.calls<stats.instances);
    assert.deepEqual(errors,[]);
    console.log(browser.version(),pick,stats);
  } finally {
    await browser.close();
  }
}
verify().catch(error=>{ console.error(error); process.exitCode=1; });
