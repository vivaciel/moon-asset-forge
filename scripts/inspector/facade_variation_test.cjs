// node scripts/inspector/facade_variation_test.cjs [three-0.174.0.tgz]
// Same offline Chrome and playwright-core setup as real_probe.cjs.
const assert=require('node:assert/strict');
const {execFileSync}=require('node:child_process');
const {readFileSync}=require('node:fs');
const {join}=require('node:path');
const {chromium}=require('playwright-core');

const archive=process.argv[2]||process.env.FORGE_THREE||'out/review/three-0.174.0.tgz';
const [core,renderer]=JSON.parse(execFileSync('python3',['-B','-c',
  'import json,sys; sys.path.insert(0,sys.argv[1]); import preview_pack as p; print(json.dumps(p.program(p.Path(sys.argv[2]))[:2]))',
  __dirname,archive],{maxBuffer:4*1024*1024}));
const coatings=['pbr.mjs','pbr_finish.mjs'].map(f=>readFileSync(join(__dirname,f),'utf8')).join('\n');

(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROME,
    args:process.platform==='darwin'?['--use-angle=metal']:[]});
  try{
    const failures=[],page=await browser.newPage({offline:true});
    page.on('pageerror',e=>failures.push(e.message));
    page.on('console',m=>{if(m.type()==='error'||/CONTEXT_LOST|GL_INVALID/.test(m.text()))failures.push(m.text())});
    await page.evaluate(async({core,renderer,coatings})=>{
      const url=s=>URL.createObjectURL(new Blob([s],{type:'text/javascript'}));
      const T=await import(url(renderer.replaceAll('./three.core.min.js',url(core))));
      const {forgeCoatings}=await import(url(coatings+'\nexport {forgeCoatings};'));
      const gl=new T.WebGLRenderer(),context=gl.getContext();
      gl.setSize(480,270);
      const scene=new T.Scene(),camera=new T.OrthographicCamera(-24,24,13.5,-13.5,.1,100);
      camera.position.z=30;
      const time={value:0},density={value:0},variation={value:0};
      const paint=forgeCoatings(T,gl,time,density,variation);
      const legacy=forgeCoatings(T,gl,time,density);
      const sun=new T.DirectionalLight(0xffffff,1);
      sun.position.set(2,8,4);
      scene.add(sun);
      const source=new T.MeshStandardMaterial();
      const row=new T.InstancedMesh(new T.PlaneGeometry(14,26),source,3);
      for(let i=0;i<3;i++)row.setMatrixAt(i,new T.Matrix4().makeTranslation((i-1)*15,0,0));
      scene.add(row);
      const pixels=new Uint8Array(480*270*4);
      function render(value,period=0,lights=0){
        variation.value=value;time.value=period;density.value=lights;
        sun.intensity=period===2?0:1;
        gl.render(scene,camera);
        if(gl.info.render.calls!==1||gl.info.render.triangles!==6)throw Error('batch changed');
        context.readPixels(0,0,480,270,context.RGBA,context.UNSIGNED_BYTE,pixels);
        let bright=0;
        for(let i=0;i<pixels.length;i+=4)if(pixels[i+1]>105)bright++;
        return {image:gl.domElement.toDataURL(),bright};
      }
      for(const name of ['curtainWall','apartments','glass']){
        const expect=(ok,msg)=>{if(!ok)throw Error(name+': '+msg)};
        const wear=name==='apartments'?{age:.46,spots:.23}:.54;
        row.material=legacy(source,name,wear).material;
        const old=render(0);
        row.material=paint(source,name,wear).material;
        const base=render(0),textures=gl.info.memory.textures,programs=gl.info.programs.length;
        expect(base.image===old.image,'four-argument fallback');
        const live=render(.5),high=render(1);
        if(name==='glass'){
          expect(base.image===high.image,'unrelated finish');
          continue;
        }
        expect(new Set([base.image,live.image,high.image]).size===3,'live variation');
        expect(render(1,0,1).image===high.image,'day windows lit');
        const off=render(1,2),some=render(1,2,.32),full=render(1,2,1);
        expect(off.bright===0&&some.bright>0&&full.bright>some.bright,'night density');
        expect(render(1,2).image===off.image&&render(0).image===base.image,'reset');
        expect(gl.info.memory.textures===textures&&gl.info.programs.length===programs,'GPU resources changed');
      }
    },{core,renderer,coatings});
    assert.deepEqual(failures,[]);
    console.log('OK  facade defaults, live variation, density, rollback, one batch, stable GPU resources');
  }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
