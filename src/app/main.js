import './styles.css';
import { applyDisplay } from './display.js';
applyDisplay();
import { sb, esc } from './core.js';
import { getLang } from './i18n.js';
import { renderPublic } from './views/public.js';
import { renderReceipt } from './views/receipt.js';

const root = document.getElementById('root');
let stop = null;
/* The loading screen (#boot in index.html) stays until the first screen is ready and its intro has played (at least 1.2 s), then fades out. After 8 s it goes anyway, so a slow connection is never trapped behind it. */
const boot = document.getElementById('boot'), bootAt = performance.now();
let bootGone = false;
function hideBoot() {
  if (bootGone || !boot) return; bootGone = true;
  setTimeout(() => { boot.classList.add('out'); setTimeout(() => { boot.remove(); document.getElementById('bootcss')?.remove(); }, 600); }, Math.max(0, 1200 - (performance.now() - bootAt)));
}
setTimeout(hideBoot, 8000);
const bootNote = (en, ceb) => { const n = document.getElementById('bootnote'); if (n && !bootGone && !n.textContent) n.textContent = getLang() === 'ceb' ? ceb : en; };
setTimeout(() => bootNote('Still loading… check your connection', 'Nag-load pa… susiha ang imong koneksyon'), 4000);

async function route() {
  stop && stop(); stop = null;
  window.__sailsHelp = null;   // the staff screen sets this once it knows the officer's role (used by the Help Desk)
  const h = location.hash.replace(/^#\/?/, '');
  if (/^(access_token|error|type=)/.test(h)) return;          // Supabase auth redirect; auth listener handles it
  const [a, b] = h.split('/');
  try {
    if (a === 'receipt' && b) stop = await renderReceipt(root, { code: b });
    else if (a === 'legacy' && b) stop = await renderReceipt(root, { legacy: b });
    else if (a === 'welcome') { const w = await import('./views/welcome.js'); w.renderWelcome(root, () => { location.hash = '#/'; }, { guest: true }); stop = () => {}; }   // lets an officer preview the student welcome
    else if (a === 'about') { const g = await import('./views/gateway.js'); g.renderGateway(root, () => { location.hash = '#/'; }); stop = () => {}; }   // the gateway page, reachable from the link under the sign-in
    else if (a === 'staff') stop = await (await import('./views/staff.js')).renderStaff(root, b);
    else stop = await renderPublic(root);
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="auth"><div class="card"><b>Something went wrong.</b><p class="muted">${esc(e.message)}</p><button class="btn" onclick="location.reload()">Reload</button></div></div>`;
  }
}
window.addEventListener('hashchange', route);
sb.auth.onAuthStateChange(ev => {
  if (ev === 'PASSWORD_RECOVERY') { history.replaceState(null, '', '#/staff'); import('./views/staff.js').then(m => m.showRecovery(root)); }
  if (ev === 'SIGNED_OUT') route();
});
route().finally(hideBoot);
import('./helpdesk.js').then(m => m.mountHelpDesk()).catch(() => {});

if ('serviceWorker' in navigator && location.protocol === 'https:') {
  const hadController = !!navigator.serviceWorker.controller;   // a first visit has none, so no "update" notice then
  navigator.serviceWorker.addEventListener('controllerchange', () => {
    if (!hadController || document.getElementById('upd')) return;
    const b = document.createElement('div'); b.id = 'upd'; b.className = 'updbar'; b.setAttribute('role', 'status');
    b.innerHTML = '<span>A new version of SAILS ’28 is ready.</span><button class="btn gold sm">Refresh</button>';
    b.querySelector('button').onclick = () => location.reload(); document.body.appendChild(b);
  });
  // An app left open for days never reloads by itself, so ask the browser to look for a new version when it comes back to the front and every 20 minutes
  addEventListener('load', () => navigator.serviceWorker.register('sw.js').then(reg => {
    reg.addEventListener('updatefound', () => bootNote('Updating SAILS ’28…', 'Nag-update sa SAILS ’28…'));
    const look = () => reg.update().catch(() => {});
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') look(); });
    setInterval(look, 20 * 60 * 1000);
  }).catch(() => {}));
}
import('./music.js').then(mu => mu.mountMusic(document.body)).catch(() => {});   // theme music button on every screen (welcome, student page, officer desk); shown only when assets/theme.mp3 exists
