// 可选端到端检查。只点页面、读导出的文件和拍屏，不向页面注入相机或模型。
const { chromium } = require('playwright');
const { pathToFileURL } = require('node:url');
const { resolve } = require('node:path');
const { mkdirSync, readFileSync } = require('node:fs');
const assert = require('node:assert/strict');

async function probe(file, folder) {
  const browser = await chromium.launch({
    executablePath:process.env.CHROME || undefined,
    args:process.platform==='darwin' ? ['--use-angle=metal'] : []
  });
  try {
    mkdirSync(folder,{recursive:true});
    let page = await browser.newPage({viewport:{width:1400,height:825},offline:true});
    page.setDefaultTimeout(9000);
    const errors = [];
    page.on('pageerror',e => errors.push(e.message));
    page.on('console',m => { if (m.type()==='error') errors.push(m.text()); });
    page.on('request',r => { if (/^https?:/.test(r.url())) errors.push(r.url()); });
    const $ = q => page.locator(q);
    const selected = () => $('#steps [aria-pressed=true]').textContent();
    const photo = async name => {
      await page.waitForTimeout(260);
      await page.screenshot({path:resolve(folder,name+'.png')});
    };
    async function save(name) {
      const pending = page.waitForEvent('download');
      await $('#export').click();
      const path = resolve(folder,name+'.json');
      await (await pending).saveAs(path);
      return JSON.parse(readFileSync(path,'utf8'));
    }
    async function point(x,y) {
      await page.mouse.click(x,y);
      await $('#pick').waitFor();
      assert(await $('#where').textContent());
    }
    await page.goto(pathToFileURL(resolve(file)).href);
    await $('#loading').waitFor({state:'hidden'});
    const steps = $('#steps button');
    const last = await steps.count()-1;
    assert(last>=1);
    const latest = await steps.nth(last).textContent();
    assert.equal(await selected(),latest);
    await photo('overview');
    await page.keyboard.press('ArrowLeft');
    assert.equal(await selected(),await steps.nth(last-1).textContent());
    await page.keyboard.press('ArrowRight');
    assert.equal(await selected(),latest);
    await page.keyboard.press('h');
    assert(!await $('#steps').isVisible());
    await page.keyboard.press('Escape');
    assert(await $('#steps').isVisible());
    await $('#compare').hover();
    await page.mouse.down();
    assert.equal(await selected(),await steps.nth(last-1).textContent());
    await page.mouse.up();
    assert.equal(await selected(),latest);
    await $('#views button').nth(1).click();
    await photo('street');
    await steps.nth(last-1).click();
    await photo('previous');
    await point(700,412);
    await $('#like').click();
    await steps.nth(last).click();
    await point(700,412);
    await $('#keep').click();
    await $('#text').fill('从这里能望见远方。');
    await $('#note button').click();
    await photo('picked');
    await $('#views button').last().click();
    await steps.nth(last-1).click();
    await photo('plan');
    await point(865,575);
    await photo('site');
    await $('#build').click();
    await $('#text').fill('在这里建一家咖啡店');
    await page.keyboard.press('Enter');
    assert.equal(await $('#total').textContent(),'4');
    await $('#pick .undo').click();
    assert.equal(await $('#total').textContent(),'3');
    await $('#text').fill('在这里建一家咖啡店');
    await $('#submit-note').click();
    await steps.nth(last).click();
    await $('#book').click();
    const data = await save('example-notes');
    assert.equal(data.format,1);
    assert.deepEqual(data.notes.map(n=>n.intent),['like','keep','comment','build']);
    assert.notEqual(data.notes[0].stage,data.notes[1].stage);
    assert.deepEqual(data.notes[0].camera,data.notes[1].camera);
    assert.equal(data.stage,data.notes[1].stage);
    assert.equal(data.notes[3].text,'在这里建一家咖啡店');
    assert(data.notes[3].point[1]<2,'请核对俯视图下实际命中的地面');
    for (const n of data.notes) {
      assert.match(n.revision,/^[a-f0-9]{64}$/);
      assert(n.id && n.point.length===3 && n.point.every(Number.isFinite));
    }
    await $('#list article button:last-child').first().click();
    assert.equal(await $('#total').textContent(),'3');
    const bad = structuredClone(data);
    bad.notes[0].revision='0'.repeat(64);
    await $('#file').setInputFiles({name:'err.json',mimeType:'application/json',buffer:Buffer.from(JSON.stringify(bad))});
    await $('#notice').filter({hasText:'导入失败'}).waitFor();
    assert.equal(await $('#total').textContent(),'3');
    await $('#file').setInputFiles(resolve(folder,'example-notes.json'));
    await $('#notice').filter({hasText:'已恢复'}).waitFor();
    assert.deepEqual(await save('roundtrip'),data);
    await $('#list article button:first-child').last().click();
    assert.equal(await selected(),await steps.nth(last-1).textContent());
    // 模拟上次只看过上一稿。仅改一次性浏览器的回访记录。
    await page.evaluate(({project,first}) => {
      localStorage.setItem('forge.journey.v1/seen/'+project,first);
    },{project:data.project,first:data.notes[0].stage});
    await page.reload();
    await $('#loading').waitFor({state:'hidden'});
    assert.equal(await selected(),latest);
    assert.equal(await $('#total').textContent(),'4');
    await $('#compare').filter({hasText:'按住看上次'}).waitFor();
    await $('#compare').hover();
    await page.mouse.down();
    assert.equal(await selected(),await steps.nth(last-1).textContent());
    await page.mouse.up();
    await $('#walk').click();
    await page.keyboard.down('w');
    await page.waitForTimeout(300);
    await page.keyboard.up('w');
    await point(700,412);
    await $('#text').fill('向前走了一步');
    await $('#note button').click();
    await $('#book').click();
    const walk = await save('walk');
    const origin = data.notes[1].camera.eye;
    const moved = walk.notes.at(-1).camera.eye;
    assert.equal(moved[1],Math.min(...data.notes.map(n=>n.camera.eye[1])));
    assert.notDeepEqual(moved,origin);
    await page.keyboard.press('Escape');
    await $('#notice').waitFor({state:'hidden'});
    for (const [index,title] of [[2,'close'],[3,'harbor']]) {
      if (index >= await $('#views button').count()-1) break;
      await $('#views button').nth(index).click();
      await photo(title);
    }
    await page.close();
    page = await browser.newPage({viewport:{width:390,height:844},offline:true,
      isMobile:true,hasTouch:true,deviceScaleFactor:2});
    page.on('pageerror',e => errors.push(e.message));
    page.on('console',m => { if (m.type()==='error') errors.push(m.text()); });
    await page.goto(pathToFileURL(resolve(file)).href);
    await $('#loading').waitFor({state:'hidden'});
    await photo('mobile');
    await page.touchscreen.tap(195,422);
    await $('#pick').waitFor();
    await photo('mobile-pick');
    for (const query of ['#like','#keep','#build','#text']) {
      const box = await $(query).boundingBox();
      assert(box && box.x>=0 && box.x+box.width<=390 && box.y>=0 && box.y+box.height<=844);
    }
    assert.deepEqual(errors,[]);
    console.log(browser.version(),data.project,last+1,'稿',data.notes.map(n=>n.id),'已核对同机位、漫游、手记往返与窄屏');
  } finally { await browser.close(); }
}
probe(process.argv[2],process.argv[3]).catch(e => { console.error(e);process.exitCode=1; });
