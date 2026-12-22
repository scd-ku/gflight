// A deliberately small Web Bluetooth adapter for GRAVITY FLIGHT v3.43.
(() => {
  'use strict';
  const local = location.protocol === 'file:' && typeof gflightBundledPage !== 'undefined' && gflightBundledPage === true;
  if (self !== top || (!local && !/^https:\/\/scd-ku\.github\.io\/gflight\/(index\.html)?$/.test(location.href))) return;
  if (navigator.bluetooth) return;
  const service='00000201-1c7f-4f9e-947b-43b7c00a9a08';
  const queue=new Map();
  let serial=0, current;
  const post=data=>document.dispatchEvent(new CustomEvent('gflight:call',{detail:JSON.stringify(data)}));
  function call(op,args={}) {
    return new Promise((resolve,reject)=>{
      const n=++serial;
      const t=setTimeout(()=>{
        queue.delete(n); reject(Error('GFlight BLE 応答なし'));
        if (current) drop(current);
        post({op:'close'});
      }, op==='choose'?33000:op==='open'?13000:2500);
      queue.set(n,r=>{clearTimeout(t);r.error?reject(Error(r.error)):resolve(r)});
      post({n,op,...args});
    });
  }
  function drop(device) {
    if (current!==device) return;
    current=null;
    device.gatt.connected=false;
    for(const cb of queue.values()) cb({error:'接続終了'});
    queue.clear();
    device.dispatchEvent(new Event('gattserverdisconnected'));
  }
  document.addEventListener('gflight:reply',e=>{
    if(typeof e.detail!=='string')return;
    const r=JSON.parse(e.detail);
    if(r.n) {const callback=queue.get(r.n);queue.delete(r.n);callback?.(r);return}
    if(!current)return;
    if(r.end) return drop(current);
    for(const item of r.events||[]) {
      const c=current.channels.get(item.uuid);
      if(!c)continue;
      c.value=new DataView(Uint8Array.from(item.bytes).buffer);
      c.dispatchEvent(new Event('characteristicvaluechanged'));
      if(!current)break;
    }
  });
  async function requestDevice(options) {
    if (!options?.optionalServices?.includes(service) || current || document.hidden)
      throw Error('Crazyflie 専用です。先に切断してください。');
    const chosen=await call('choose');
    const d=current=new EventTarget();
    d.gflightControl=chosen.control===true;d.name=chosen.name; d.id=chosen.alias; d.channels=new Map();
    function check(){if(d!==current||!d.gatt.connected)throw Error('切断済み')}
    d.gatt={connected:false,
      disconnect(){if(current===d){post({op:'close'});drop(d)}},
      async connect(){
        if(current!==d || this.connected)throw Error('機体を選択し直してください');
        try{
          const {channels}=await call('open');
          if(current!==d)throw Error('切断済み');
          for(const properties of channels) {
            const uuid=properties.uuid;
            const ch=Object.assign(new EventTarget(),{uuid,properties,
              async startNotifications(){check();await call('watch',{uuid});return this},
              async writeValueWithResponse(v){check();await call('tx',{uuid,bytes:Array.from(v),ack:true})},
              async writeValueWithoutResponse(v){check();await call('tx',{uuid,bytes:Array.from(v),ack:false})}
            });
            d.channels.set(uuid,ch);
          }
          this.connected=true; return this;
        } catch(e){this.disconnect();throw e}
      },
      async getPrimaryService(uuid){
        check();if(uuid!==service)throw Error('対象外のサービス');
        return {async getCharacteristic(id){
          check(); if(!d.channels.has(id))throw Error('特性なし');
          return d.channels.get(id);
        }};
      }
    };
    return d;
  }
  Object.defineProperty(navigator,'bluetooth',{value:Object.freeze({
    requestDevice, gflightVersion:'0.2.0', gflightMode:local?'app':'safari'
  })});
  document.getElementById('iosCheck')?.click();
})();
