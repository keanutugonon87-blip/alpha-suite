/* Records retention helpers (no screen code, so they can be tested). President only.
   Rule (owner, 30 Dec 2026): keep a former student's records 2 years after they leave, then review. Nothing is removed on its own:
   the President is reminded 6 and 3 months before to print hard copies of ALL records, then approves each batch by hand. */

/* What the President ticks when hard copies are printed. The label text is what the log keeps. */
export const PRINT_DOCS = [
  'Financial statements',
  'Students’ statements of account',
  'Student records (details and ID list)',
  'Violation and discipline records',
  'Other records (minutes, receipts, reports)',
];

/* The word typed to approve a batch. */
export const CONFIRM_WORD = 'REMOVE';

const DAY = 86400000;
const toMs = d => { const t = Date.parse(String(d).length === 10 ? d + 'T00:00:00+08:00' : d); return Number.isFinite(t) ? t : NaN; };

/* Whole days from `today` to `date` (negative when past). Both are YYYY-MM-DD or timestamps. */
export function daysUntil(date, today) {
  const a = toMs(date), b = toMs(today);
  return Number.isFinite(a) && Number.isFinite(b) ? Math.round((a - b) / DAY) : NaN;
}

/* Were hard copies logged in the last 12 months? (The database asks the same before any removal.) */
export function printedRecently(lastPrinted, now = Date.now()) {
  const t = Date.parse(lastPrinted || '');
  return Number.isFinite(t) && now - t <= 366 * DAY;
}

/* The banner on top of the screen. `ov` is the answer of v2_retention_overview(). Returns null when nothing is coming up. */
export function retentionBanner(ov, now = Date.now()) {
  if (!ov) return null;
  const due = ov.due || [], up = ov.upcoming || [], printed = printedRecently(ov.last_printed, now);
  if (due.length) {
    return { level: 'bad', stage: 0, text: `${due.length} former student${due.length === 1 ? ' is' : 's are'} past the ${Math.round((ov.months || 24) / 12)}-year review date. ${printed ? 'Hard copies are logged, so you can review them below.' : 'Print the hard copies and log them first.'}` };
  }
  if (!up.length) return null;
  const first = up.map(u => u.review_on).sort()[0], d = daysUntil(first, ov.today);
  const stage = d <= 92 ? 3 : 6;
  return { level: stage === 3 ? 'bad' : 'warn', stage, text: `${up.length} former student${up.length === 1 ? ' reaches' : 's reach'} the review date by ${first} (${d} day${d === 1 ? '' : 's'}). ${printed ? 'Hard copies are logged. Print again if records changed.' : 'Start printing the hard copies now.'}` };
}

/* May this batch be approved? Returns { ok, why }. The database checks every rule again. */
export function approvalState({ selected = [], typed = '', note = '', printed = false } = {}) {
  if (!printed) return { ok: false, why: 'Log the printed hard copies first.' };
  if (!selected.length) return { ok: false, why: 'Tick at least one student.' };
  if (String(note).trim().length < 3) return { ok: false, why: 'Write a short note about this approval.' };
  if (String(typed).trim().toUpperCase() !== CONFIRM_WORD) return { ok: false, why: `Type ${CONFIRM_WORD} to confirm.` };
  return { ok: true, why: '' };
}

/* The log line shown for one entry. */
export function logLine(e) {
  if (!e) return '';
  const by = e.by_name || 'The system';
  if (e.kind === 'printed') return `${by} logged printed copies: ${(e.documents || []).join(', ') || 'records'}${e.note ? ` (${e.note})` : ''}`;
  if (e.kind === 'anonymized') return `${by} approved removing the personal details of ${e.member_count || 0} former student${e.member_count === 1 ? '' : 's'}${e.note ? ` (${e.note})` : ''}`;
  if (e.kind === 'reminder') return `Reminder sent: ${e.stage || '?'} months before the review date (${e.member_count || 0} student${e.member_count === 1 ? '' : 's'})`;
  return `${by}: ${e.kind}`;
}

/* Rows for the Excel list: due students first, then upcoming. */
export function listRows(ov) {
  const row = (u, status) => ({ name: u.name, student_no: u.student_no || '', class: u.class || '', left_on: u.left_on || '', review_on: u.review_on || '', status });
  return [...(ov?.due || []).map(u => row(u, 'Due for review')), ...(ov?.upcoming || []).map(u => row(u, 'Coming up'))];
}
