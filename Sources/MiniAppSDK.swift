import Foundation

/// The mini-app SDK (identical to the Android and website one): the bot's HTML talks to the app through `HCBridge.post`.
enum MiniAppSDK {
    static let sdk = #"""
(function(){var P={},n=0,H={},INIT=window.__HC_INIT||{};
function call(m,d){return new Promise(function(ok,no){var i=++n;P[i]=[ok,no];HCBridge.post(JSON.stringify({i:i,m:m,d:d===undefined?null:d}))})}
window.__hcReply=function(i,d,err){var p=P[i];if(p){delete P[i];err?p[1](new Error(err)):p[0](d)}};
window.__hcEvent=function(ev,d){(H[ev]||[]).forEach(function(f){try{f(d)}catch(e){}})};
function on(ev,f){(H[ev]=H[ev]||[]).push(f)}
var mb={_cb:null,setText:function(t){call('main',{text:String(t)});return mb},show:function(){call('main',{show:true});return mb},hide:function(){call('main',{show:false});return mb},setLoading:function(v){call('main',{loading:!!v});return mb},onClick:function(f){mb._cb=f;return mb}};
on('main',function(){mb._cb&&mb._cb()});
window.hitchat={version:1,user:INIT.user,bot:INIT.bot,theme:INIT.theme,ready:function(f){f&&setTimeout(f,0)},
sendData:function(d,o){return call('send',{data:typeof d==='string'?d:JSON.stringify(d),close:!!(o&&o.close)})},
close:function(){call('close')},expand:function(){},setTitle:function(t){call('title',String(t))},
store:{get:function(){return call('storeGet')},set:function(o){return call('storeSet',o)}},
alert:function(t){return call('alert',String(t))},confirm:function(t){return call('confirm',String(t))},
openLink:function(u){call('link',String(u))},haptic:function(){call('haptic')},mainButton:mb,onTheme:function(f){on('theme',f)}};})();
"""#

    static let baseCSS = #"""
*{box-sizing:border-box}html,body{margin:0}body{font:16px/1.45 system-ui,Roboto,sans-serif;background:var(--hc-bg);color:var(--hc-text);padding:16px;min-height:100vh}
h1,h2,h3{margin:0 0 10px;font-weight:600}h1{font-size:24px}h2{font-size:20px}
button,.btn{font:inherit;border:0;border-radius:22px;padding:11px 20px;background:var(--hc-accent);color:var(--hc-on-accent);cursor:pointer;font-weight:600}
button.sec,.btn.sec{background:var(--hc-accent-container);color:var(--hc-on-accent-container)}button:active{transform:scale(.97)}button:disabled{opacity:.5}
input,textarea,select{font:inherit;width:100%;padding:12px 14px;border-radius:14px;border:1px solid var(--hc-line);background:var(--hc-card);color:var(--hc-text);outline:none}
.card{background:var(--hc-card);border-radius:20px;padding:14px 16px;margin:0 0 10px}.row{display:flex;gap:8px;align-items:center}.big{font-size:56px;font-weight:700;text-align:center;margin:18px 0}.muted{color:var(--hc-muted)}.grow{flex:1}
"""#

    static let csp = #"default-src 'none'; script-src 'unsafe-inline' https://cdnjs.cloudflare.com https://cdn.jsdelivr.net https://unpkg.com; style-src 'unsafe-inline' https:; img-src https: data: blob:; font-src https: data:; media-src https: data: blob:; connect-src 'none'; frame-src 'none'; form-action 'none'"#
}
