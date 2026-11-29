import { sb, db, watch, esc, toast, modal, skeleton, fmtDate, fmtDateTime, resizeImage, blobToDataUrl } from '../core.js';
import { ITEMS, STAGES, KIND, isProgress, progressBlock, loadPhotos, photoStrip, wirePhotos } from './progress.js';

/* The Class Mayor reports up to the SAILS VP Internal: a weekly report built from his directives, and requests for approval (funds, activities, other). */
const ASK = { open: ['Waiting for the SAILS VP Internal', 'warn'], approved: ['Approved', 'ok'], declined: ['Declined', 'bad'] };
const PROG = { open: ['Waiting for the SAILS VP Internal', 'warn'], approved: ['Received', 'ok'], declined: ['Sent back', 'bad'] };

export async function mountClassReport(el, ctx) {
  let S = null, reps = [], asks = [], setup = false, photos = new Map();
  el.innerHTML = skeleton(4);
  async function load() {
    const [b, r, a] = await Promise.all([
      sb.rpc('v2_class_report_build').then(x => x.error ? (setup = true, null) : x.data, () => null),
      sb.from('v2_class_reports').select('*').order('week_start', { ascending: false }).limit(12).then(x => x.error ? [] : x.data || [], () => []),
      sb.from('v2_class_asks').select('*').order('created_at', { ascending: false }).limit(50).then(x => x.error ? [] : x.data || [], () => []),
    ]);
    S = b; reps = r; asks = a; photos = await loadPhotos(a.map(x => x.id)); draw();
  }
  const wk = d => fmtDate(d + 'T00:00:00+08:00');
  function draw() {
    if (setup || !S) { el.innerHTML = '<div class="card"><p class="empty">Run the v46 SQL in Supabase to turn this on.</p></div>'; return; }
    const sent = reps.find(r => r.week_start === S.week_start);
    el.innerHTML = `<p class="muted" style="margin:0 2px 8px">You delegate to your class officers and report to the SAILS VP Internal. Every Friday this report builds itself from your directives. Below are the updates on SAILS initiatives and activities, and you can send the VP Internal a report or request about any of them.</p>
      <div class="card" style="margin-bottom:12px"><h3 style="margin:0 0 8px">This week (from ${wk(S.week_start)})</h3>
        <div class="grid" style="margin-bottom:10px"><div class="stat"><small>Sent out</small><b>${S.issued}</b></div><div class="stat gold"><small>Finished</small><b>${S.confirmed}</b></div><div class="stat"><small>Still open</small><b>${S.open}</b></div><div class="stat"><small>Late</small><b>${S.late.length}</b></div></div>
        ${S.late.length ? S.late.map(l => `<div class="row"><div class="m"><b>${esc(l.title)}</b><small>${esc(l.who)} · due ${wk(l.due)}</small></div><span class="tag bad">late</span></div>`).join('') : '<p class="muted" style="margin:0 0 8px">Nothing is late.</p>'}
        <div class="acts" style="margin-top:8px"><button class="btn gold" id="send">${sent ? 'Update and resend' : 'Send to the SAILS VP Internal'}</button>${sent ? `<span class="tag ${sent.reviewed_at ? 'ok' : 'warn'}">${sent.reviewed_at ? 'Reviewed' : 'Sent, not yet read'}</span>` : ''}</div></div>
      <div id="procbox" style="margin-bottom:12px"></div>
      <div class="bar"><b>Your reports and requests</b><span class="grow"></span><button class="btn gold sm" id="ask">+ Send a report or request</button></div>
      ${asks.length ? `<div class="card">${asks.map(a => `<div class="row" style="display:block"><div style="display:flex;justify-content:space-between;align-items:flex-start;gap:8px"><div class="m"><b>${esc(a.title)}</b><small>${KIND[a.kind] || a.kind}${!isProgress(a) && a.amount != null ? ' · ₱' + Number(a.amount).toLocaleString('en-PH') : ''} · ${fmtDateTime(a.created_at)}</small></div><span class="tag ${(isProgress(a) ? PROG : ASK)[a.status][1]}">${a.kind === 'funds' && a.status === 'open' ? 'Waiting for the SAILS Treasurer' : (isProgress(a) ? PROG : ASK)[a.status][0]}</span></div>${isProgress(a) ? progressBlock(a) + photoStrip(photos.get(a.id)) : photoStrip(photos.get(a.id))}${a.kind === 'funds' && a.status === 'approved' ? (a.released_amount != null ? `<p style="margin:6px 0 0"><b>Released ₱${Number(a.released_amount).toLocaleString('en-PH', { minimumFractionDigits: 2 })}</b> <small class="muted">${esc(a.released_by_name || 'SAILS Treasurer')} · ${fmtDateTime(a.released_at)}</small></p>` : '<p class="muted" style="margin:6px 0 0">Approved. The amount released will show here.</p>') : ''}${a.details ? `<p style="margin:6px 0 0">${esc(a.details)}</p>` : ''}${a.decision_note ? `<p class="muted" style="margin:6px 0 0">${esc(a.decided_by_name || 'SAILS VP Internal')}: ${esc(a.decision_note)}</p>` : ''}</div>`).join('')}</div>` : '<p class="empty">Nothing sent yet. Use the button to report on an initiative or activity, or to ask for class funds.</p>'}
      ${reps.length ? `<h4 style="margin:14px 2px 6px">Past reports</h4><div class="card">${reps.map(r => `<div class="row"><div class="m"><b>Week of ${wk(r.week_start)}</b><small>${r.summary.confirmed || 0} finished · ${r.summary.open || 0} open · ${(r.summary.late || []).length} late${r.review_note ? ' · “' + esc(r.review_note) + '”' : ''}</small></div><span class="tag ${r.reviewed_at ? 'ok' : ''}">${r.reviewed_at ? 'Reviewed' : 'Sent'}</span></div>`).join('')}</div>` : ''}`;
    wirePhotos(el, photos);
    el.querySelector('#send').onclick = () => modal(`<h3>Send the weekly report</h3><form id="f"><label>Your note to the SAILS VP Internal (optional)</label><textarea name="n" rows="4" maxlength="1000" placeholder="What went well, what is stuck, what you need"></textarea><div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" style="flex:1">Send</button><button type="button" class="btn ghost" id="cx">Cancel</button></div><div class="err" id="er"></div></form>`, (m, close) => {
      m.querySelector('#cx').onclick = close;
      m.querySelector('#f').onsubmit = async e => { e.preventDefault(); try { await db(sb.rpc('v2_class_report_submit', { p_note: new FormData(e.target).get('n') })); toast('Report sent'); close(); load(); } catch (x) { m.querySelector('#er').textContent = x.message; } };
    });
    import('./procurement.js').then(m => m.mountProcurement(el.querySelector('#procbox'), ctx, { compact: true })).catch(() => {});
    el.querySelector('#ask').onclick = () => modal(`<h3>Send a report or request</h3><form id="f"><label>What is it?</label><select name="k"><option value="activity">Initiative or activity (goes to the SAILS VP Internal)</option><option value="funds">Request for class funds (goes to the SAILS Treasurer)</option><option value="other">Something else (goes to the SAILS VP Internal)</option></select>
      <label>Title</label><input name="t" required maxlength="120" placeholder="Intramurals practice, outreach plan, clean-up drive"><label>Details</label><textarea name="d" rows="4" maxlength="1000" required placeholder="What is happening, what you need, who is involved"></textarea>
      <label>Amount ₱ (optional)</label><input name="a" type="number" min="0" step="0.01" inputmode="decimal"><label>Photo (optional): quote, receipt, plan</label><input name="i" type="file" accept="image/*">
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" style="flex:1">Send</button><button type="button" class="btn ghost" id="cx">Cancel</button></div><div class="err" id="er"></div></form>`, (m, close) => {
      m.querySelector('#cx').onclick = close;
      m.querySelector('#f').onsubmit = async e => { e.preventDefault(); const d = new FormData(e.target), btn = m.querySelector('.btn.gold'); btn.disabled = true;
        try { const id = await db(sb.rpc('v2_class_ask', { p_kind: d.get('k'), p_title: d.get('t'), p_details: d.get('d'), p_amount: d.get('a') === '' ? null : Number(d.get('a')) })); const file = d.get('i'); if (file && file.size) { try { await db(sb.from('v2_class_ask_photos').insert({ ask_id: id, image: await blobToDataUrl(await resizeImage(file, 1100, 0.7)) })); } catch (x) { toast('Sent, but the photo could not be added: ' + x.message, true); } } toast('Sent'); close(); load(); } catch (x) { m.querySelector('#er').textContent = x.message; btn.disabled = false; } };
    });
  }
  await load();
  return watch(['v2_class_reports', 'v2_class_asks', 'v2_class_ask_photos', 'v2_directives'], () => load().catch(() => {}));
}

