/* QR helpers: scan student QR, print student QR cards, printable receipts. */
import QRCode from 'qrcode';
import jsQR from 'jsqr';
import { sb, db, esc, peso, fmtDateTime, toast, modal, printHTML, blobToDataUrl, uuid, getProfile } from './core.js';

export const qrDataUrl = (text, size = 200) => QRCode.toDataURL(text, { width: size, margin: 1, errorCorrectionLevel: 'M' });

/* Student self-check: returns the raw A1.… code from the camera, a photo, or null. */
export function scanRaw(title = 'Scan your QR card') {
  return new Promise(resolve => {
    let stream = null, stop = false, done = false;
    const finish = v => { if (done) return; done = true; stop = true; stream && stream.getTracks().forEach(t => t.stop()); m.remove(); resolve(v); };
    const m = modal(`<h3>${esc(title)}</h3><video id="v" playsinline muted style="width:100%;border-radius:12px;background:#000;aspect-ratio:1"></video><p class="muted" id="st">Starting camera…</p><button class="btn ghost" id="cx" style="width:100%">Cancel</button>`, el => { el.querySelector('#cx').onclick = () => finish(null); });
    (async () => {
      const st = m.querySelector('#st'), v = m.querySelector('#v');
      try {
        stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false });
        v.srcObject = stream; await v.play(); st.textContent = 'Point at your QR code';
        const c = document.createElement('canvas'), x = c.getContext('2d', { willReadFrequently: true });
        const bd = 'BarcodeDetector' in window ? new window.BarcodeDetector({ formats: ['qr_code'] }) : null;
        while (!stop) {
          let raw = null;
          try { if (bd) raw = (await bd.detect(v))[0]?.rawValue; else { c.width = v.videoWidth; c.height = v.videoHeight; x.drawImage(v, 0, 0); const d = x.getImageData(0, 0, c.width, c.height); raw = jsQR(d.data, d.width, d.height)?.data; } } catch { /* next frame */ }
          if (raw && raw.startsWith('A1.')) return finish(raw);
          await new Promise(r => setTimeout(r, 250));
        }
      } catch (e) { st.textContent = 'Camera unavailable. Use a photo of your card or paste your code instead.'; }
    })();
  });
}
export async function readQRFromFile(file) {
  const img = await new Promise((res, rej) => { const i = new Image(); i.onload = () => res(i); i.onerror = rej; i.src = URL.createObjectURL(file); });
  const k = Math.min(1, 1400 / Math.max(img.width, img.height)), c = document.createElement('canvas'); c.width = img.width * k; c.height = img.height * k;
  const x = c.getContext('2d'); x.drawImage(img, 0, 0, c.width, c.height);
  const d = x.getImageData(0, 0, c.width, c.height), r = jsQR(d.data, d.width, d.height);
  if (!r) throw new Error('Could not find a QR code in that photo. Try a clearer, closer shot.');
  return r.data;
}

/* Keeps the camera open and calls onRaw(code) for every Alpha QR it sees, until the host element leaves the page. Throws when there is no camera. */
export async function scanLoop(host, video, onRaw, onStream) {
  const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false });
  try {
    video.srcObject = stream; await video.play(); onStream && onStream(stream);
    const c = document.createElement('canvas'), x = c.getContext('2d', { willReadFrequently: true });
    const bd = 'BarcodeDetector' in window ? new window.BarcodeDetector({ formats: ['qr_code'] }) : null;
    while (host.isConnected) {
      let raw = null;
      try { if (bd) raw = (await bd.detect(video))[0]?.rawValue; else { c.width = video.videoWidth; c.height = video.videoHeight; x.drawImage(video, 0, 0); const d = x.getImageData(0, 0, c.width, c.height); raw = jsQR(d.data, d.width, d.height)?.data; } } catch { /* next frame */ }
      if (raw && raw.startsWith('A1.')) await onRaw(raw);
      await new Promise(r => setTimeout(r, 250));
    }
  } finally { stream.getTracks().forEach(t => t.stop()); }
}

