/* Help Desk ticket rules (no screen code, so they can be tested).
   The category-to-officer list mirrors v2_ticket_roles in supabase/v98_help_desk_tickets.sql: change one, change the other. */
export const CATEGORIES = [
  { id: 'access', en: 'Access or PIN', ceb: 'Access o PIN', roles: ['vp_internal', 'secretary'], hintEn: 'Cannot sign in, PIN locked, QR card problem', hintCeb: 'Dili makasulod, na-lock ang PIN, problema sa QR card' },
  { id: 'payments', en: 'Payments and receipts', ceb: 'Bayad ug resibo', roles: ['treasurer'], hintEn: 'A payment is missing or wrong, receipt not received', hintCeb: 'Nawala o sayop ang bayad, wala nakadawat og resibo' },
  { id: 'records', en: 'Records and documents', ceb: 'Rekord ug dokumento', roles: ['secretary'], hintEn: 'A record is wrong, a document is missing', hintCeb: 'Sayop ang rekord, nawala ang dokumento' },
  { id: 'discipline', en: 'Attendance or discipline', ceb: 'Attendance o disiplina', roles: ['vp_internal'], hintEn: 'A violation or absence looks wrong', hintCeb: 'Sayop tan-awon ang paglapas o pag-absent' },
  { id: 'website', en: 'Website problem', ceb: 'Problema sa website', roles: ['secretary', 'vp_internal'], hintEn: 'A page will not load or shows something odd', hintCeb: 'Dili mo-abli ang panid o naay katingad-an' },
  { id: 'other', en: 'Something else', ceb: 'Lain pa', roles: ['secretary', 'vp_internal'], hintEn: 'Anything not listed above', hintCeb: 'Bisan unsa nga wala sa listahan' },
];
export const STATUSES = {
  open: { en: 'Open', ceb: 'Bukas', tone: 'warn' },
  in_progress: { en: 'In progress', ceb: 'Gihimo na', tone: 'warn' },
  waiting: { en: 'Waiting for student', ceb: 'Naghulat sa estudyante', tone: '' },
  resolved: { en: 'Resolved', ceb: 'Nasulbad', tone: 'ok' },
};
export const LIMITS = { subject: [3, 120], body: [3, 1000], reply: 1000, note: [3, 500], overdueDays: 3, openMax: 5, perDay: 3 };

export const category = id => CATEGORIES.find(c => c.id === id) || CATEGORIES[CATEGORIES.length - 1];
export const catLabel = (id, lang = 'en') => category(id)[lang === 'ceb' ? 'ceb' : 'en'];
export const statusLabel = (s, lang = 'en') => (STATUSES[s] || STATUSES.open)[lang === 'ceb' ? 'ceb' : 'en'];
/* The student reads the same status from their side: "waiting" is waiting for them. */
export const studentStatusLabel = (s, lang = 'en') => (s === 'waiting' ? (lang === 'ceb' ? 'Naghulat sa imong tubag' : 'Waiting for your reply') : statusLabel(s, lang));
export const statusTone = s => (STATUSES[s] || STATUSES.open).tone;

/* Who may see and answer a category. The President sees all. */
export const rolesFor = id => category(id).roles;
export const canHandle = (role, id, isPresident = false) => !!isPresident || rolesFor(id).includes(role);
export const handlerNames = (id, lang = 'en') => rolesFor(id).map(r => ({ vp_internal: 'VP Internal', secretary: 'Secretary', treasurer: 'Treasurer' }[r] || r)).join(lang === 'ceb' ? ' ug ' : ' and ');
export const visibleCategories = (role, isPresident = false) => CATEGORIES.filter(c => canHandle(role, c.id, isPresident)).map(c => c.id);

/* The ball is with the officers unless the ticket is resolved or waiting for the student. */
export const needsStaff = t => t.status === 'open' || t.status === 'in_progress';
const DAY = 86400000;
export const daysSince = (iso, now = Date.now()) => { const t = Date.parse(iso); return Number.isFinite(t) ? Math.max(0, Math.floor((now - t) / DAY)) : 0; };
export const isOverdue = (t, now = Date.now()) => needsStaff(t) && daysSince(t.updated_at, now) >= LIMITS.overdueDays;

