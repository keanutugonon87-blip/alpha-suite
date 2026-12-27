/* SAILS ’28 theme music (assets/theme.mp3). Off until the person taps the music button; the choice is remembered on this phone only, never sent anywhere.
   Phones block sound that starts by itself, so a remembered "on" starts at the first tap or key press. It pauses while the app is in the background.
   The button appears only when the file exists, so the app works the same before a music file is added. */
const KEY = 'sails-music', SRC = 'assets/theme.mp3';
let audio = null, found = null, hooked = false, retry = null;
const saved = () => { try { return localStorage.getItem(KEY) === 'on'; } catch { return false; } };
const save = on => { try { localStorage.setItem(KEY, on ? 'on' : 'off'); } catch { /* ignore */ } };
const exists = () => found || (found = fetch(SRC, { method: 'HEAD' }).then(r => r.ok && /audio|octet-stream/i.test(r.headers.get('content-type') || '')).catch(() => false));
const el = () => audio || (audio = Object.assign(new Audio(SRC), { loop: true, volume: 0.35, preload: 'none' }));
const playing = () => !!audio && !audio.paused;
async function start() { try { await el().play(); return true; } catch { return false; } }

export async function mountMusic(root) {
  if (!(await exists()) || root.querySelector('#mus')) return;
  const b = document.createElement('button');
  b.id = 'mus'; b.type = 'button';
  b.style.cssText = 'position:fixed;right:12px;bottom:calc(76px + env(safe-area-inset-bottom,0px));z-index:39;width:44px;height:44px;border-radius:50%;border:1px solid var(--line,rgba(255,255,255,.25));background:var(--card-glass,rgba(10,40,30,.85));color:inherit;font-size:1.2rem;cursor:pointer;display:grid;place-items:center;backdrop-filter:blur(6px)';
  const paint = () => { const on = playing(); b.textContent = on ? '🎵' : '🔇'; b.setAttribute('aria-pressed', String(on)); b.setAttribute('aria-label', on ? 'Turn the SAILS theme music off' : 'Turn the SAILS theme music on'); b.title = on ? 'Music on' : 'Music off'; };
  b.onclick = async () => { if (playing()) { audio.pause(); save(false); } else save(await start()); paint(); };
  root.appendChild(b); paint();
  if (!hooked) {
    hooked = true;
    document.addEventListener('visibilitychange', () => { if (document.hidden) audio?.pause(); else if (saved() && audio) start().then(() => document.getElementById('mus')?.dispatchEvent(new Event('mus'))); });
  }
  b.addEventListener('mus', paint);
  if (saved() && !playing()) {
    if (!(await start())) {   // blocked until the person touches the screen
      const go = async () => { if (saved() && !playing()) { await start(); paint(); } };
      retry && document.removeEventListener('pointerdown', retry); retry = go;
      document.addEventListener('pointerdown', go, { once: true });
    } else paint();
  }
}
