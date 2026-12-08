import { dueState } from './followup.js';
/* Inspection reports (no screen code, so they can be tested).
   One report per inspection the SAILS General Marshal opened and closed. A violation belongs to the inspection that was open when it was recorded.
   Items are plain objects: { id, created_at, status, member_id, name, room, title (the requirement), excused }. */
export const STAGES = [
  ['open', 'Open', 'No action yet'],
  ['requested', 'Resolve requested', 'The student or Class Marshal asked to clear it'],
  ['forwarded', 'Waiting for the VP', 'Forwarded to the SAILS VP Internal'],
  ['resolved', 'Resolved', 'Corrective action done'],
];
const STAGE_OF = { pending: 'open', resolve_requested: 'requested', resolve_forwarded: 'forwarded', resolved: 'resolved' };
export const stageOf = status => STAGE_OF[status] || null;                  // null: waiting for approval or rejected (not a finding yet)
export const isFinding = i => stageOf(i.status) !== null;

const ms = t => { const n = Date.parse(t); return Number.isFinite(n) ? n : NaN; };

/* Sort violations into the inspection that was open at that moment. Inspections never overlap (only one can be open at a time). */
export function attribute(inspections, items, now = Date.now()) {
  const by = Object.fromEntries(inspections.map(i => [i.id, []])), outside = [];
  for (const it of items) {
    const t = ms(it.created_at), hit = Number.isFinite(t) ? inspections.find(i => t >= ms(i.opened_at) && t <= (i.closed_at ? ms(i.closed_at) : Math.max(now, t))) : null;
    (hit ? by[hit.id] : outside).push(it);
  }
  return { by, outside };
}

const tally = (list, keyFn) => { const m = new Map(); for (const x of list) { const k = keyFn(x); m.set(k, (m.get(k) || 0) + 1); } return m; };

export function summarize(items, today = '') {
  const found = items.filter(isFinding);
  const stages = Object.fromEntries(STAGES.map(([k]) => [k, 0]));
  for (const f of found) stages[stageOf(f.status)]++;
  const byRequirement = [...tally(found, f => f.title || 'Violation')].map(([title, n]) => ({ title, n })).sort((a, b) => b.n - a.n || a.title.localeCompare(b.title));
  const rooms = new Map();
  for (const f of found) { const r = f.room || 'No classroom'; if (!rooms.has(r)) rooms.set(r, { room: r, n: 0, ids: new Set() }); const o = rooms.get(r); o.n++; o.ids.add(f.member_id); }
  const byRoom = [...rooms.values()].map(o => ({ room: o.room, n: o.n, students: o.ids.size })).sort((a, b) => b.n - a.n || a.room.localeCompare(b.room));
  const total = found.length;
  return {
    total, students: new Set(found.map(f => f.member_id)).size, stages, byRequirement, byRoom,
    resolvedPct: total ? Math.round((stages.resolved / total) * 100) : 0,
    excused: found.filter(f => f.excused).length,
    overdue: today ? found.filter(f => dueState(f, today) === 'overdue').length : 0,
    waitingApproval: items.filter(i => i.status === 'awaiting_approval').length,
    rejected: items.filter(i => i.status === 'rejected').length,
  };
}

/* "3 hours", "2 days", "21 days" between opening and closing (or now). */
export function lasted(insp, now = Date.now()) {
  const a = ms(insp.opened_at), b = insp.closed_at ? ms(insp.closed_at) : now;
  if (!Number.isFinite(a) || !Number.isFinite(b) || b < a) return '';
  const min = Math.round((b - a) / 60000);
  if (min < 60) return `${Math.max(1, min)} minute${min === 1 ? '' : 's'}`;
  const h = Math.round(min / 60); if (h < 48) return `${h} hour${h === 1 ? '' : 's'}`;
  const d = Math.round(h / 24); return `${d} days`;
}

/* One line comparing this inspection with the one before it (older = the previous inspection's summary). */
export function versus(cur, prev) {
  if (!prev) return '';
  const d = cur.total - prev.total;
  if (d === 0) return 'Same number of findings as the previous inspection';
  return `${Math.abs(d)} ${Math.abs(d) === 1 ? 'finding' : 'findings'} ${d > 0 ? 'more' : 'fewer'} than the previous inspection`;
}

/* Everything the monitor needs: reports newest first, each with its summary, plus the violations that no inspection covers. */
export function buildReports(inspections, items, now = Date.now()) {
  const list = [...inspections].sort((a, b) => ms(b.opened_at) - ms(a.opened_at));
  const { by, outside } = attribute(list, items, now);
  const today = new Date(now).toLocaleDateString('en-CA', { timeZone: 'Asia/Manila' });
  const sums = list.map(i => summarize(by[i.id], today));
  const reports = list.map((i, k) => ({ insp: i, items: by[i.id], sum: sums[k], open: !i.closed_at && i.status === 'open', lasted: lasted(i, now), versus: i.status === 'open' && !i.closed_at ? '' : versus(sums[k], sums[k + 1] || null) }));   // an open inspection is still collecting findings
  return { reports, outside, outsideSum: summarize(outside, today) };
}

export const STAGE_LABEL = Object.fromEntries(STAGES.map(([k, l]) => [k, l]));
export const statusWord = status => { const s = stageOf(status); return s ? STAGE_LABEL[s] : status === 'awaiting_approval' ? 'Waiting for approval' : status === 'rejected' ? 'Rejected' : status; };

/* Rows for the Excel file: one line per finding, newest first. */
export const exportRows = (items, fmt = x => x, fmtDay = fmt) => items.filter(isFinding).sort((a, b) => (ms(b.created_at) || 0) - (ms(a.created_at) || 0))
  .map(i => ({ date: fmt(i.created_at), name: i.name, room: i.room, title: i.title, status: statusWord(i.status), excused: i.excused ? 'Yes' : '', note: i.note || '', responsible: i.assigned_name || '', due: i.due_on ? fmtDay(i.due_on) : '' }));