export function waitText(t, now = Date.now()) {
  if (t.status === 'resolved') return 'Resolved';
  const d = daysSince(t.updated_at, now);
  const who = needsStaff(t) ? 'officers' : 'student';
  return `${d === 0 ? 'Updated today' : d === 1 ? '1 day' : `${d} days`} · waiting for ${who}`;
}

/* The officers' queue: what needs an answer first (oldest wait first), mine ahead of others, waiting next, resolved last (newest first). */
export function sortQueue(list, me = null) {
  const rank = t => (t.status === 'resolved' ? 3 : t.status === 'waiting' ? 2 : 0) + (needsStaff(t) && me && t.assigned_to && t.assigned_to !== me ? 0.5 : 0);
  return [...list].sort((a, b) => {
    const ra = rank(a), rb = rank(b); if (ra !== rb) return ra - rb;
    if (needsStaff(a) && needsStaff(b)) {
      const ma = me && a.assigned_to === me ? 0 : 1, mb = me && b.assigned_to === me ? 0 : 1; if (ma !== mb) return ma - mb;
    }
    const ta = Date.parse(a.updated_at) || 0, tb = Date.parse(b.updated_at) || 0;
    return a.status === 'resolved' ? tb - ta : ta - tb;
  });
}

export function filterQueue(list, { status = 'active', cat = 'all', q = '' } = {}) {
  const needle = String(q || '').trim().toLowerCase();
  return list.filter(t =>
    (status === 'all' || (status === 'active' ? t.status !== 'resolved' : t.status === status)) &&
    (cat === 'all' || t.category === cat) &&
    (!needle || [t.ticket_no, t.subject, t.requester_name, t.assigned_name].some(x => String(x || '').toLowerCase().includes(needle))));
}

export function counts(list, now = Date.now()) {
  const c = { active: 0, needsReply: 0, overdue: 0, waiting: 0, resolved: 0 };
  for (const t of list) {
    if (t.status === 'resolved') { c.resolved++; continue; }
    c.active++; if (needsStaff(t)) c.needsReply++; else c.waiting++;
    if (isOverdue(t, now)) c.overdue++;
  }
  return c;
}

/* What the student must do next, or null. */
export const studentAction = t => (t.status === 'waiting' ? 'reply' : null);
export const studentCounts = list => ({ active: list.filter(t => t.status !== 'resolved').length, needsYou: list.filter(t => t.status === 'waiting').length });

/* Checks before anything is sent; the database checks the same limits again. Returns an error message or ''. */
export function checkNew({ category: cat, subject, body }) {
  if (!CATEGORIES.some(c => c.id === cat)) return 'Choose what the ticket is about';
  const s = String(subject || '').trim(), b = String(body || '').trim();
  if (s.length < LIMITS.subject[0]) return 'Give the ticket a short subject';
  if (s.length > LIMITS.subject[1]) return `The subject is too long (${LIMITS.subject[1]} letters at most)`;
  if (b.length < LIMITS.body[0]) return 'Describe the problem';
  if (b.length > LIMITS.body[1]) return `The description is too long (${LIMITS.body[1]} letters at most)`;
  return '';
}
export const checkReply = (body, hasPhoto = false) => {
  const b = String(body || '').trim();
  if (!b && !hasPhoto) return 'Write your reply';
  if (b.length > LIMITS.reply) return `That reply is too long (${LIMITS.reply} letters at most)`;
  return '';
};
export const checkResolve = note => {
  const n = String(note || '').trim();
  if (n.length < LIMITS.note[0]) return 'Write what was done to solve it';
  if (n.length > LIMITS.note[1]) return `The note is too long (${LIMITS.note[1]} letters at most)`;
  return '';
};

/* The v98 SQL has not been run yet. */
export const notReady = e => /v2_ticket|v2_my_tickets|schema cache|does not exist|could not find the function/i.test(e?.message || '');

/* Officers that may be given a ticket in this category (the database checks it again). */
export const assignable = (officers, cat) => officers.filter(o => o.role === 'sails_president' || rolesFor(cat).includes(o.role));
