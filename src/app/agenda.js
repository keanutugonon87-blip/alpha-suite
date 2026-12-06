/* Calendar logic (no screen code, so it can be tested). Every date is a plain "YYYY-MM-DD" in Philippine time.
   Four sources are turned into one list of items: approved activities, attendance events, directive deadlines, one-off duties. */
export const TZ = 'Asia/Manila';
export const SRC = {
  activity: 'Activity', event: 'Attendance event', directive: 'Directive deadline', duty: 'Duty deadline',
};
export const PHASE = { past: 'Past', today: 'Today', upcoming: 'Upcoming' };
const COA_CAT = { activity: 'Activity', program: 'Program', meeting: 'Meeting', deadline: 'Deadline', holiday: 'Holiday' };
const EV_KIND = { flag: 'Flag ceremony', event: 'Event', inspection: 'Inspection' };
const OPEN_DIR = ['sent', 'received', 'working', 'done', 'revoke_asked'];
const DIR_STATUS = { sent: 'Sent', received: 'Received', working: 'Working', done: 'Done, to confirm', revoke_asked: 'Release asked' };

const ISO = /^\d{4}-\d{2}-\d{2}/;
const day = d => (typeof d === 'string' && ISO.test(d) ? d.slice(0, 10) : null);

/* Today in Philippine time, whatever time zone the phone is set to. */
export const todayManila = (now = new Date()) => now.toLocaleDateString('en-CA', { timeZone: TZ });

export function addDays(iso, n) {
  const [y, m, d] = iso.split('-').map(Number), t = new Date(Date.UTC(y, m - 1, d + n));
  return t.toISOString().slice(0, 10);
}
export const weekday = iso => { const [y, m, d] = iso.split('-').map(Number); return new Date(Date.UTC(y, m - 1, d)).getUTCDay(); };   // 0 = Sunday
export const daysBetween = (a, b) => Math.round((Date.parse(b + 'T00:00:00Z') - Date.parse(a + 'T00:00:00Z')) / 86400000);

/* Where an item sits compared with today. An item that spans several days is "today" on every day of the span. */
export function phase(item, today) {
  const s = item.date, e = item.end || item.date;
  if (e < today) return 'past';
  if (s > today) return 'upcoming';
  return 'today';
}

/* Short words for how far away it is: "Today", "Tomorrow", "In 5 days", "3 days ago". */
export function relative(item, today) {
  const p = phase(item, today);
  if (p === 'today') return item.end && item.end > item.date && item.date < today ? 'Ongoing' : 'Today';
  const n = p === 'upcoming' ? daysBetween(today, item.date) : daysBetween(item.end || item.date, today);
  if (p === 'upcoming') return n === 1 ? 'Tomorrow' : `In ${n} days`;
  return n === 1 ? 'Yesterday' : `${n} days ago`;
}

/* Rows from the database become one list. Anything without a usable date is left out. */
export function toItems({ coa = [], events = [], directives = [], duties = [], me = null } = {}) {
  const out = [];
  for (const c of coa) {
    const date = day(c.starts_on); if (!date || !['approved', 'cancelled', 'proposed'].includes(c.status)) continue;
    const end = day(c.ends_on); const cancelled = c.status === 'cancelled', proposed = c.status === 'proposed';
    out.push({
      id: 'coa:' + c.id, src: 'activity', kind: COA_CAT[c.category] || 'Activity', title: c.title || 'Untitled', date, end: end && end >= date ? end : null,
      time: c.time_note || '', venue: c.venue || '', details: c.details || '', who: c.created_by_name || '',
      status: cancelled ? 'cancelled' : proposed ? 'waiting' : 'approved', statusLabel: cancelled ? 'Cancelled' : proposed ? 'Waiting for approval' : 'Approved',
      note: c.return_note || '',
    });
  }
  for (const e of events) {
    const date = day(e.event_date); if (!date) continue;
    const closed = ['closed', 'finalized'].includes(e.status) || !!e.finalized_at || !!e.closed_at;
    out.push({
      id: 'ev:' + e.id, src: 'event', kind: EV_KIND[e.kind] || 'Event', title: e.title || 'Untitled', date, end: null, time: '', venue: '', details: '', who: e.created_by_name || '',
      status: closed ? 'closed' : 'open', statusLabel: closed ? 'Closed' : 'Open for scanning', note: '',
    });
  }
  for (const d of directives) {
    const date = day(d.due_on); if (!date || !OPEN_DIR.includes(d.status)) continue;
    const mine = me && d.assignee_id === me, issued = me && d.issued_by === me; if (!mine && !issued) continue;
    out.push({
      id: 'dir:' + d.id, src: 'directive', kind: mine ? 'Due from you' : 'You are waiting on ' + (d.assignee_name || 'an officer'), title: d.title || 'Untitled', date, end: null, time: '', venue: '',
      details: d.details || '', who: mine ? (d.issued_by_name || '') : (d.assignee_name || ''),
      status: d.status, statusLabel: DIR_STATUS[d.status] || d.status, note: '', urgent: d.priority === 'urgent',
    });
  }
  for (const u of duties) {
    const date = day(u.due_on); if (!date || u.repeat !== 'once') continue;
    out.push({
      id: 'duty:' + u.id, src: 'duty', kind: 'One-off duty', title: u.title || 'Untitled', date, end: null, time: '', venue: '', details: u.detail || '', who: '',
      status: u.done ? 'done' : 'open', statusLabel: u.done ? 'Done' : 'Not yet', note: u.note || '',
    });
  }
  return out.sort(byDate);
}
export const byDate = (a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : (a.end || a.date) < (b.end || b.date) ? -1 : a.title.localeCompare(b.title));