export function scanMember() {
  return new Promise(resolve => {
    let stream = null, stop = false, done = false;
    const finish = v => { if (done) return; done = true; stop = true; stream && stream.getTracks().forEach(t => t.stop()); m.remove(); resolve(v); };
    const m = modal(`<h3>Scan student QR</h3><video id="v" playsinline muted style="width:100%;border-radius:12px;background:#000;aspect-ratio:1"></video>
      <p class="muted" id="st">Starting camera…</p><button class="btn ghost" id="cx" style="width:100%">Cancel</button>`, el => { el.querySelector('#cx').onclick = () => finish(null); });
    (async () => {
      const st = m.querySelector('#st'), v = m.querySelector('#v');
      try {
        stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false });
        v.srcObject = stream; await v.play(); st.textContent = 'Point at the student’s QR code';
        const c = document.createElement('canvas'), x = c.getContext('2d', { willReadFrequently: true });
        const bd = 'BarcodeDetector' in window ? new window.BarcodeDetector({ formats: ['qr_code'] }) : null;
        const read = async () => {
          if (bd) return (await bd.detect(v))[0]?.rawValue;
          c.width = v.videoWidth; c.height = v.videoHeight; x.drawImage(v, 0, 0);
          const d = x.getImageData(0, 0, c.width, c.height); return jsQR(d.data, d.width, d.height)?.data;
        };
        while (!stop) {
          const raw = await read().catch(() => null);
          if (raw && raw.startsWith('A1.')) {
            try { return finish(await db(sb.rpc('v2_resolve_token', { p_token: raw }))); }
            catch (e) { st.textContent = e.message; await new Promise(r => setTimeout(r, 1600)); st.textContent = 'Point at the student’s QR code'; }
          }
          await new Promise(r => setTimeout(r, 250));
        }
      } catch (e) { st.textContent = 'Camera unavailable (' + (e.message || e) + '). Pick the student manually instead.'; }
    })();
  });
}

