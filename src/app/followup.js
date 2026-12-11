/* Follow-up on a violation (no screen code, so it can be tested): a note, evidence photos, who must clear it and by when.
   The limits and the roles below match supabase/v100_violation_followup.sql. The database enforces them again. */
export const NOTE_MAX = 300;
export const PHOTO_MAX = 3;
export const PHOTO_CHARS = 450000;          // the database refuses a longer picture text
export const WRITE_ROLES = ['mayor', 'vp_internal', 'vp_external', 'marshall', 'sails', 'general_marshal', 'dept_marshal'];
const ASSIGN_ROLES = ['mayor', 'general_marshal', 'vp_internal'];   // the SAILS President shows as 'mayor' on screen, with real = 'sails_president'
export const CLOSED = ['resolved', 'rejected'];

/* Who may set the responsible person and the due date. */
export const canAssign = (role, real) => real === 'sails_president' || ASSIGN_ROLES.includes(role);
export const isOpen = v => !CLOSED.includes(v?.status);

const dayNum = iso => { const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso || '')); return m ? Date.UTC(+m[1], +m[2] - 1, +m[3]) / 86400000 : NaN; };
/* Whole days from today to the due date: negative means late. NaN when there is no valid date. */
export const daysLeft = (due, today) => dayNum(due) - dayNum(today);

/* 'overdue' | 'today' | 'soon' (within 3 days) | 'later' | '' (no date, or already closed). */
export function dueState(v, today) {
  if (!v || !v.due_on || !isOpen(v)) return '';
  const d = daysLeft(v.due_on, today); if (!Number.isFinite(d)) return '';
  return d < 0 ? 'overdue' : d === 0 ? 'today' : d <= 3 ? 'soon' : 'later';
}
export const dueText = (v, today, fmt = x => x) => {
  const s = dueState(v, today); if (!s) return '';
  const d = daysLeft(v.due_on, today), n = Math.abs(d);
  if (s === 'overdue') return `${n} day${n === 1 ? '' : 's'} overdue (was due ${fmt(v.due_on)})`;
  if (s === 'today') return 'Due today';
  return `Due ${fmt(v.due_on)} · ${d} day${d === 1 ? '' : 's'} left`;
};
/* "Clear by Ana Cruz, due 12 Dec" for a list row. */
export const followLine = (v, today, fmt = x => x) => {
  const bits = [];
  if (v.assigned_name) bits.push(`for ${v.assigned_name}`);
  const d = dueText(v, today, fmt);
  if (d) bits.push(d);
  return bits.join(' · ');
};

/* Open findings that are past their due date, the longest overdue first. */
export const overdueList = (items, today) => items.filter(v => dueState(v, today) === 'overdue').sort((a, b) => daysLeft(a.due_on, today) - daysLeft(b.due_on, today) || String(a.name || '').localeCompare(String(b.name || '')));
export const dueCounts = (items, today) => { const o = { overdue: 0, today: 0, soon: 0, later: 0, noDate: 0 }; for (const v of items) { if (!isOpen(v)) continue; const s = dueState(v, today); if (s) o[s]++; else o.noDate++; } return o; };

/* Checks before saving, in plain words. Returns '' when fine. */
export function checkFollowup({ assigned_to = '', due_on = '' } = {}, today) {
  if (due_on && !Number.isFinite(dayNum(due_on))) return 'Choose a valid due date';
  if (due_on && daysLeft(due_on, today) < 0) return 'Choose a due date from today on';
  if (due_on && !assigned_to) return 'Choose who must clear it, or leave the date empty';
  return '';
}
export const cleanNote = s => String(s || '').replace(/\s+/g, ' ').trim().slice(0, NOTE_MAX);
export const noteLeft = s => NOTE_MAX - String(s || '').length;

/* Officers you can name: everyone with a name, sorted. */
export const officers = list => (list || []).filter(p => p && p.user_id && p.full_name).slice().sort((a, b) => a.full_name.localeCompare(b.full_name));

/* Photo list for a violation: oldest first, with who added it. */
export const photoLine = (p, when = x => x) => `${p.added_by_name || 'An officer'}${p.created_at ? ' · ' + when(p.created_at) : ''}`;
export const canAddPhoto = count => count < PHOTO_MAX;

/* The columns or table are missing until v100 is run. */
export const followupNotReady = e => /v2_violation_photos|assigned_to|assigned_name|due_on|column .*note|schema cache|does not exist/i.test(e?.message || '');
