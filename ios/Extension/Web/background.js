// This context is the only route to the native handler.
browser.runtime.onMessage.addListener((m, sender) => {
  if (sender.id !== browser.runtime.id || sender.frameId !== 0 ||
      !Number.isInteger(sender.tab?.id) || sender.tab.id < 0 ||
      !/^https:\/\/scd-ku\.github\.io\/gflight\/(index\.html)?$/.test(sender.url) ||
      !/^[a-f0-9]{32}$/.test(m?.key) ||
      !['scan','list','open','watch','tx','tick','close'].includes(m?.op)) {
    return Promise.resolve({error:'このページからは接続できません。'});
  }
  return browser.runtime.sendNativeMessage('jp.scdku.gflightble',
    {...m, owner: String(sender.tab.id) + '-' + m.key});
});