/* QR with a faint, see-through Alpha wolf in the middle (error-correction H keeps it scannable). */
const loadImg = src => new Promise((res, rej) => { const i = new Image(); i.onload = () => res(i); i.onerror = rej; i.src = src; });
async function brandedQR(text, size, crestUrl) {
  const base = await loadImg(await QRCode.toDataURL(text, { width: size, margin: 1, errorCorrectionLevel: 'H' }));
  const c = document.createElement('canvas'); c.width = c.height = size; const x = c.getContext('2d');
  x.drawImage(base, 0, 0, size, size);
  const crest = await loadImg(crestUrl), h = Math.round(size * 0.26), w = h * crest.width / crest.height;
  x.globalAlpha = 0.42; x.drawImage(crest, (size - w) / 2, (size - h) / 2, w, h); x.globalAlpha = 1;
  return c.toDataURL('image/png');
}
/* "Dela Cruz, Ace" style key from a first-name-first name, ignoring Jr./Sr./III */
const PARTS = new Set(['dela', 'de', 'del', 'delos', 'dela', 'san', 'santa', 'van', 'von', 'la', 'le']);
export function surnameKey(full) {
  const w = full.replace(/,/g, ' ').trim().split(/\s+/).filter(x => !/^(jr|sr|ii|iii|iv)\.?$/i.test(x));
  let i = w.length - 1; while (i > 1 && PARTS.has(w[i - 1].toLowerCase())) i--;
  return (w.slice(i).join(' ') + ', ' + w.slice(0, i).join(' ')).toLowerCase();
}
const CARD_CSS = `@page{margin:8mm}.qg,.qg *{-webkit-print-color-adjust:exact;print-color-adjust:exact;box-sizing:border-box}
.qg{display:grid;grid-template-columns:repeat(2,85.6mm);gap:3mm 4mm;justify-content:center;font-family:Georgia,'Times New Roman',serif}
.qc{width:85.6mm;height:54mm;display:flex;border-radius:3.5mm;overflow:hidden;border:.4mm solid #1c7a35;break-inside:avoid;background:#fff}
.qc-l{position:relative;overflow:hidden;width:49mm;background:linear-gradient(160deg,#14532d,#1c7a35);color:#fff;padding:4mm 4mm 3mm;display:flex;flex-direction:column;border-right:1.2mm solid #f2c200}
.qc-top{display:flex;gap:2.2mm;align-items:center}
.qc-top img{width:11mm;height:11mm;object-fit:contain;background:#fff;border-radius:50%;padding:.6mm;border:.5mm solid #f2c200}
.qc-t b{display:block;font:700 4.2mm Georgia,serif;letter-spacing:.04em;color:#f2c200;line-height:1}
.qc-t small{font-size:2mm;letter-spacing:.12em;color:#d8ecd8}
.qc-nm{margin-top:auto}.qc-nm b{display:block;font:700 4.3mm/1.15 Georgia,serif;color:#fff}
.qc-nm span{display:block;margin-top:1mm;font:700 3mm Georgia,serif;letter-spacing:.08em;color:#f2c200}
.qc-mo{margin-top:2.4mm;padding-top:1.6mm;border-top:.3mm solid rgba(242,194,0,.6);font:700 1.7mm/1.4 Georgia,serif;letter-spacing:.13em;color:#cfe6cf}
.qc-r{position:relative;overflow:hidden;flex:1;min-width:0;background:#f7fbf5;display:flex;flex-direction:column;align-items:center;justify-content:center;padding:3mm}
.qc-q{background:#fff;border:.5mm solid #f2c200;border-radius:2mm;padding:1.4mm}.qc-q img{width:27mm;height:27mm;display:block}
.qc-s{margin-top:2.2mm;white-space:nowrap;font:700 2mm Georgia,serif;letter-spacing:.1em;color:#1c7a35;text-transform:uppercase}
.qc-wm{position:absolute;pointer-events:none;object-fit:contain}
.qc-l .qc-wm{width:44mm;height:44mm;right:-12mm;bottom:-10mm;opacity:.16}
.qc-r .qc-wm{width:40mm;height:40mm;left:50%;top:50%;transform:translate(-50%,-50%);opacity:.07}
.qc-l>*:not(.qc-wm),.qc-r>*:not(.qc-wm){position:relative}
.qc-id{position:absolute;top:0;right:0;background:#f2c200;color:#14532d;font:700 1.7mm Georgia,serif;letter-spacing:.2em;padding:.8mm 2mm .8mm 2.4mm;border-bottom-left-radius:2mm}
.qc-ft{position:absolute;left:0;right:0;bottom:0;height:1.4mm;background:linear-gradient(90deg,#14532d,#1c7a35 60%,#f2c200)}
.qc-r code{position:relative;margin-top:1mm;font:1.5mm/1.3 ui-monospace,Menlo,monospace;color:#5a6b5e;text-align:center;word-break:break-all;max-width:100%}
.qc-l{background:linear-gradient(180deg,rgba(8,48,28,.55),rgba(8,48,28,.78)),var(--ship) 85% center/cover #14532d}
.qc-l .qc-wm{display:none}
.qc-nm b,.qc-t b,.qc-nm span{text-shadow:0 .2mm 1mm rgba(0,0,0,.5)}`;
const cardHTML = (c, crest) => `<div class="qc"><div class="qc-l"><img class="qc-wm" src="${crest}" alt=""><div class="qc-top"><img src="${crest}" alt=""><div class="qc-t"><b>SAILS ’28</b><small>PIT-COMED · BATCH 28</small></div></div>
  <div class="qc-nm"><b>${esc(c.mem.full_name)}</b><span>${esc(c.mem.student_no)}</span></div><div class="qc-mo">UNITY AND STRENGTH<br>TOWARDS A COMMON GOAL</div></div>
  <div class="qc-r"><img class="qc-wm" src="${crest}" alt=""><span class="qc-id">STUDENT ID</span><div class="qc-q"><img src="${c.img}" alt="QR"></div><div class="qc-s">Scan · Pay · Inspection</div><code>${esc(c.code)}</code><i class="qc-ft"></i></div></div>`;
