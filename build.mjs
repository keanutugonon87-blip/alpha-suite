// Bundles src/app into one hashed JS + CSS file and writes index.html from the template.
// Run: npm install && npm run build   (commit the output; GitHub Pages serves it as-is)
import { build } from 'esbuild';
import { readFileSync, writeFileSync, rmSync, readdirSync, mkdirSync } from 'node:fs';
import { createHash } from 'node:crypto';
mkdirSync('assets/build', { recursive: true });
for (const f of readdirSync('assets/build')) rmSync('assets/build/' + f);
const r = await build({
  entryPoints: { app: 'src/app/main.js' }, bundle: true, format: 'esm', minify: true, target: 'es2020',
  outdir: 'assets/build', entryNames: '[name].[hash]', chunkNames: 'chunk.[hash]', splitting: true, metafile: true, loader: { '.css': 'css' }, logLevel: 'error',
});
const outs = Object.keys(r.metafile.outputs).map(p => p.replace(/\\/g, '/'));
const js = Object.entries(r.metafile.outputs).find(([k, v]) => v.entryPoint === 'src/app/main.js')[0].replace(/\\/g, '/'), css = outs.find(p => p.endsWith('.css'));
const html = readFileSync('src/index.template.html', 'utf8').replace('%JS%', js).replace('%CSS%', css).replace('%VER%', new Date().toISOString().slice(0, 10) + ' · ' + (js.match(/app\.(\w+)\.js/)?.[1] || ''));
writeFileSync('index.html', html);
console.log('built', js, css);

// Service worker: app shell works offline; data calls always go to the network.
// Everything the landing page needs at start-up (the entry file plus the chunks it imports directly); officer screens load on demand and are cached when first used.
const closure = new Set(); const walk = f => { if (closure.has(f)) return; closure.add(f); for (const i of r.metafile.outputs[f]?.imports || []) if (i.kind === 'import-statement') walk(i.path); }; walk(js);
const shell = ['./', 'index.html', ...[...closure].map(f => f.replace(/^.*assets\//, 'assets/')), css.replace(/^.*assets\//, 'assets/'), 'assets/wolf-crest.png', 'assets/ship-bg.png', 'assets/icon-192.png', 'manifest.webmanifest'];
const art = createHash('md5'); for (const f of ['wolf-crest.png', 'icon-192.png', 'icon-512.png']) art.update(readFileSync('assets/' + f));   // a new logo must also refresh the offline copy
const ver = js.match(/app\.([A-Z0-9]+)\.js/)[1] + art.digest('hex').slice(0, 6).toUpperCase();
writeFileSync('sw.js', `const V='alpha-${ver}',SHELL=${JSON.stringify(shell)};
self.addEventListener('install',e=>{e.waitUntil(caches.open(V).then(c=>c.addAll(SHELL.map(u=>new Request(u,{cache:'reload'})))).then(()=>self.skipWaiting()))});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(n=>n!==V).map(n=>caches.delete(n)))).then(()=>self.clients.claim()))});
self.addEventListener('push',e=>{let d={};try{d=e.data.json()}catch(x){}const u=!!d.urgent;e.waitUntil(self.registration.showNotification(d.title||'SAILS ’28',{body:d.body||'',icon:'assets/icon-192.png',badge:'assets/favicon-32.png',vibrate:u?[300,120,300,120,500]:[200,100,200],tag:d.tag||(u?'sails-urgent':'sails'),renotify:true,requireInteraction:u,data:{url:d.url||'./'}}).then(()=>self.clients.matchAll({type:'window'})).then(l=>l.forEach(c=>c.postMessage({sails:'push',urgent:u,title:d.title||''}))))});
self.addEventListener('notificationclick',e=>{e.notification.close();e.waitUntil(clients.matchAll({type:'window',includeUncontrolled:true}).then(l=>{for(const c of l){if('focus' in c)return c.focus()}return clients.openWindow((e.notification.data&&e.notification.data.url)||'./')}))});
self.addEventListener('fetch',e=>{const r=e.request,u=new URL(r.url);
  if(r.method!=='GET'||u.origin!==location.origin)return;
  if(/\.(mp3|m4a|ogg|wav)$/i.test(u.pathname))return;   // music streams straight from the network (range requests, large file), never cached here
  if(r.mode==='navigate'){e.respondWith(fetch(r,{cache:'no-store'}).then(x=>{const c=x.clone();caches.open(V).then(h=>h.put('index.html',c));return x}).catch(()=>caches.match('index.html')));return}
  e.respondWith(caches.match(r).then(m=>m||fetch(r).then(x=>{if(x.ok){const c=x.clone();caches.open(V).then(h=>h.put(r,c))}return x})))});
`);
