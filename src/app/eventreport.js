/* Post-event report (no screen code, so it can be tested).
   Blueprint v3, commitment C4 (Transparency): after an activity that used funds, publish totals only.
   NEVER in the report: who was paid, who paid, who was fined, who was absent, individual amounts, bank or account details.
   Built from the fund budget request and its liquidation report. Events (attendance) are not linked to money in the database,
   so an attendance event is attached by date, and the person preparing the report picks which one it was. */
const num = v => Math.round((+v || 0) * 100) / 100;
const DAY = 86400000;
const dayMs = d => { const n = Date.parse(String(d || '').slice(0, 10) + 'T00:00:00Z'); return Number.isFinite(n) ? n : NaN; };

/* Liquidation reports the President has approved count as final; a sent but undecided one is a draft for review. */
export const FINAL = ['approved', 'audited', 'filed'];
export const hasReport = liq => !!liq && liq.status !== 'draft';

/* Expense lines grouped by category: total and number of expenses, biggest first. Payee and purpose text are dropped on purpose. */
export function byCategory(lines) {
  const m = new Map();
  for (const x of Array.isArray(lines) ? lines : []) {
    const k = String(x.category || 'Other').trim() || 'Other', c = m.get(k) || { category: k, total: 0, count: 0 };
    c.total = num(c.total + num(x.amount)); c.count += 1; m.set(k, c);
  }
  return [...m.values()].sort((a, b) => b.total - a.total || a.category.localeCompare(b.category));
}

/* Attendance events near the activity date, closest first (same day first). Only events of kind 'event' can be attached. */
export function candidates(events, activityDate, days = 3) {
  const t = dayMs(activityDate);
  if (!Number.isFinite(t)) return [];
  return (Array.isArray(events) ? events : [])
    .filter(e => e.kind === 'event' && Number.isFinite(dayMs(e.event_date)) && Math.abs(dayMs(e.event_date) - t) <= days * DAY)
    .map(e => ({ ...e, apart: Math.round(Math.abs(dayMs(e.event_date) - t) / DAY) }))
    .sort((a, b) => a.apart - b.apart || String(a.title).localeCompare(String(b.title)));
}

/* Attendance as counts only. scans: [{ member_id, kind }], activeMembers: number of active members. */
export function attendance(scans, activeMembers) {
  const inSet = new Set((Array.isArray(scans) ? scans : []).filter(s => s.kind === 'in').map(s => s.member_id));
  const all = Math.max(0, Math.floor(+activeMembers || 0)), present = inSet.size;
  return { present, members: all, rate: all > 0 ? Math.min(100, Math.round(present / all * 100)) : null };
}

/* The report: plain numbers and labels, nothing personal. */
export function buildReport({ req, liq, fundName = '', event = null, att = null }) {
  const lines = hasReport(liq) ? liq.lines : [];
  const requested = num(req.total), spent = hasReport(liq) ? num(liq.actual) : null, returned = hasReport(liq) ? num(liq.cash_returned) : null;
  const final = !!liq && FINAL.includes(liq.status);
  return {
    reqNo: req.req_no || '', title: req.title || '', category: req.category || '', fund: fundName, activityDate: req.activity_date || null,
    final, state: !liq ? 'none' : final ? 'final' : liq.status === 'draft' ? 'none' : 'review',
    budget: { requested, spent, returned, unspent: spent == null ? null : num(requested - spent), over: spent != null && spent > requested, overBy: spent != null && spent > requested ? num(spent - requested) : 0 },
    categories: byCategory(lines),
    receipts: { total: lines.length, with: lines.filter(x => x.receipt).length },
    attendance: event ? { title: event.title || '', date: event.event_date || null, ...(att || attendance([], 0)) } : null,
    audit: liq?.audit_opinion ? (liq.audit_opinion === 'clear' ? 'Clear' : 'With findings') : null,
  };
}

/* One plain sentence per number a reader might ask about; used under the table and in the Excel export. */
export function summaryLines(r) {
  const peso = n => '₱' + num(n).toLocaleString('en-PH', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const out = [];
  if (r.budget.spent == null) return ['The liquidation report has not been sent yet, so the amount spent is not known.'];
  out.push(`${peso(r.budget.spent)} was spent out of the ${peso(r.budget.requested)} approved.`);
  out.push(r.budget.over ? `Spending went ${peso(r.budget.overBy)} over the approved amount.` : `${peso(r.budget.unspent)} was not spent.`);
  if (r.budget.returned) out.push(`${peso(r.budget.returned)} was returned to the fund.`);
  if (r.receipts.total) out.push(`${r.receipts.with} of ${r.receipts.total} expenses have a receipt on file.`);
  if (r.attendance && r.attendance.members) out.push(`${r.attendance.present} of ${r.attendance.members} members were scanned in (${r.attendance.rate}%).`);
  return out;
}