/* Filters: source type, past/today/upcoming, and a word to search for. 'all' (or empty) means no filter on that part. */
export function filterItems(items, today, { src = 'all', when = 'all', q = '', hideCancelled = false } = {}) {
  const needle = String(q || '').trim().toLowerCase();
  return items.filter(i =>
    (src === 'all' || i.src === src) &&
    (when === 'all' || phase(i, today) === when) &&
    (!hideCancelled || i.status !== 'cancelled') &&
    (!needle || [i.title, i.kind, i.venue, i.details, i.who].some(t => String(t || '').toLowerCase().includes(needle))));
}

/* The agenda: today first, then what is coming, then what has passed (newest first). */
export function agenda(items, today) {
  const todayList = items.filter(i => phase(i, today) === 'today');
  const upcoming = items.filter(i => phase(i, today) === 'upcoming').sort(byDate);
  const past = items.filter(i => phase(i, today) === 'past').sort((a, b) => byDate(b, a));
  return { today: todayList, upcoming, past };
}
export function groupByDate(items) {
  const m = new Map(); for (const i of items) { if (!m.has(i.date)) m.set(i.date, []); m.get(i.date).push(i); }
  return [...m.entries()].map(([date, list]) => ({ date, list }));
}

/* A month as weeks of 7 days, Sunday first. Each cell lists the items that fall on that day (spans included). */
export function monthGrid(year, month, items, today) {
  const first = `${year}-${String(month).padStart(2, '0')}-01`, lead = weekday(first);
  const start = addDays(first, -lead), weeks = [];
  const last = (() => { const t = new Date(Date.UTC(year, month, 0)); return t.toISOString().slice(0, 10); })();
  const total = Math.ceil((lead + daysBetween(first, last) + 1) / 7) * 7;
  for (let i = 0; i < total; i++) {
    const date = addDays(start, i);
    if (i % 7 === 0) weeks.push([]);
    weeks[weeks.length - 1].push({
      date, inMonth: date.slice(0, 7) === first.slice(0, 7), isToday: date === today,
      items: items.filter(x => date >= x.date && date <= (x.end || x.date)),
    });
  }
  return weeks;
}
export const monthLabel = (year, month) => new Date(Date.UTC(year, month - 1, 1)).toLocaleDateString('en-PH', { month: 'long', year: 'numeric', timeZone: 'UTC' });
export const stepMonth = (year, month, n) => { const t = new Date(Date.UTC(year, month - 1 + n, 1)); return [t.getUTCFullYear(), t.getUTCMonth() + 1]; };
export const rangeLabel = item => {
  const f = d => new Date(d + 'T00:00:00Z').toLocaleDateString('en-PH', { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric', timeZone: 'UTC' });
  return item.end && item.end > item.date ? `${f(item.date)} to ${f(item.end)}` : f(item.date);
};
export const shortRange = item => {
  const f = d => new Date(d + 'T00:00:00Z').toLocaleDateString('en-PH', { month: 'short', day: 'numeric', timeZone: 'UTC' });
  return item.end && item.end > item.date ? `${f(item.date)} to ${f(item.end)}` : f(item.date);
};
