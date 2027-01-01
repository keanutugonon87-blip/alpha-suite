import test from 'node:test';
import assert from 'node:assert/strict';
import { SOA_TITLE, isSoaRequest, buildStatement, cleanNote, answerLine } from '../src/app/soa.js';

const member = { full_name: 'Ana Reyes', student_no: '2026-0101', unit_id: 'alpha' };
const charges = [
  { id: 'c1', title: 'Siglakas', amount: '600', fund: 'class', closed: true, unit_id: 'alpha', created_at: '2026-10-01' },
  { id: 'c2', title: 'Party', amount: '300', fund: 'class', closed: false, unit_id: 'alpha', created_at: '2026-11-01' },
  { id: 'c3', title: 'Bravo shirt', amount: '150', closed: false, unit_id: 'bravo', created_at: '2026-11-02' },
];
const e = (o) => ({ kind: 'collection', status: 'approved', ...o });

test('which requests can be printed', () => {
  assert.equal(isSoaRequest({ title: SOA_TITLE, member_id: 'm1' }), true);
  assert.equal(isSoaRequest({ title: SOA_TITLE + ' (2)', member_id: 'm1' }), true);
  assert.equal(isSoaRequest({ title: SOA_TITLE }), false);                       // no student attached
  assert.equal(isSoaRequest({ title: 'Receipt for Siglakas', member_id: 'm1' }), false);
  assert.equal(isSoaRequest(null), false);
});

test('payments, balances and totals', () => {
  const s = buildStatement({ member, charges, waivers: [], entries: [
    e({ charge_id: 'c1', amount: '600', occurred_at: '2026-10-05', receipt_no: 'R-1', confirmed_at: '2026-10-06' }),
    e({ charge_id: 'c2', amount: '100', occurred_at: '2026-11-10', receipt_no: 'R-2' }),
    e({ charge_id: 'c2', amount: '50', occurred_at: '2026-11-12', status: 'pending' }),
    e({ charge_id: 'c2', amount: '999', occurred_at: '2026-11-13', status: 'rejected' }),
  ] });
  assert.equal(s.payments.length, 3);                                   // rejected payments are not shown
  assert.equal(s.payments[0].at, '2026-11-12');                         // newest first
  assert.equal(s.payments[2].receipt_no, 'R-1');
  assert.equal(s.payments[1].receipt_no, null);                         // no receipt number until the SAILS Treasurer confirms
  assert.equal(s.paid, 700);                                            // approved only
  assert.equal(s.awaiting, 1);
  assert.deepEqual(s.balances.map(b => [b.charge, b.due, b.paid, b.owed]), [['Siglakas', 600, 600, 0], ['Party', 300, 150, 150]]);
  assert.equal(s.owe, 150);
  assert.deepEqual(s.owing.map(b => b.charge), ['Party']);
});

test('only the student’s own class charges count', () => {
  const s = buildStatement({ member, charges, entries: [], waivers: [] });
  assert.equal(s.balances.some(b => b.charge === 'Bravo shirt'), false);
  assert.equal(s.owe, 900);
});

test('a waived charge is owed by nobody', () => {
  const s = buildStatement({ member, charges, entries: [], waivers: [{ charge_id: 'c2' }] });
  assert.equal(s.owe, 600);
  assert.equal(s.balances.find(b => b.charge === 'Party').waived, true);
});

test('overpaying never shows a negative balance', () => {
  const s = buildStatement({ member, charges, waivers: [], entries: [e({ charge_id: 'c2', amount: '500', occurred_at: '2026-11-10' })] });
  assert.equal(s.balances.find(b => b.charge === 'Party').owed, 0);
});

test('a placeholder student number is left off', () => {
  assert.equal(buildStatement({ member: { ...member, student_no: 'PENDING-123' }, charges: [], entries: [] }).student_no, '');
  assert.equal(buildStatement({ member, charges: [], entries: [] }).student_no, '2026-0101');
});

test('the note the student sees', () => {
  assert.equal(cleanNote('  Collect at the desk  '), 'Collect at the desk');
  assert.equal(cleanNote('   '), null);
  assert.equal(cleanNote(null), null);
  assert.equal(cleanNote('x'.repeat(900)).length, 500);
  assert.equal(answerLine({ status: 'granted', answer_note: 'Collect Monday' }), 'Collect Monday');
  assert.equal(answerLine({ status: 'open', answer_note: 'Collect Monday' }), '');
  assert.equal(answerLine({ status: 'granted', answer_note: null }), '');
});