export async function showMemberCards() {
  const members = (await db(sb.from('v2_members').select('id,full_name,student_no').eq('status', 'active'))).sort((a, b) => surnameKey(a.full_name).localeCompare(surnameKey(b.full_name)));
  const m = modal(`<h3>Student QR cards</h3><p class="muted" id="pg">Generating ${members.length} codes…</p><div id="g"></div>`);
  const toUrl = async u => blobToDataUrl(await (await fetch(u)).blob());
  const crest = await toUrl('assets/wolf-crest.png'), ship = await toUrl('assets/ship-bg.png');
  const cards = [];
  for (const mem of members) {
    try { const code = await db(sb.rpc('v2_member_token', { p_member: mem.id })); cards.push({ mem, code, img: await brandedQR(code, 320, crest) }); } catch (e) { toast(e.message, true); break; }
    m.querySelector('#pg').textContent = `Generating ${cards.length}/${members.length}…`;
  }
  const html = cards.map(c => cardHTML(c, crest)).join('');
  m.querySelector('#pg').textContent = `${cards.length} cards ready, in alphabetical order by last name. Each code is private to that student — keep the printout safe.`;
  m.querySelector('#g').innerHTML = `<button class="btn gold" id="pr" style="width:100%;margin-bottom:12px">Print / save as PDF</button><style>${CARD_CSS}.qg{grid-template-columns:repeat(auto-fill,85.6mm);justify-content:start}</style><div class="qg" style="--ship:url(${ship})">${html}</div>`;
  m.querySelector('#pr').onclick = () => printHTML('Student QR cards', `<style>${CARD_CSS}</style><div class="qg" style="--ship:url(${ship})">${html}</div>`, { plain: true });
}

export async function showReceipt(entryId) {
  // official receipts are released only by the SAILS Treasurer, and only after he has confirmed the collection
  const me = await getProfile().catch(() => null);
  if (!me || me.role !== 'treasurer') { modal(`<h3>Official receipt</h3><p>Official receipts and supporting documents are issued by the SAILS Treasurer after he counts and confirms the collection.</p><button class="btn ghost" id="cl" style="width:100%">Close</button>`, (m, close) => { m.querySelector('#cl').onclick = close; }); return; }
  const cf = await sb.from('v2_entries').select('confirmed_at').eq('id', entryId).single().then(r => r.error ? { confirmed_at: true } : r.data, () => ({ confirmed_at: true }));   // no column yet: the old rules apply
  if (!cf.confirmed_at) { modal(`<h3>Not confirmed yet</h3><p>Count and confirm this collection first. The official receipt can be issued after that.</p><button class="btn ghost" id="cl" style="width:100%">Close</button>`, (m, close) => { m.querySelector('#cl').onclick = close; }); return; }
  const e = await db(sb.from('v2_entries').select('receipt_no,verify_code,amount,purpose,category,occurred_at,method,gcash_ref,member_id,payer_name,recorded_by_name').eq('id', entryId).single());
  let payer = e.payer_name;
  if (e.member_id) payer = (await db(sb.from('v2_members').select('full_name').eq('id', e.member_id).single())).full_name;
  const img = await qrDataUrl(`${location.origin}${location.pathname}#/receipt/${e.verify_code}`, 180);
  const body = `<div style="text-align:center"><img src="assets/wolf-crest.png" width="56"><h3 style="margin:6px 0">OFFICIAL RECEIPT</h3><small>SAILS ’28 · Class Fund</small></div>
    <div class="row"><span>Receipt no.</span><b>${esc(e.receipt_no)}</b></div><div class="row"><span>Received from</span><b>${esc(payer)}</b></div>
    <div class="row"><span>Amount</span><b>${peso(e.amount)}</b></div><div class="row"><span>For</span><b>${esc(e.purpose || e.category)}</b></div>
    <div class="row"><span>Date</span><b>${fmtDateTime(e.occurred_at)}</b></div><div class="row"><span>Method</span><b>${e.method === 'gcash' ? 'GCash ' + esc(e.gcash_ref || '') : 'Cash'}</b></div>
    <div class="row"><span>Received by</span><b>${esc(e.recorded_by_name || '—')}</b></div>
    <div style="text-align:center;margin-top:10px"><img src="${img}" width="150"><br><small>Scan to verify this receipt</small></div>`;
  modal(`<div>${body}</div><div style="display:flex;gap:8px;margin-top:12px"><button class="btn gold" id="pr" style="flex:1">Print / save PDF</button><button class="btn ghost" id="cl">Close</button></div>`, (m, close) => {
    m.querySelector('#cl').onclick = close;
    m.querySelector('#pr').onclick = () => printHTML(e.receipt_no, `<div style="max-width:340px;margin:auto">${body.replace('src="assets/', 'src="' + location.origin + location.pathname.replace(/[^/]*$/, '') + 'assets/')}</div>`);
  });
}

