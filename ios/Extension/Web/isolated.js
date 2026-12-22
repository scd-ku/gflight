// Isolated world. The page receives no scan list, peripheral UUID, or native session key.
(() => {
  'use strict';
  const host=location.protocol==="file:" && window.webkit?.messageHandlers?.flight;
  const transport = host ? msg=>host.postMessage(msg) : msg=>browser.runtime.sendMessage(msg);
  const allowed=()=>self===top && (host ? location.protocol==="file:" : /^https:\/\/scd-ku\.github\.io\/gflight\/(index\.html)?$/.test(location.href));
  if(!allowed()) return;
  let session=null, gesture=0;
  const nonce=()=>Array.from(crypto.getRandomValues(new Uint8Array(16)),v=>v.toString(16).padStart(2,'0')).join('');
  const reply=r=>document.dispatchEvent(new CustomEvent('gflight:reply',{detail:JSON.stringify(r)}));
  const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
  const active=s=>session===s && allowed() && !document.hidden;
  function close(s) {
    if (!s || session!==s) return;
    session=null;
    s.cancel?.();
    transport({op:'close',key:s.key}).catch(()=>{});
    reply({end:true});
  }
  async function native(s,op,args={}) {
    if(!active(s)) throw Error('前面の実験ページで操作してください。');
    const result=await transport({...args,op,key:s.key});
    if(!active(s) || !result || result.error)throw Error(result?.error||'接続終了');
    return result;
  }
  function select(s) {
    return new Promise((resolve,reject)=>{
      const root=document.createElement('div');
      const shadow=root.attachShadow({mode:'closed'});
      const add=(tag,parent,msg)=>{
        const el=document.createElement(tag);el.textContent=msg||'';parent.append(el);return el;
      };
      add('style',shadow,`
        dialog{font:16px/1.55 -apple-system,sans-serif;width:min(78vw,350px);max-height:78dvh;
          background:#fafbff;color:#19234d;border:0;border-radius:21px;padding:20px;overflow:auto}
        dialog::backdrop{background:#101536aa} h2{font-size:20px;margin:0}
        button{display:block;background:#233a88;color:white;font:inherit;padding:12px;
          border:none;border-radius:12px;width:100%;margin-top:10px}
        p{font-size:14px} label{display:flex;gap:8px;font-size:14px;margin:16px 0;color:#84251a}
        input{width:20px;height:20px;flex:none} button:last-child.cancel{background:#e8ecf8;color:#24316b}`);
      const dlg=add('dialog',shadow);
      add('h2',dlg,'GFlight BLE  ·  機体の選択');
      add('p',dlg,'計測専用が初期設定です。機体の名前と識別番号の末尾を確認し、接続する機体を選んでください。');
      const label=add('label',dlg);
      const controls=add('input',label);controls.type='checkbox';
      label.append('プロペラを外しました。今回のみモーターの動作試験を許可します。');
      const status=add('p',dlg,'Crazyflie を検索中…');
      const list=add('div',dlg);
      const cancel=add('button',dlg,'キャンセル');cancel.className='cancel';
      document.documentElement.append(root);
      let done=false;
      function finish(answer,error) {
        if(done)return;done=true; clearTimeout(limit);
        s.cancel=null;dlg.close();root.remove();
        if(answer)resolve(answer);else reject(error||Error('選択をキャンセルしました'));
      }
      s.cancel=()=>finish();
      const limit=setTimeout(()=>finish(null,Error('検索が終了しました。電源と Bluetooth の許可を確認してください。')),28000);
      cancel.onclick=s.cancel;
      dlg.oncancel=s.cancel;
      dlg.showModal();
      (async()=>{
        await native(s,'scan');
        const seen=new Set();
        while(!done && active(s)) {
          await wait(420);if(done)return;
          const {devices}=await native(s,'list');
          if(done)return;
          for(const item of devices) {
            if(seen.has(item.id))continue;
            seen.add(item.id);status.textContent='対象機体 '+seen.size+' 台';
            const b=add('button',list,item.name+'  ·  '+item.id.slice(-6));
            b.onclick=e=>{
              if(e.isTrusted && active(s)) finish({...item,control:controls.checked});
            };
          }
        }
      })().catch(e=>finish(null,e));
    });
  }
  async function poll(s) {
    try {
      while(active(s)) {
        const r=await native(s,'tick');
        if(r.events?.length) reply({events:r.events});
        await wait(32);
      }
    } catch(_) {} finally {close(s)}
  }
  // A real tap on the app's connect button is required. Only the isolated picker may select a device.
  window.addEventListener('click',e=>{
    if(e.isTrusted && ['connect','scanAll'].includes(e.target.closest?.('button')?.id)){
      gesture=performance.now()+450;
    }
  },true);
  document.addEventListener('gflight:call',async e=>{
    if(typeof e.detail!=='string'||e.detail.length>600)return;
    let m;try{m=JSON.parse(e.detail)}catch{return}
    let s=session;
    if(m?.op==='close')return close(s);
    if(!Number.isSafeInteger(m?.n))return;
    const n=m.n;
    try {
      if(m.op==='choose'){
        if(session||!gesture||performance.now()>gesture||document.hidden||!allowed())
          return reply({n,error:'接続ボタンを直接タップしてください。'});
        gesture=0;
        s=session={key:nonce(),stage:'choose'};
        s.device=await select(s);
        if(!active(s))throw Error('選択を中断しました');
        s.stage='selected';
        reply({n,name:s.device.name,alias:nonce(),control:s.device.control});
        setTimeout(()=>{if(s.stage==='selected')close(s)},3000);
      } else if(s?.stage==='selected' && m.op==='open'){
        s.stage='opening';
        const r=await native(s,'open',{id:s.device.id,control:s.device.control});
        s.stage='open';reply({n,channels:r.channels});void poll(s);
      } else if(s?.stage==='open' && ['watch','tx'].includes(m.op) && typeof m.uuid==='string'){
        if(m.op==='tx' && (!Array.isArray(m.bytes)||!m.bytes.length||m.bytes.length>20||
           m.bytes.some(v=>!Number.isInteger(v)||v<0||v>255)))throw Error('送信形式が不正です');
        const params=m.op==='tx'?{uuid:m.uuid,bytes:m.bytes,ack:m.ack===true}:{uuid:m.uuid};
        await native(s,m.op,params); reply({n});
      } else reply({n,error:'許可されていない操作です'});
    } catch(error) {reply({n,error:error.message});close(s)}
  });
  window.addEventListener('pagehide',()=>close(session));
  document.addEventListener('visibilitychange',()=>{if(document.hidden)close(session)});
  if(host) return;
  const script=document.createElement('script');
  script.src=browser.runtime.getURL('adapter.js');
  script.onload=()=>script.remove();
  document.documentElement.append(script);
})();
