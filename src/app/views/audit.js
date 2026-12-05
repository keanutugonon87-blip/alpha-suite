import { sb, esc, skeleton } from '../core.js';
import { filterRows, actors, actionLabel } from '../auditfilter.js';

/* The President's audit trail: role changes and account approvals, account removals, deputy changes, meeting privacy changes, inspections opened and closed.
   Role changes and inspections come from their own logs; the rest from v2_admin_log (v59). */
const FILTERS = [['all', 'Everything'], ['accounts', 'Accounts and roles'], ['inspections', 'Inspections'], ['records', 'Records and access'], ['other', 'Other']];
export async function mountAudit(el) {
  let rows = [], f = 'all', q = '', from = '', to = '', by = '';
  el.innerHTML = skeleton(4);
  const OK = r => r.error ? [] : r.data || [];
  async function load() {
    const [adm, roles, insp, aud] = await Promise.all([
      sb.from('v2_admin_log').select('*').order('at', { ascending: false }).limit(150).then(OK, () => []),
      sb.from('v2_role_log').select('*').order('at', { ascending: false }).limit(150).then(OK, () => []),
      sb.from('v2_inspections').select('*').order('opened_at', { ascending: false }).limit(60).then(OK, () => []),
      sb.from('v2_audit').select('at,actor_name,action,table_name').order('at', { ascending: false }).limit(200).then(OK, () => []),   // never the old/new row contents
    ]);
    rows = [
      ...adm.map(a => ({ at: a.at, by: a.actor_name, what: a.action, detail: a.detail, g: /account/i.test(a.action) ? 'accounts' : 'other' })),
      ...aud.map(a => ({ at: a.at, by: a.actor_name, what: actionLabel(a.action, a.table_name), detail: '', g: 'records' })),
      ...roles.map(r => ({ at: r.at, by: r.by_name, what: r.old_role === 'pending' ? 'Account approved' : 'Role changed', detail: `${r.user_name}: ${r.old_role} to ${r.new_role}`, g: 'accounts' })),
      ...insp.flatMap(i => [{ at: i.opened_at, by: i.opened_by_name, what: 'Inspection opened', detail: i.note, g: 'inspections' }, ...(i.closed_at ? [{ at: i.closed_at, by: i.closed_by_name, what: 'Inspection closed', detail: i.note, g: 'inspections' }] : [])]),
    ].sort((a, b) => String(b.at).localeCompare(String(a.at)));
    paint();
  }
  const when = t => new Date(t).toLocaleString('en-PH', { month: 'short', day: 'numeric', year: 'numeric', hour: 'numeric', minute: '2-digit', timeZone: 'Asia/Manila' });
  function paint() {
    const hit = filterRows(rows, { group: f, q, from, to, by }), list = hit.slice(0, 200), any = from || to || by || q.trim();
    el.innerHTML = `<div class="subtabs" role="tablist">${FILTERS.map(([id, l]) => `<button type="button" role="tab" aria-selected="${id === f}" data-f="${id}">${l}</button>`).join('')}</div>
      <input id="aq" type="search" placeholder="Search a name or action…" aria-label="Search the audit trail" value="${esc(q)}" style="margin-bottom:8px">
      <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:end;margin-bottom:10px">
        <label style="flex:1;min-width:130px"><small>From</small><input id="af" type="date" value="${esc(from)}"></label>
        <label style="flex:1;min-width:130px"><small>To</small><input id="at" type="date" value="${esc(to)}"></label>
        <label style="flex:1;min-width:160px"><small>By</small><select id="ab"><option value="">Everyone</option>${actors(rows).map(n => `<option${n === by ? ' selected' : ''}>${esc(n)}</option>`).join('')}</select></label>
        ${any ? '<button type="button" class="btn ghost sm" id="ac">Clear filters</button>' : ''}</div>
      <p class="muted" style="margin:0 2px 8px" role="status">Showing ${list.length}${hit.length > list.length ? ` of ${hit.length}` : ''} entr${list.length === 1 ? 'y' : 'ies'}${any ? ' that match' : ''}. Entries are read-only.</p>
      <div class="card">${list.map(r => `<div class="row"><div class="m"><b>${esc(r.what)}</b><small>${esc(r.detail || '')}${r.detail ? ' · ' : ''}by ${esc(r.by || 'the database')} · ${when(r.at)}</small></div></div>`).join('') || `<p class="empty">${any ? 'Nothing matches these filters. Widen the dates or clear the filters.' : 'Nothing logged yet.'}</p>`}</div>`;
    el.querySelector('#af').onchange = e => { from = e.target.value; paint(); };
    el.querySelector('#at').onchange = e => { to = e.target.value; paint(); };
    el.querySelector('#ab').onchange = e => { by = e.target.value; paint(); };
    el.querySelector('#ac')?.addEventListener('click', () => { q = from = to = by = ''; paint(); });
    el.querySelectorAll('[data-f]').forEach(b => b.onclick = () => { f = b.dataset.f; paint(); });
    const a = el.querySelector('#aq'); a.oninput = () => { q = a.value; const p = a.selectionStart; paint(); const n = el.querySelector('#aq'); n.focus(); n.setSelectionRange(p, p); };
  }
  await load();
}