/* Secretary / officer tool: make QR cards from typed details — one student, or a pasted batch.
   Existing students (matched by Student ID) are reused; new ones are added to the roster.
   `guard` = true skips students who already signed up with a PIN, so a printout can't expose a live credential. */
export function makeQRCodes({ guard = false } = {}) {
  const m = modal(`<h3>Make QR codes</h3>
    <div class="bar" style="margin-bottom:8px"><button class="btn gold sm" data-t="one">One student</button><button class="btn ghost sm" data-t="many">Batch</button></div>
    <div id="p1"><label>Student ID</label><input id="i1" placeholder="26-0000-000"><label>Full name</label><input id="n1"><label>Section / group</label><input id="s1"></div>
    <div id="pm" hidden><p class="muted" style="margin:0 0 6px">One student per line: <b>Student ID, Full name, Section</b> (commas or tabs — you can paste straight from Excel).</p>
      <input type="file" id="bf" accept=".csv,.tsv,.txt,text/csv,text/plain" style="margin-bottom:6px"><p class="muted" style="margin:0 0 6px;font-size:.85em">Or choose a CSV or text file. A first row like “Student ID, Name, Section” is skipped.</p>
      <textarea id="bt" rows="8" placeholder="26-0001-001, Juan Dela Cruz, Section A"></textarea>
      <label style="display:flex;gap:8px;align-items:center;margin-top:8px"><input type="checkbox" id="ro" style="width:18px;height:18px"> Add to the roster only (make the cards later)</label></div>
    <button class="btn gold" id="go" style="width:100%;margin-top:12px">Make QR codes</button><div class="err" id="er"></div><div id="out"></div>`);
  let mode = 'one';
  m.querySelector('#bf').onchange = async e => { const f = e.target.files[0]; if (!f) return; if (f.size > 500000) { m.querySelector('#er').textContent = 'That file is too large.'; return; } m.querySelector('#bt').value = await f.text(); m.querySelector('#er').textContent = ''; };
  m.querySelectorAll('[data-t]').forEach(b => b.onclick = () => { mode = b.dataset.t;
    m.querySelector('#p1').hidden = mode !== 'one'; m.querySelector('#pm').hidden = mode !== 'many';
    m.querySelectorAll('[data-t]').forEach(x => x.className = 'btn sm ' + (x === b ? 'gold' : 'ghost')); });
  m.querySelector('#go').onclick = async () => {
    const er = m.querySelector('#er'); er.textContent = '';
    const raw = mode === 'one' ? [[m.querySelector('#i1').value, m.querySelector('#n1').value, m.querySelector('#s1').value]]
      : m.querySelector('#bt').value.split(/\r?\n/).map(l => l.split(/\t|,/).map(x => x.trim())).filter(r => r.some(Boolean)).filter((r, i) => !(i === 0 && /^(student\s*(id|no\.?|number)|id|no\.?)$/i.test(r[0] || '')));
    const roOnly = mode === 'many' && m.querySelector('#ro').checked;
    const seen = new Set(), list = [], bad = [];
    raw.forEach((r, i) => { const [no, name, sec] = [r[0] || '', r[1] || '', r.slice(2).join(', ')];
      if (!no || !name) return bad.push(`Line ${i + 1}: needs a Student ID and a name`);
      if (seen.has(no.toLowerCase())) return bad.push(`Line ${i + 1}: ${no} is listed twice`);
      seen.add(no.toLowerCase()); list.push({ no, name, sec }); });
    if (!list.length) { er.textContent = bad.join(' · ') || 'Enter at least one student.'; return; }
    if (list.length > 150) { er.textContent = 'Please keep a batch to 150 students or fewer.'; return; }
    const btn = m.querySelector('#go'); btn.disabled = true; const note = [...bad];
    try {
      const have = await db(sb.from('v2_members').select('id,full_name,student_no,section,status'));
      const byNo = new Map(have.map(h => [h.student_no.toLowerCase(), h]));
      const pins = guard ? new Set(await sb.rpc('v2_pin_members').then(r => (r.data || []).map(x => x.member_id), () => [])) : new Set();
      const toUrl = async u => blobToDataUrl(await (await fetch(u)).blob());
      const crest = await toUrl('assets/wolf-crest.png'), ship = await toUrl('assets/ship-bg.png');
      const cards = []; let added = 0;
      for (const [i, r] of list.entries()) {
        btn.textContent = `Making ${i + 1}/${list.length}…`;
        let mem = byNo.get(r.no.toLowerCase());
        if (mem && guard && pins.has(mem.id)) { note.push(`${r.no} (${mem.full_name}) already signed up`); continue; }
        if (!mem) { mem = { id: uuid(), full_name: r.name, student_no: r.no, section: r.sec || null, status: 'active' };
          await db(sb.from('v2_members').insert(mem)); added++; }
        else if (mem.full_name.toLowerCase() !== r.name.toLowerCase()) note.push(`${r.no}: kept roster name "${mem.full_name}" (you typed "${r.name}")`);
        if (roOnly) continue;
        const code = await db(sb.rpc('v2_member_token', { p_member: mem.id }));
        cards.push({ mem, code, img: await brandedQR(code, 320, crest) });
      }
      cards.sort((a, b) => surnameKey(a.mem.full_name).localeCompare(surnameKey(b.mem.full_name)));
      const html = cards.map(c => cardHTML(c, crest)).join('');
      m.querySelector('#out').innerHTML = `<p class="muted" style="margin-top:12px">${roOnly ? `Roster updated: ${added} new student${added === 1 ? '' : 's'} added, ${list.length - added} already on the roster. No cards made yet.` : `${cards.length} card${cards.length === 1 ? '' : 's'} ready`}${roOnly ? '' : added ? ` · ${added} new student${added === 1 ? '' : 's'} added to the roster` : ''}${roOnly ? '' : '. Each code is private to that student — hand it over, don\'t post it.'}</p>
        ${note.length ? `<ul class="muted" style="font-size:.85em">${note.map(x => `<li>${esc(x)}</li>`).join('')}</ul>` : ''}
        ${cards.length ? `<button class="btn gold" id="pr" style="width:100%;margin:8px 0">Print / save as PDF</button><style>${CARD_CSS}.qg{grid-template-columns:repeat(auto-fill,85.6mm);justify-content:start}</style><div class="qg" style="--ship:url(${ship})">${html}</div>` : ''}`;
      m.querySelector('#pr')?.addEventListener('click', () => printHTML('Student QR cards', `<style>${CARD_CSS}</style><div class="qg" style="--ship:url(${ship})">${html}</div>`, { plain: true }));
    } catch (e) { er.textContent = /duplicate/i.test(e.message) ? 'A Student ID in your list clashes with one already on the roster.' : e.message; }
    btn.disabled = false; btn.textContent = 'Make QR codes';
  };
}
