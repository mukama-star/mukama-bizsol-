const CACHE='mukama-bizsol-online-v20';
const FILES=['./','./index.html','./manifest.webmanifest','./icon.svg','./icons/icon-192.png','./icons/icon-512.png','./icons/apple-touch-icon.png','./config.js','https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/dist/umd/supabase.min.js'];
// Install: always fetch fresh copies, never from the browser's HTTP cache
self.addEventListener('install',e=>{e.waitUntil(caches.open(CACHE).then(c=>Promise.all(FILES.map(u=>fetch(new Request(u,{cache:'reload'})).then(r=>{if(!r.ok)throw new Error(u);return c.put(u,r)})))));self.skipWaiting()});
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==CACHE).map(x=>caches.delete(x)))).then(()=>self.clients.claim())));
// App files: open instantly from the saved copy and refresh it quietly in the background
self.addEventListener('fetch',e=>{const r=e.request;if(r.method!=='GET')return;const u=new URL(r.url);
if(u.origin===location.origin){const key=r.mode==='navigate'?'./':r;e.respondWith(caches.open(CACHE).then(async c=>{const hit=await c.match(key,{ignoreSearch:true});const net=fetch(r.mode==='navigate'?r.url:r,{cache:'no-cache'}).then(res=>{if(res.ok)c.put(key,res.clone());return res}).catch(()=>null);e.waitUntil(net);return hit||(await net)||(await c.match('./'))||Response.error()}))}
else if(u.hostname==='cdn.jsdelivr.net'){e.respondWith(caches.match(r).then(c=>c||fetch(r)))}});
