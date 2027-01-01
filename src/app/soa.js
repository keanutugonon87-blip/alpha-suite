/* Printed statement of account for one student (the SAILS Treasurer prints it when a student asks for a hard copy).
   Pure functions: no screen, no database. The numbers follow the student's own on-screen statement (v2_self_statement), except that only
   the student's own class charges are counted. */
export const SOA_TITLE = 'Hard copy: statement of account';
export const isSoaRequest = r => !!r && !!r.member_id && String(r.title || '').startsWith(SOA_TITLE);

const num = v => +v || 0;
const isPending = no => /^PENDING/i.test(String(no || ''));

/* member: {full_name, student_no, unit_id}. entries: the student's collection entries. charges: all charges. waivers: [{charge_id}] of this student. */
export function buildStatement({ member, entries = [], charges = [], waivers = [] }) {
  const unit = member?.unit_id || null;
  const mine = charges.filter(c => !c.unit_id || !unit || c.unit_id === unit).sort((a, b) => String(a.created_at || '').localeCompare(String(b.created_at || '')));
  const byId = new Map(charges.map(c => [c.id, c]));
  const counted = entries.filter(e => (e.kind == null || e.kind === 'collection') && ['approved', 'pending'].includes(e.status));
  const waived = new Set(waivers.map(w => w.charge_id));
  const payments = counted.map(e => {
    const c = byId.get(e.charge_id);
    return { at: e.occurred_at, receipt_no: e.confirmed_at && e.receipt_no ? e.receipt_no : null, confirmed: !!e.confirmed_at, for: (c && c.title) || e.purpose || e.category || 'Payment', amount: num(e.amount), fund: e.fund || (c && c.fund) || '', status: e.status };
  }).sort((a, b) => String(b.at || '').localeCompare(String(a.at || '')));
  const paidBy = {};
  counted.forEach(e => { if (e.charge_id) paidBy[e.charge_id] = (paidBy[e.charge_id] || 0) + num(e.amount); });
  const balances = mine.map(c => {
    const w = waived.has(c.id), due = w ? 0 : num(c.amount), paid = paidBy[c.id] || 0;
    return { charge: c.title, due, paid, owed: w ? 0 : Math.max(due - paid, 0), closed: !!c.closed, waived: w };
  });
  return {
    name: member?.full_name || '', student_no: isPending(member?.student_no) ? '' : (member?.student_no || ''),
    payments, balances, owing: balances.filter(b => b.owed > 0),
    paid: payments.filter(p => p.status === 'approved').reduce((a, p) => a + p.amount, 0),
    owe: balances.reduce((a, b) => a + b.owed, 0),
    awaiting: payments.filter(p => p.status === 'pending').length,
  };
}

/* What the Treasurer types when marking the request done. Empty is fine. */
export const cleanNote = v => String(v || '').trim().slice(0, 500) || null;
/* The line the student sees under My requests for an answered request. */
export const answerLine = r => (r && ['granted', 'declined'].includes(r.status) && r.answer_note ? String(r.answer_note) : '');