/* The Class Mayor's SAILS Report tab: the weekly report and progress reports, and the monthly report pack. */
export async function mountSailsReport(el, ctx) {
  const K = 'alpha-sails-report-tab', rd = () => { try { return localStorage.getItem(K) === 'pack' ? 'pack' : 'wk'; } catch { return 'wk'; } };
  let tab = rd(), stop = null;
  el.innerHTML = '<div class="subtabs" role="tablist"><button type="button" role="tab" data-t="wk">Weekly and progress</button><button type="button" role="tab" data-t="pack">Monthly pack</button></div><div id="sr"></div>';
  const box = el.querySelector('#sr');
  async function show() {
    el.querySelectorAll('[data-t]').forEach(b => b.setAttribute('aria-selected', String(b.dataset.t === tab)));
    try { stop && stop(); } catch { /* ignore */ } stop = null;
    box.innerHTML = '';
    try { stop = tab === 'pack' ? await (await import('./pack.js')).mountPack(box, ctx) : await mountClassReport(box, ctx); }
    catch (e) { box.innerHTML = `<div class="card"><b>Couldn't load this.</b><p class="muted">${esc(e.message)}</p></div>`; }
  }
  el.querySelectorAll('[data-t]').forEach(b => b.onclick = () => { tab = b.dataset.t; try { localStorage.setItem(K, tab); } catch { /* ignore */ } show(); });
  await show();
  return () => { try { stop && stop(); } catch { /* ignore */ } };
}
