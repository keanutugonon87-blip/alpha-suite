import { sb, db, esc, skeleton, toast } from '../core.js';
import { filterRows, actors, actionLabel, moduleLabel, actionType, ACTION_TYPES, modules, exportRows } from '../auditfilter.js';

/* The President's audit trail: role changes and account approvals, account removals, deputy changes, meeting privacy changes, inspections opened and closed.
   Role changes and inspections come from their own logs; the rest from v2_admin_log (v59). */
const FILTERS = [['all', 'Everything'], ['accounts', 'Accounts and roles'], ['inspections', 'Inspections'], ['records', 'Records and access'], ['other', 'Other']];
export async function mountAudit(el, ctx) {
  let rows = [], f = 'all', q = '', from = '', to = '', by = '', mod = '', typ = 'all', shown = 100;
  el.innerHTML = skeleton(4);
  const OK = r => r.error ? [] : r.data || [];
  async function load() {
    const [adm, roles, insp, aud] = await Promise.all([
      sb.from('v2_admin_log').select('*').order('at', { ascending: false }).limit(300).then(OK, () => []),
      sb.from('v2_role_log').select('*').order('at', { ascending: false }).limit(300).then(OK, () => []),
      sb.from('v2_inspections').select('*').order('opened_at', { ascending: false }).limit(60).then(OK, () => []),
      sb.from('v2_audit').select('at,actor_name,action,table_name').order('at', { ascending: false }).limit(600).then(OK, () => []),   // never the old/new row contents
    ]);
    rows = [
      ...adm.map(a => ({ at: a.at, by: a.actor_name, what: a.action, detail: a.detail, g: /account/i.test(a.action) ? 'accounts' : 'other', mod: /account/i.test(a.action) ? 'Accounts' : 'Admin log', type: /delet|remov/i.test(a.action) ? 'deleted' : 'other' })),
      ...aud.map(a => ({ at: a.at, by: a.actor_name, what: actionLabel(a.action, a.table_name), detail: '', g: 'records', mod: moduleLabel(a.table_name), type: actionType(a.action) })),
      ...roles.map(r => ({ at: r.at, by: r.by_name, what: r.old_role === 'pending' ? 'Account approved' : 'Role changed', detail: `${r.user_name}: ${r.old_role} to ${r.new_role}`, g: 'accounts', mod: 'Accounts', type: 'changed' })),
      ...insp.flatMap(i => [{ at: i.opened_at, by: i.opened_by_name, what: 'Inspection opened', detail: i.note, g: 'inspections', mod: 'Inspections', type: 'created' }, ...(i.closed_at ? [{ at: i.closed_at, by: i.closed_by_name, what: 'Inspection closed', detail: i.note, g: 'inspections', mod: 'Inspections', type: 'changed' }] : [])]),
    ].sort((a, b) => String(b.at).localeCompare(String(a.at)));
    paint();
  }
  const when = t => new Date(t).toLocaleString('en-PH', { month: 'short', day: 'numeric', year: 'numeric', hour: 'numeric', minute: '2-digit', timeZone: 'Asia/Manila' });
  function paint() {
    const hit = filterRows(rows, { group: f, q, from, to, by, module: mod, type: typ }), list = hit.slice(0, shown), any = from || to || by || mod || typ !== 'all' || q.trim();
    el.innerHTML = `<div class="subtabs" role="tablist">${FILTERS.map(([id, l]) => `<button type="button" role="tab" aria-selected="${id === f}" data-f="${id}">${l}</button>`).join('')}</div>
      <input id="aq" type="search" placeholder="Search a name or action…" aria-label="Search the audit trail" value="${esc(q)}" style="margin-bottom:8px">
      <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:end;margin-bottom:10px">
        <label style="flex:1;min-width:130px"><small>From</small><input id="af" type="date" value="${esc(from)}"></label>
        <label style="flex:1;min-width:130px"><small>To</small><input id="at" type="date" value="${esc(to)}"></label>
        <label style="flex:1;min-width:160px"><small>By</small><select id="ab"><option value="">Everyone</option>${actors(rows).map(n => `<option${n === by ? ' selected' : ''}>${esc(n)}</option>`).join('')}</select></label>
        </div>
      <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:end;margin-bottom:10px">
        <label style="flex:1;min-width:150px"><small>Module</small><select id="am"><option value="">All modules</option>${modules(rows).map(n => `<option${n === mod ? ' selected' : ''}>${esc(n)}</option>`).join('')}</select></label>
        <label style="flex:1;min-width:150px"><small>Action</small><select id="ay">${ACTION_TYPES.map(([id, l]) => `<option value="${id}"${id === typ ? ' selected' : ''}>${l}</option>`).join('')}</select></label>
        ${any ? '<button type="button" class="btn ghost sm" id="ac">Clear filters</button>' : ''}<button type="button" class="btn ghost sm" id="ax"${hit.length ? '' : ' disabled'}>Excel</button></div>
      <p class="muted" style="margin:0 2px 8px" role="status">Showing ${list.length}${hit.length > list.length ? ` of ${hit.length}` : ''} entr${list.length === 1 ? 'y' : 'ies'}${any ? ' that match' : ''}. Entries are read-only.</p>
      <div class="card">${list.map(r => `<div class="row"><div class="m"><b>${esc(r.what)}</b><small>${esc(r.detail || '')}${r.detail ? ' · ' : ''}${esc(r.mod || '')}${r.mod ? ' · ' : ''}by ${esc(r.by || 'the database')} · ${when(r.at)}</small></div></div>`).join('') || `<p class="empty">${any ? 'Nothing matches these filters. Widen the dates or clear the filters.' : 'Nothing logged yet.'}</p>`}</div>${hit.length > list.length ? `<div style="text-align:center;margin-top:10px"><button type="button" class="btn ghost" id="amore">Show ${Math.min(100, hit.length - list.length)} more</button></div>` : ''}`;
    const reset = () => { shown = 100; };
    el.querySelector('#af').onchange = e => { from = e.target.value; reset(); paint(); };
    el.querySelector('#at').onchange = e => { to = e.target.value; reset(); paint(); };
    el.querySelector('#ab').onchange = e => { by = e.target.value; reset(); paint(); };
    el.querySelector('#am').onchange = e => { mod = e.target.value; reset(); paint(); };
    el.querySelector('#ay').onchange = e => { typ = e.target.value; reset(); paint(); };
    el.querySelector('#ac')?.addEventListener('click', () => { q = from = to = by = mod = ''; typ = 'all'; reset(); paint(); });
    el.querySelector('#amore')?.addEventListener('click', () => { shown += 100; paint(); });
    el.querySelector('#ax')?.addEventListener('click', async () => {
      try { toast('Preparing Excel…'); const { exportXLSX } = await import('../xlsx.js'), out = exportRows(hit, when);
        await exportXLSX({ filename: `Alpha-Audit-Trail-${new Date().toISOString().slice(0, 10)}.xlsx`, by: ctx?.profile?.full_name || '', sheets: [{ name: 'Audit trail', title: 'Audit trail', subtitle: any ? 'Filtered entries, newest first' : 'Entries, newest first', summary: [['Entries', out.length]],
          columns: [{ label: 'When', key: 'when', width: 22 }, { label: 'By', key: 'by', width: 26 }, { label: 'Module', key: 'module', width: 22 }, { label: 'What happened', key: 'what', width: 34 }, { label: 'Detail', key: 'detail', width: 40 }], rows: out }] });
        db(sb.rpc('v2_log_export', { p_what: 'Audit trail', p_rows: out.length })).catch(() => {}); toast('Excel ready'); }
      catch (e) { toast(e.message || 'Could not make the file', true); } });
    el.querySelectorAll('[data-f]').forEach(b => b.onclick = () => { f = b.dataset.f; reset(); paint(); });
    const a = el.querySelector('#aq'); a.oninput = () => { q = a.value; reset(); const p = a.selectionStart; paint(); const n = el.querySelector('#aq'); n.focus(); n.setSelectionRange(p, p); };
  }
  await load();
}
