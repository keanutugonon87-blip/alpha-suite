import { sb, db, watch, esc, toast, modal, skeleton, fmtDate, fmtDateTime } from '../core.js';
import { KIND, isProgress, progressBlock, loadPhotos, photoStrip, wirePhotos, addPhoto } from './progress.js';

/* The SAILS VP Internal reads the Class Mayors' weekly reports and decides on their requests. Class Mayors report to him; he can also send them directives. */
export async function mountClassUp(el, ctx) {
  const T = ctx.profile.role === 'treasurer', isPres = ctx.profile.real === 'sails_president';
  const canAnswer = a => a.kind === 'funds' ? (T || isPres) : !T;
  let reps = [], asks = [], tab = 'asks', photos = new Map();
  el.innerHTML = skeleton(4);
  async function load() {
    [reps, asks] = await Promise.all([
      sb.from('v2_class_reports').select('*').order('submitted_at', { ascending: false }).limit(40).then(x => x.error ? [] : x.data || [], () => []),
      sb.from('v2_class_asks').select('*').order('created_at', { ascending: false }).limit(60).then(x => x.error ? [] : x.data || [], () => []),
    ]);
    if (T) { reps = []; asks = asks.filter(a => a.kind === 'funds'); }
    photos = await loadPhotos(asks.map(a => a.id));
    draw();
  }
  const peso = n => '₱' + Number(n).toLocaleString('en-PH', { minimumFractionDigits: 2 });
  const released = a => a.kind !== 'funds' || a.status !== 'approved' ? '' : a.released_amount != null ? `<p style="margin:6px 0 0"><b>Released ${peso(a.released_amount)}</b> <small class="muted">${esc(a.released_by_name || 'SAILS Treasurer')} · ${fmtDateTime(a.released_at)}</small></p>`
    : canAnswer(a) ? '<div class="acts" style="margin-top:8px"><button class="btn ghost sm" data-rel>Record amount released</button></div>' : '<p class="muted" style="margin:6px 0 0">Waiting for the SAILS Treasurer to record the amount released.</p>';
  const wk = d => fmtDate(d + 'T00:00:00+08:00');
  function draw() {
    const open = asks.filter(a => a.status === 'open'), unread = reps.filter(r => !r.reviewed_at);
    const list = tab === 'asks'
      ? (asks.length ? asks.map(a => `<div class="row" style="display:block" data-a="${a.id}"><div style="display:flex;justify-content:space-between;align-items:flex-start;gap:8px"><div class="m"><b>${esc(a.title)}</b><small>${esc(a.from_name || 'Class Mayor')} · ${KIND[a.kind] || a.kind}${!isProgress(a) && a.amount != null ? ' · ₱' + Number(a.amount).toLocaleString('en-PH') : ''} · ${fmtDateTime(a.created_at)}</small></div><span class="tag ${a.status === 'open' ? 'warn' : a.status === 'approved' ? 'ok' : 'bad'}">${a.status === 'open' ? 'Waiting' : isProgress(a) ? (a.status === 'approved' ? 'Received' : 'Sent back') : a.status}</span></div>${isProgress(a) ? progressBlock(a) + photoStrip(photos.get(a.id)) + '<div class="acts" style="margin-top:6px"><button class="btn ghost sm" data-ph-add>Add photo</button></div>' : ''}${a.kind === 'funds' ? photoStrip(photos.get(a.id)) : ''}${a.details ? `<p style="margin:6px 0 0">${esc(a.details)}</p>` : ''}${a.decision_note ? `<p class="muted" style="margin:6px 0 0">${esc(a.decision_note)}</p>` : ''}${released(a)}${a.status === 'open' && !canAnswer(a) ? '<p class="muted" style="margin:8px 0 0">The SAILS Treasurer answers requests for class funds.</p>' : ''}${a.status === 'open' && canAnswer(a) ? `<div class="acts" style="margin-top:8px"><button class="btn gold sm" data-d="1">${isProgress(a) ? 'Received' : 'Approve'}</button><button class="btn ghost sm" data-d="0">${isProgress(a) ? 'Send back' : 'Decline'}</button></div>` : ''}</div>`).join('') : '<p class="empty">No requests.</p>')
      : (reps.length ? reps.map(r => { const s = r.summary || {}; return `<div class="row" style="display:block" data-r="${r.id}"><div style="display:flex;justify-content:space-between;align-items:flex-start;gap:8px"><div class="m"><b>${esc(r.mayor_name || 'Class Mayor')} · week of ${wk(r.week_start)}</b><small>${s.issued || 0} sent · ${s.confirmed || 0} finished · ${s.open || 0} open · ${(s.late || []).length} late</small></div><span class="tag ${r.reviewed_at ? 'ok' : 'warn'}">${r.reviewed_at ? 'Reviewed' : 'New'}</span></div>${(s.late || []).map(l => `<small class="muted" style="display:block">Late: ${esc(l.title)} · ${esc(l.who)}</small>`).join('')}${r.note ? `<p style="margin:6px 0 0">${esc(r.note)}</p>` : ''}${r.review_note ? `<p class="muted" style="margin:6px 0 0">You: ${esc(r.review_note)}</p>` : ''}${r.reviewed_at ? '' : '<div class="acts" style="margin-top:8px"><button class="btn gold sm" data-rv>Mark as read</button></div>'}</div>`; }).join('') : '<p class="empty">No reports yet.</p>');
    el.innerHTML = `<p class="muted" style="margin:0 2px 8px">${T ? 'Class Mayors ask you for class funds. You approve or decline, and the Mayor is told.' : 'Class Mayors report to you. To give a Class Mayor a task, use Directives. Requests for class funds go to the SAILS Treasurer.'}</p>${T ? '' : `<div class="bar"><button class="btn ${tab === 'asks' ? 'gold' : 'ghost'} sm" data-t="asks">Requests (${open.length})</button><button class="btn ${tab === 'reps' ? 'gold' : 'ghost'} sm" data-t="reps">Weekly reports (${unread.length} new)</button></div>`}<div class="card">${list}</div>`;
    el.querySelectorAll('[data-t]').forEach(b => b.onclick = () => { tab = b.dataset.t; draw(); });
    const ask = (title, req, cb, amt) => modal(`<h3>${title}</h3><form id="f">${amt !== undefined ? `<label>Amount released ₱${amt === '' ? ' (optional)' : ''}</label><input name="a" type="number" min="0" step="0.01" inputmode="decimal" value="${esc(String(amt))}">` : ''}<label>Note${req ? ' (required)' : ' (optional)'}</label><textarea name="n" rows="3" maxlength="500"${req ? ' required' : ''}></textarea><div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" style="flex:1">Save</button><button type="button" class="btn ghost" id="cx">Cancel</button></div><div class="err" id="er"></div></form>`, (m, close) => {
      m.querySelector('#cx').onclick = close;
      m.querySelector('#f').onsubmit = async e => { e.preventDefault(); try { const fd = new FormData(e.target); await cb(fd.get('n'), fd.get('a')); close(); load(); } catch (x) { m.querySelector('#er').textContent = x.message; } };
    });
    wirePhotos(el, photos);
    el.querySelectorAll('[data-ph-add]').forEach(b => b.onclick = () => addPhoto(b.closest('[data-a]').dataset.a, load));
    el.querySelectorAll('[data-d]').forEach(b => b.onclick = () => { const id = b.closest('[data-a]').dataset.a, yes = b.dataset.d === '1'; const row = asks.find(x => x.id === id) || {}, pr = isProgress(row), fund = row.kind === 'funds' && yes; ask(yes ? (pr ? 'Mark the progress report as received' : 'Approve the request') : (pr ? 'Send the progress report back' : 'Decline the request'), !yes, async (n, amt) => { await db(sb.rpc('v2_class_ask_decide', { p_id: id, p_approve: yes, p_note: n })); if (fund && amt != null && amt !== '') await db(sb.rpc('v2_class_ask_release', { p_id: id, p_amount: Number(amt) })); toast(yes ? (pr ? 'Marked as received' : 'Approved') : (pr ? 'Sent back' : 'Declined')); }, fund ? (row.amount ?? '') : undefined); });
    el.querySelectorAll('[data-rel]').forEach(b => b.onclick = () => { const row = asks.find(x => x.id === b.closest('[data-a]').dataset.a) || {}; ask('Record the amount released', false, async (n, amt) => { if (amt == null || amt === '') throw new Error('Enter the amount released'); await db(sb.rpc('v2_class_ask_release', { p_id: row.id, p_amount: Number(amt) })); toast('Recorded'); }, row.amount ?? ''); });
    el.querySelectorAll('[data-rv]').forEach(b => b.onclick = () => ask('Mark the report as read', false, async n => { await db(sb.rpc('v2_class_report_review', { p_id: b.closest('[data-r]').dataset.r, p_note: n })); toast('Marked as read'); }));
  }
  await load();
  return watch(['v2_class_reports', 'v2_class_asks', 'v2_class_ask_photos'], () => load().catch(() => {}));
}
