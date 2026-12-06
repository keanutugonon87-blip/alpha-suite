/* Fund budget requests: the money trail, who it waits for, and the export rows. No screen code, so it can be tested.
   Four amounts are kept apart and never merged into one:
     Requested   what the Treasurer asked for
     Approved    what the President approved (the whole request, once approved)
     Released    cash actually handed out (recorded one entry at a time; null = not tracked yet)
     Liquidated  what the approved liquidation report accounts for as spent
   Cash returned and "unaccounted" (released, but neither spent nor returned) follow from those. */
const TZ = 'Asia/Manila';
const num = v => Math.round((+v || 0) * 100) / 100;
const LIQ_DONE = ['approved', 'audited', 'filed'];   // President has approved the liquidation report

export function amounts(req, liq = null, releases = null) {
  const requested = num(req.total);
  const approved = ['approved', 'filed'].includes(req.status) ? requested : 0;
  const released = Array.isArray(releases) ? num(releases.reduce((t, x) => t + num(x.amount), 0)) : null;
  const counted = liq && LIQ_DONE.includes(liq.status);
  const liquidated = counted ? num(liq.actual) : null;
  const returned = counted ? num(liq.cash_returned) : null;
  const unaccounted = released != null && counted ? num(released - liquidated - returned) : null;
  return { requested, approved, released, liquidated, returned, unaccounted, toRelease: released != null ? num(Math.max(approved - released, 0)) : null };
}

/* Who the request is waiting for right now. `since` is the moment it started waiting (a timestamp), when the data has one. */
export function stage(req, liq = null) {
  const L = liq && liq.status;
  if (L === 'submitted') return { label: 'Liquidation: waiting for the President', owner: 'President', since: liq.prepared_at, done: false, part: 'liquidation' };
  if (L === 'approved') return { label: 'Liquidation: waiting for the SAILS Auditor', owner: 'SAILS Auditor', since: liq.decided_at, done: false, part: 'liquidation' };
  if (L === 'audited') return { label: 'Liquidation: audited, waiting to be filed', owner: 'SAILS Secretary', since: liq.audited_at, done: false, part: 'liquidation' };
  if (L === 'filed') return { label: 'Complete', owner: '', since: liq.filed_at, done: true, part: 'liquidation' };
  switch (req.status) {
    case 'draft': return { label: 'Draft with the SAILS Treasurer', owner: 'SAILS Treasurer', since: req.created_at, done: false, part: 'request' };
    case 'returned': return { label: 'Returned to the SAILS Treasurer', owner: 'SAILS Treasurer', since: req.decided_at, done: false, part: 'request' };
    case 'submitted': return { label: 'Waiting for the President', owner: 'President', since: req.prepared_at, done: false, part: 'request' };
    case 'approved': return { label: 'Approved, waiting to be filed', owner: 'SAILS Secretary', since: req.decided_at, done: false, part: 'request' };
    case 'filed': return { label: L === 'returned' ? 'Liquidation returned to the SAILS Treasurer' : 'Needs a liquidation report', owner: 'SAILS Treasurer', since: L === 'returned' ? liq.decided_at : req.filed_at, done: false, part: 'liquidation' };
    default: return { label: String(req.status || ''), owner: '', since: null, done: false, part: 'request' };
  }
}

const dayOf = (t, now) => new Date(t ?? now).toLocaleDateString('en-CA', { timeZone: TZ });
/* Whole days since a timestamp, counted by Philippine calendar day (never negative). */
export function daysWaiting(since, now = new Date()) {
  if (!since) return null;
  const a = Date.parse(dayOf(since, now) + 'T00:00:00Z'), b = Date.parse(dayOf(now, now) + 'T00:00:00Z');
  return Number.isFinite(a) && Number.isFinite(b) ? Math.max(0, Math.round((b - a) / 86400000)) : null;
}
export const waitText = (days, done) => done || days == null ? '' : days === 0 ? 'since today' : days === 1 ? '1 day' : `${days} days`;

/* The queue: what is waiting for me first, then oldest first (the one that has waited longest). */
export function sortQueue(rows, isMine, now = new Date()) {
  const key = r => { const s = stage(r.req, r.liq).since; return s ? Date.parse(s) : now.getTime(); };
  const done = r => (stage(r.req, r.liq).done ? 1 : 0);
  return [...rows].sort((a, b) => (isMine(b) - isMine(a)) || (done(a) - done(b)) || key(a) - key(b));   // finished ones go last
}

/* Rows for the CSV export. Dates are Philippine dates. Amounts that are not tracked stay empty, never 0. */
export const EXPORT_COLUMNS = [
  ['Request no.', x => x.req.req_no], ['Activity or project', x => x.req.title], ['Fund', x => x.fund], ['Category', x => x.req.category],
  ['Activity date', x => x.req.activity_date || ''], ['Prepared by', x => x.req.prepared_by_name || ''], ['Request status', x => x.req.status],
  ['Waiting for', x => x.stage.done ? 'Nobody (complete)' : x.stage.owner], ['Days waiting', x => x.days ?? ''],
  ['Requested', x => x.a.requested], ['Approved', x => x.a.approved], ['Released', x => x.a.released ?? ''], ['Liquidated', x => x.a.liquidated ?? ''],
  ['Cash returned', x => x.a.returned ?? ''], ['Unaccounted', x => x.a.unaccounted ?? ''],
  ['Prepared on', x => x.req.prepared_at ? dayOf(x.req.prepared_at) : ''], ['Decided on', x => x.req.decided_at ? dayOf(x.req.decided_at) : ''], ['Filed on', x => x.req.filed_at ? dayOf(x.req.filed_at) : ''],
  ['Liquidation status', x => x.liq ? x.liq.status : ''], ['Audit opinion', x => x.liq?.audit_opinion || ''],
];
export function exportRows(reqs, liqs, releases, fundLabel = f => f, now = new Date()) {
  const byReq = new Map(); (Array.isArray(releases) ? releases : []).forEach(x => { if (!byReq.has(x.request_id)) byReq.set(x.request_id, []); byReq.get(x.request_id).push(x); });
  return reqs.map(req => {
    const liq = liqs.find(l => l.request_id === req.id) || null, st = stage(req, liq);
    return { req, liq, fund: fundLabel(req.fund), stage: st, days: daysWaiting(st.since, now), a: amounts(req, liq, Array.isArray(releases) ? (byReq.get(req.id) || []) : null) };
  });
}

/* The checks before a request is sent for approval. Drafts may be partial; sending needs these. */
export function missingForSend(req) {
  const out = [];
  if (!String(req.title || '').trim()) out.push('the activity or project name');
  if (!String(req.purpose || '').trim()) out.push('the purpose');
  if (!req.activity_date) out.push('the date of the activity');
  if (!Array.isArray(req.items) || !req.items.some(i => String(i.item || '').trim() && (+i.qty || 0) > 0 && (+i.unit || 0) > 0)) out.push('at least one item with a quantity and a cost');
  return out;
}
