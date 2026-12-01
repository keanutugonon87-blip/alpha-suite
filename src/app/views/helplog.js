import { sb, esc, fmtDateTime, skeleton } from '../core.js';

/* Help Desk questions: what students asked that Skipper (the AI) could not answer, and what got a thumbs down.
   The SAILS Secretary, the SAILS VP Internal and the President read this and turn the common ones into proper answers
   (FAQ in Notices or the guide). No names or student IDs are stored with the questions. Needs the v90 SQL. */
const missing = e => /relation|schema cache|does not exist|function/i.test(e?.message || '');

export async function mountHelpLog(el, ctx) {
  let days = 14;
  el.innerHTML = skeleton(3);
  async function load() {
    const r = await sb.rpc('v2_help_log_summary', { p_days: days });
    if (r.error) { el.innerHTML = `<div class="card pad"><p class="empty">${esc(missing(r.error) ? 'Run the v90 SQL in Supabase first (supabase/v90_help_desk_log.sql).' : /staff only|not allowed|permission/i.test(r.error.message) ? 'Only the SAILS Secretary, VP Internal and President can read this.' : r.error.message)}</p></div>`; return; }
    const c = r.data?.counts || {}, top = r.data?.top || [];
    el.innerHTML = `<p class="muted" style="margin:0 2px 8px">Questions the Help Desk AI could not answer, and answers students marked not helpful. Add a proper answer for the common ones (FAQ in Notices) and Skipper will use it by itself. No names or student IDs are kept.</p>
      <div class="bar"><span class="tag">${[7, 14, 30, 90].map(d => `<button class="btn ${d === days ? '' : 'ghost'} sm" data-d="${d}">${d} days</button>`).join(' ')}</span></div>
      <div class="grid" style="margin:8px 0"><div class="stat"><small>Could not answer</small><b>${c.unsure || 0}</b></div><div class="stat"><small>Thumbs down</small><b>${c.down || 0}</b></div><div class="stat"><small>Thumbs up</small><b>${c.up || 0}</b></div></div>
      <div class="card">${top.length ? top.map(t => `<div class="row"><div class="m"><b>${esc(t.q)}</b><small>${t.kind === 'down' ? 'Marked not helpful' : 'Could not answer'} · last ${esc(fmtDateTime(t.last))}</small></div><span class="tag ${t.kind === 'down' ? 'bad' : 'warn'}">${t.n}×</span></div>`).join('') : '<p class="empty">Nothing yet. Questions appear here after students use the Help Desk.</p>'}</div>`;
    el.querySelectorAll('[data-d]').forEach(b => b.onclick = () => { days = +b.dataset.d; load(); });
  }
  load();
}
