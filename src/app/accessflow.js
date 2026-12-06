/* Student access: the steps a request goes through, worked out from the v2_access_list row.
   Submitted -> VP Internal review -> President review -> Approved (the student then sets a PIN and signs in). */
const DAY = 86400000;

export function age(at, now = Date.now()) {
  const t = Date.parse(at); if (Number.isNaN(t)) return '';
  const m = Math.max(0, Math.floor((now - t) / 60000));
  if (m < 60) return m < 1 ? 'just now' : `${m} min`;
  const h = Math.floor(m / 60); if (h < 24) return `${h} hour${h === 1 ? '' : 's'}`;
  const d = Math.floor(h / 24); return `${d} day${d === 1 ? '' : 's'}`;
}
/* Who has to act next, in words. */
export function owner(r) {
  if (r.grandfathered) return '';
  return { pending: 'SAILS VP Internal (or the President directly)', vpi_ok: 'SAILS President', approved: '', denied: '' }[r.status] || '';
}
/* state: done | now | todo | stop. The step after a decline is never shown as done. */
export function stages(r) {
  const denied = r.status === 'denied', direct = !!r.pres_direct, approved = r.status === 'approved';
  // A decline stops at the first review step that was not yet done (the row does not say which officer's role declined).
  let vpi = r.vpi_at ? 'done' : direct ? 'skip' : r.status === 'pending' ? 'now' : 'todo';
  let pres = approved ? 'done' : r.status === 'vpi_ok' ? 'now' : 'todo';
  if (denied) { if (r.vpi_at) { vpi = 'done'; pres = 'stop'; } else { vpi = 'stop'; pres = 'todo'; } }
  return [
    { id: 'sent', label: 'Submitted', state: 'done', who: '', at: r.requested_at, note: r.rules_at ? 'card scanned, rules read' : 'card scanned' },
    { id: 'vpi', label: 'VP Internal', state: vpi, who: r.vpi_name || '', at: r.vpi_at },
    { id: 'pres', label: 'President', state: pres, who: r.pres_name || '', at: r.pres_at, note: direct ? 'approved directly' : '' },
    { id: 'done', label: approved ? 'Approved: student can set a PIN' : 'Approval', state: approved ? 'done' : 'todo', who: '', at: approved ? r.pres_at : null },
  ];
}
export const OLD = 3 * DAY;   // a request waiting longer than this is flagged
export const isOld = (r, now = Date.now()) => ['pending', 'vpi_ok'].includes(r.status) && !r.grandfathered && now - Date.parse(r.requested_at) > OLD;
