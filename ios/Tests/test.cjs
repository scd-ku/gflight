// Usage: node Tests/test.cjs /path/to/gflight/index.html
// Local desktop Chromium simulation. No real Bluetooth access. Requires playwright.
const {chromium}=require('playwright'),fs=require('fs'),assert=require('node:assert/strict'),path=require('path');
const read=n=>fs.readFileSync(path.join(__dirname,'../Extension/Web/',n),'utf8');
const home='https://scd-ku.github.io/gflight/';
const vm=require('node:vm');
let listener; const sent=[];
vm.runInNewContext(read('background.js'), {browser:{runtime:{
  id:'extension',onMessage:{addListener(fn){listener=fn}},
  sendNativeMessage:async (app,m)=>{sent.push(m);return {ok:true}}
}}});
(async()=>{
 const message={key:'a'.repeat(32),op:'scan'},sender={id:'extension',url:home,frameId:0,tab:{id:72}};
 for(const change of [{frameId:1},{url:home+'other'},{url:'https://example.org/gflight/'},{id:'other'},{url:home+'?bad'}])
   assert((await listener(message,{...sender,...change})).error);
 assert((await listener({...message,op:'other'},sender)).error);
 assert.equal(sent.length,0);
 await listener(message,sender); assert.equal(sent.length,1);assert.equal(sent[0].owner,'72-'+message.key);
 console.log('PASS background rejects other origins, paths, frames, senders and unknown operations');
 const opts=process.env.CHROMIUM_BIN?{executablePath:process.env.CHROMIUM_BIN,args:['--no-sandbox','--disable-dev-shm-usage']}:{};
 const browser=await chromium.launch(opts);
 try{
  const page=await browser.newPage({viewport:{width:390,height:844},hasTouch:true,isMobile:true,userAgent:'Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 Version/18.2 Mobile/15E148 Safari/604.1'});
  const errors=[], requests=[];
  page.setDefaultTimeout(6000);
  page.on('pageerror',e=>errors.push(e.message));
  page.on('dialog',d=>d.dismiss());
  const html=fs.readFileSync(process.argv[2]);
  await page.route('**/*',r=>{
    const u=r.request().url();
    if(u===home||u===require('url').pathToFileURL(path.resolve(process.argv[2])).href)return r.fulfill({contentType:'text/html; charset=utf-8',body:html});
    if(u===home+'adapter.js')return r.fulfill({contentType:'application/javascript',body:read('adapter.js')});
    requests.push(u);return r.abort();
  });
  await page.addInitScript(()=>{
    Object.defineProperty(navigator,'bluetooth',{configurable:true,value:undefined});
    // Only expose the test picker's root to automation.
    const old=Element.prototype.attachShadow;
    Element.prototype.attachShadow=function(){return old.call(this,{mode:'open'})};
    const uuid=id=>'0000020'+id+'-1c7f-4f9e-947b-43b7c00a9a08';
    const device={name:'Crazyflie-test',id:'ABCDEF123456'};
    window.ops=[];window.mock=true;
    window.browser={runtime:{getURL:n=>location.href+n,sendMessage:async m=>{
      window.ops.push(m);
      if(m.op==='list')return {devices:[device]};
      if(m.op==='open')return {channels:[{uuid:uuid(2),write:true},{uuid:uuid(3),write:true},{uuid:uuid(4),notify:true}]};
      if(m.op==='tick' && window.note){window.note=false;return {events:[{uuid:uuid(4),bytes:[1,2,3]}]}}
      return {ok:true};
    }}};
  });
  await page.goto(home);
  assert(await page.locator('#connect').isDisabled());
  assert(await page.locator('#openGFlight').isVisible());
  await page.addScriptTag({content:read('isolated.js')});
  await page.waitForFunction(()=>navigator.bluetooth?.requestDevice!==undefined);
  assert.equal(await page.locator('a[href*="beacio"]').count(),0);
  await page.evaluate(async()=>{
    const options={optionalServices:['00000201-1c7f-4f9e-947b-43b7c00a9a08']};
    try{await navigator.bluetooth.requestDevice(options);throw Error('unexpected scan')}catch(e){if(!e.message.includes('タップ'))throw e}
  });
  assert.equal(await page.evaluate(()=>ops.length),0);
  await page.locator('#connect').tap();
  await page.getByRole('button',{name:/Crazyflie-test/}).tap();
  await page.waitForFunction(()=>ops.some(m=>m.op==='tx'));
  assert(await page.evaluate(()=>ops.find(m=>m.op==='open').control===false&&ops.some(m=>m.op==='watch')));
  assert.equal(await page.locator('#experimentMode').inputValue(),'observe');
  assert(await page.locator('#openGFlight').isHidden());
  console.log('PASS v3.43: no automatic scan, real tap, chooser, default monitor, watch, TX');
  await page.evaluate(()=>window.dispatchEvent(new Event('pagehide')));
  await page.waitForFunction(()=>ops.some(m=>m.op==='close'));
  console.log('PASS pagehide closes the mock transport');
  await page.goto(home);
  assert(await page.locator('#connect').isDisabled());
  assert(await page.locator('#openGFlight').isVisible());
  await page.addScriptTag({content:read('isolated.js')});
  await page.waitForFunction(()=>navigator.bluetooth?.requestDevice!==undefined);
  await page.evaluate(()=>{
    const original=navigator.bluetooth.requestDevice;
    const button=document.getElementById('connect');
    const uuid=id=>'0000020'+id+'-1c7f-4f9e-947b-43b7c00a9a08';
    button.addEventListener('click',async e=>{
      e.stopImmediatePropagation();
      const d=await original({optionalServices:[uuid(1)]});
      const server=await d.gatt.connect();
      const service=await server.getPrimaryService(uuid(1));
      const channel=await service.getCharacteristic(uuid(4));
      channel.addEventListener('characteristicvaluechanged',()=>{
        window.received=Array.from(new Uint8Array(channel.value.buffer));d.gatt.disconnect();
      });
      await channel.startNotifications();window.note=true;
    },true);
  });
  await page.locator('#connect').tap();
  await page.getByRole('checkbox',{name:/プロペラを外しました/}).check();
  await page.getByRole('button',{name:/Crazyflie-test/}).tap();
  await page.waitForFunction(()=>window.received);
  assert.deepEqual(await page.evaluate(()=>received),[1,2,3]);
  assert(await page.evaluate(()=>ops.find(m=>m.op==='open').control===true&&ops.some(m=>m.op==='close')));
  // iPadOS Chrome and desktop Chrome, including a user-installed third-party adapter on iOS.
  for(const [ios,ua] of [[true,'Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 CriOS/142.0 Mobile/15E148 Safari/604.1'],[false,'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/142.0 Safari/537.36']]){
    const tab=await browser.newPage({userAgent:ua,viewport:{width:ios?768:1440,height:1024},hasTouch:ios});
    tab.on('pageerror',err=>errors.push(err.message));
    await tab.route(home,r=>r.fulfill({contentType:'text/html; charset=utf-8',body:html}));
    await tab.addInitScript(()=>Object.defineProperty(navigator,'bluetooth',{value:{requestDevice:async opts=>{
      window.picker=opts;throw new DOMException('cancel','NotFoundError');
    }}}));
    await tab.goto(home);
    assert.equal(await tab.locator('#connect').isDisabled(),ios);
    assert.equal(await tab.locator('#openGFlight').isVisible(),ios);
    if(ios){
      assert.match(await tab.locator('#scanStatus').textContent(),/Chrome/);
      assert.equal(await tab.locator('#openGFlight').getAttribute('href'),'scdkugflightble://lab');
      await tab.evaluate(()=>document.getElementById('openGFlight').addEventListener('click',e=>e.preventDefault()));
      await tab.locator('#openGFlight').tap();
      assert(await tab.locator('#iosGuide').isVisible());
      assert(!await tab.evaluate(()=>window.picker));
    }else{
      await tab.locator('#connect').click();
      assert(await tab.evaluate(()=>window.picker.filters[0].namePrefix==='Crazyflie'));
    }
    await tab.close();
  }
  console.log('PASS iOS Chrome handoff, blocked foreign adapter, desktop Chrome direct picker');
  await page.goto(require('url').pathToFileURL(path.resolve(process.argv[2])).href);
  await page.evaluate(()=>{
    window.webkit={messageHandlers:{flight:{postMessage:window.browser.runtime.sendMessage}}};
    delete window.browser;
  });
  await page.addScriptTag({content:read('isolated.js')});
  await page.addScriptTag({content:'(()=>{const gflightBundledPage=true;\n'+read('adapter.js')+'\n})();'});
  assert.equal(await page.evaluate(()=>navigator.bluetooth.gflightMode),'app');
  assert(await page.locator('#openGFlight').isHidden());
  assert.equal(await page.evaluate(()=>ops.length),0);
  await page.locator('#connect').tap();
  await page.getByRole('button',{name:/Crazyflie-test/}).tap();
  await page.waitForFunction(()=>ops.some(m=>m.op==='tx'));
  assert.equal(await page.locator('#experimentMode').inputValue(),'observe');
  console.log('PASS bundled local app adapter with mock WebKit handler, no automatic scan');
  assert.deepEqual(errors,[]);assert.deepEqual(requests,[]);
  console.log('PASS consent, bytes delivered via DataView, disconnect, no other requests');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
