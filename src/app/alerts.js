/* Officer alerts: one place to turn alerts on, send yourself a test, and feel a buzz when something new arrives.
   Phones: Android buzzes for pushes and in-app news. iPhone ignores web vibration, but still shows the banner and plays the sound once the app is added to the Home Screen. */
import { sb, esc, modal, toast } from './core.js';
import { pushState, enablePush, disablePush } from './push.js';

const rd = k => { try { return localStorage.getItem(k); } catch { return null; } };
const wr = (k, v) => { try { localStorage.setItem(k, v); } catch { /* ignore */ } };
const ios = () => /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);

export const buzzOn = () => rd('alpha-buzz') !== '0';
export function buzz(urgent = false) {
  if (!buzzOn()) return false;
  try { return !!(navigator.vibrate && navigator.vibrate(urgent ? [300, 120, 300, 120, 500] : [200, 100, 200])); } catch { return false; }
}

const STATE_TEXT = {
  on: ['Alerts are on', 'You will get a buzz and a message when a directive, report, request or decision needs you.'],
  off: ['Alerts are off', 'Turn them on so your phone buzzes the moment something needs you.'],
  denied: ['Alerts are blocked', 'This browser blocked them. Open the site settings for this page, allow Notifications, then come back.'],
  'ios-install': ['Add the app to your Home Screen first', 'On iPhone: tap Share, then “Add to Home Screen”, open SAILS ’28 from the icon, and turn alerts on there.'],
  unsupported: ['This browser cannot send alerts', 'Use Chrome on Android, or Safari with the app added to the Home Screen on iPhone.'],
};

export async function openAlerts() {
  let st = await pushState(), mine = null;
  try { const r = await sb.rpc('v2_push_mine'); mine = r.error ? null : r.data; } catch { /* leave unknown */ }
  const draw = () => {
    const [h, p] = STATE_TEXT[st] || STATE_TEXT.unsupported;
    return `<h3>🔔 Alerts</h3><div class="card pad"><b>${h}</b><p class="muted" style="margin:6px 0 0">${p}</p>${st === 'on' && mine === 0 ? '<p class="err" style="margin:8px 0 0">This phone is on, but the server has no record of it yet. Turn alerts off and on again.</p>' : ''}</div>
      <div class="alert-actions">${st === 'off' ? '<button class="btn gold" id="al-on">Turn on alerts</button>' : ''}${st === 'on' ? '<button class="btn gold" id="al-test">Send me a test</button><button class="btn ghost" id="al-off">Turn off</button>' : ''}</div>
      <label class="row" style="gap:10px;margin-top:10px"><input type="checkbox" id="al-buzz" ${buzzOn() ? 'checked' : ''}> <span>Buzz this phone when something new needs me while the app is open${ios() ? ' <small class="muted">(iPhone does not allow web vibration)</small>' : ''}</span></label>
      <button class="btn ghost" id="al-x" style="width:100%;margin-top:12px">Close</button>`;
  };
  modal(draw(), (m, close) => {
    const wire = () => {
      m.querySelector('#al-x').onclick = close;
      m.querySelector('#al-buzz').onchange = e => { wr('alpha-buzz', e.target.checked ? '1' : '0'); if (e.target.checked) buzz(); };
      m.querySelector('#al-on')?.addEventListener('click', async e => { e.target.disabled = true; try { await enablePush(true); toast('Alerts are on'); } catch (x) { toast(x.message, true); } await refresh(); });
      m.querySelector('#al-off')?.addEventListener('click', async () => { try { await disablePush(); } catch { /* ignore */ } await refresh(); });
      m.querySelector('#al-test')?.addEventListener('click', async e => { e.target.disabled = true;
        try { const { data, error } = await sb.rpc('v2_push_test'); if (error) throw error; toast(data ? 'Test sent. It should arrive in a few seconds.' : 'No device is registered yet. Turn alerts off and on again.', !data); buzz(); }
        catch (x) { toast(x.message, true); } e.target.disabled = false; });
    };
    const refresh = async () => { st = await pushState(); try { const r = await sb.rpc('v2_push_mine'); mine = r.error ? null : r.data; } catch { /* ignore */ } const box = m.querySelector('.card')?.parentElement; if (box) { const tmp = document.createElement('div'); tmp.innerHTML = draw(); box.replaceChildren(...tmp.childNodes); wire(); document.dispatchEvent(new Event('sails-alerts')); } };
    wire();
  });
}

/* The "Turn on alerts" strip under the header until alerts are on (it can be closed for a day). */
export async function mountAlertBanner(bn) {
  if (!bn) return;
  const st = await pushState();
  const snooze = Number(rd('alpha-alert-snooze') || 0);
  if (st === 'on' || st === 'unsupported' || Date.now() < snooze) { bn.hidden = true; return; }
  const [h] = STATE_TEXT[st] || STATE_TEXT.off;
  bn.hidden = false; bn.className = 'banner alert-strip';
  bn.innerHTML = `<span>🔔 <b>${esc(st === 'off' ? 'Get a buzz when something needs you' : h)}</b></span><button class="btn gold sm" id="al-open">${st === 'off' ? 'Turn on' : 'How'}</button><button class="btn ghost sm" id="al-snz" aria-label="Hide for a day">✕</button>`;
  bn.querySelector('#al-open').onclick = () => openAlerts();
  bn.querySelector('#al-snz').onclick = () => { wr('alpha-alert-snooze', String(Date.now() + 864e5)); bn.hidden = true; };
}

/* Called with the count of things waiting; buzzes and updates the page title when the number goes up. */
let last = null;
export function noteWaiting(n, label = 'SAILS ’28') {
  try { document.title = (n ? `(${n}) ` : '') + label; } catch { /* ignore */ }
  if (last !== null && n > last) { buzz(); toast(`${n - last} new thing${n - last === 1 ? '' : 's'} need${n - last === 1 ? 's' : ''} you`); }
  last = n;
}
export const resetWaiting = () => { last = null; };

/* Pushes that arrive while the app is open: the service worker tells the page so it can buzz too. */
if ('serviceWorker' in navigator) navigator.serviceWorker.addEventListener('message', e => { if (e.data && e.data.sails === 'push') buzz(!!e.data.urgent); });
