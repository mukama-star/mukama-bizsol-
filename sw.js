const CACHE='mukama-bizsol-online-v16';
const FILES=['./','./index.html','./manifest.webmanifest','./icon.svg','./icons/icon-192.png','./icons/icon-512.png','./icons/apple-touch-icon.png','./config.js','https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/dist/umd/supabase.min.js'];
// Install: always fetch fresh copies, never from the browser's HTTP cache
self.addEventListener('install',e=>{e.waitUntil(caches.open(CACHE).then(c=>Promise.all(FILES.map(u=>fetch(new Request(u,{cache:'reload'})).then(r=>{if(!r.ok)throw new Error(u);return c.put(u,r)})))));self.skipWaiting()});
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==CACHE).map(x=>caches.delete(x)))).then(()=>self.clients.claim())));
// App files: network first (so updates arrive), cached copy if offline or slower than 5 seconds
const nf=u=>new Promise((ok,no)=>{const t=setTimeout(()=>no(new Error('slow')),5000);fetch(u,{cache:'no-cache'}).then(x=>{clearTimeout(t);ok(x)},er=>{clearTimeout(t);no(er)})});
self.addEventListener('fetch',e=>{const r=e.request;if(r.method!=='GET')return;const u=new URL(r.url);
if(u.origin===location.origin){e.respondWith(nf(r.url).then(res=>{if(res.ok){const c=res.clone();caches.open(CACHE).then(k=>k.put(r.mode==='navigate'?'./':r,c))}return res}).catch(()=>caches.match(r,{ignoreSearch:true}).then(m=>m||caches.match('./'))))}
else if(u.hostname==='cdn.jsdelivr.net'){e.respondWith(caches.match(r).then(c=>c||fetch(r)))}});
