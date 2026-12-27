/* SAILS ’28 theme music (assets/theme.mp3, "Anchored in Purpose"). Off until the person taps the music button; the choice and the volume are kept on this phone only, never sent anywhere.
   - Phones block sound that starts by itself, so a remembered "on" starts at the first tap.
   - It stays silent (and the button hides) on the officer desks, which include Scan and Inspect, and it pauses while Timon is listening to the microphone.
   - It fades in at the start and fades out and back in at the loop point, so the MP3 gap is not heard. It pauses while the app is in the background.
   - The button appears only when the file exists, so the app works the same before a music file is added. */
import { getLang } from './i18n.js';

const KEY = 'sails-music', ASKED = 'sails-music-asked', VOL = 'sails-music-vol', SRC = 'assets/theme.mp3', TITLE = 'Anchored in Purpose';
let audio = null, found = null, hooked = false, micOn = false, retry = null, fade = null, btn = null;
const L = (en, ceb) => getLang() === 'ceb' ? ceb : en;
const get = k => { try { return localStorage.getItem(k); } catch { return null; } };
const put = (k, v) => { try { localStorage.setItem(k, v); } catch { /* ignore */ } };
const saved = () => get(KEY) === 'on';
export const getVolume = () => { const raw = get(VOL), v = Number(raw); return raw !== null && Number.isFinite(v) ? Math.min(100, Math.max(0, v)) : 35; };
const level = () => getVolume() / 100;
const onStaffDesk = () => /^#\/staff/.test(location.hash);
const quiet = () => onStaffDesk() || micOn;
const playing = () => !!audio && !audio.paused;
const exists = () => found || (found = fetch(SRC, { method: 'HEAD' }).then(r => r.ok && /audio|octet-stream/i.test(r.headers.get('content-type') || '')).catch(() => false));

function ramp(to, ms) {
  clearInterval(fade); if (!audio) return;
  const from = audio.volume, t0 = performance.now();
  fade = setInterval(() => { const k = Math.min(1, (performance.now() - t0) / ms); audio.volume = Math.max(0, Math.min(1, from + (to - from) * k)); if (k >= 1) clearInterval(fade); }, 50);
}
function el() {
  if (audio) return audio;
  audio = new Audio(SRC); audio.preload = 'none'; audio.volume = 0;
  audio.addEventListener('timeupdate', () => { const r = audio.duration - audio.currentTime; if (Number.isFinite(r) && r < 1.2) { clearInterval(fade); audio.volume = Math.max(0, level() * r / 1.2); } });
  audio.addEventListener('ended', async () => { audio.currentTime = 0; audio.volume = 0; if (saved() && !quiet() && await start()) paint(); });
  return audio;
}
async function start() { try { const a = el(); a.volume = 0; await a.play(); ramp(level(), 800); return true; } catch { return false; } }

function paint() {
  if (!btn) return;
  const on = playing() || (saved() && micOn);
  btn.style.display = onStaffDesk() ? 'none' : 'grid';
  btn.textContent = on ? '🎵' : '🔇'; btn.setAttribute('aria-pressed', String(on));
  const lab = on ? L('Turn the SAILS theme music off', 'Patya ang tugtog sa SAILS') : L('Turn the SAILS theme music on', 'Ablihi ang tugtog sa SAILS');
  btn.setAttribute('aria-label', lab); btn.title = on ? L('Music on', 'Naka-on ang tugtog') : L('Music off', 'Naka-off ang tugtog');
}
async function apply() {
  if (saved() && !quiet() && !playing()) await start();
  else if ((!saved() || quiet()) && playing()) audio.pause();
  paint();
}
function ask() {   // one-time invitation on the first visit
  if (get(ASKED) !== null || get(KEY) !== null || quiet() || document.getElementById('musask')) return;
  put(ASKED, '1');
  const d = document.createElement('div'); d.id = 'musask'; d.setAttribute('role', 'dialog');
  d.style.cssText = 'position:fixed;left:12px;bottom:calc(130px + env(safe-area-inset-bottom,0px));z-index:39;max-width:min(260px,calc(100vw - 24px));padding:12px;border-radius:14px;border:1px solid var(--line,rgba(255,255,255,.25));background:var(--card-glass,rgba(10,40,30,.95));color:inherit;box-shadow:0 6px 20px rgba(0,0,0,.25);font-size:.9rem';
  d.innerHTML = `<div>${L('Play the SAILS ’28 theme?', 'Patukara ang tugtog sa SAILS ’28?')}</div><div style="display:flex;gap:8px;margin-top:8px"><button type="button" class="btn sm" id="musyes">${L('Play', 'Patukara')}</button><button type="button" class="btn ghost sm" id="musno">${L('No thanks', 'Dili lang')}</button></div>`;
  document.body.appendChild(d);
  const close = () => d.remove();
  d.querySelector('#musyes').onclick = async () => { close(); put(KEY, (await start()) ? 'on' : 'off'); paint(); };
  d.querySelector('#musno').onclick = () => { close(); put(KEY, 'off'); };
  setTimeout(close, 15000);
}

export async function mountMusic(root) {
  if (!(await exists()) || document.getElementById('mus')) return;
  btn = document.createElement('button'); btn.id = 'mus'; btn.type = 'button';
  btn.style.cssText = 'position:fixed;left:12px;bottom:calc(76px + env(safe-area-inset-bottom,0px));z-index:39;width:44px;height:44px;border-radius:50%;border:1px solid var(--line,rgba(255,255,255,.25));background:var(--card-glass,rgba(10,40,30,.85));color:inherit;font-size:1.2rem;cursor:pointer;display:grid;place-items:center;backdrop-filter:blur(6px)';
  btn.onclick = async () => { if (playing() || (saved() && micOn)) { audio?.pause(); put(KEY, 'off'); micOn = false; } else put(KEY, (await start()) ? 'on' : 'off'); paint(); };
  root.appendChild(btn); paint();
  if (!hooked) {
    hooked = true;
    window.addEventListener('hashchange', apply);
    window.addEventListener('sails:mic', e => { micOn = !!e.detail; apply(); });
    document.addEventListener('visibilitychange', () => { if (document.hidden) audio?.pause(); else apply(); });
  }
  if (saved() && !quiet() && !playing() && !(await start())) {   // blocked until the person touches the screen
    const go = () => apply();
    retry && document.removeEventListener('pointerdown', retry); retry = go;
    document.addEventListener('pointerdown', go, { once: true });
  }
  paint(); setTimeout(ask, 1500);
}

/* The "Theme music" block of the Display (Aa) panel: the credit and a volume slider. */
export async function fillPanel(box) {
  if (!box || !(await exists())) return;
  box.innerHTML = `<label>${L('Theme music', 'Tugtog sa SAILS')}</label><div class="muted" style="font-size:.85rem;margin:2px 0 6px">♪ ${TITLE}</div><input type="range" id="musvol" min="0" max="100" step="5" value="${getVolume()}" aria-label="${L('Music volume', 'Gakusgon sa tugtog')}" style="width:100%;margin-bottom:12px">`;
  box.querySelector('#musvol').oninput = e => { put(VOL, e.target.value); if (audio) { clearInterval(fade); const r = audio.duration - audio.currentTime; if (!(Number.isFinite(r) && r < 1.2)) audio.volume = level(); } };
}
