import test from 'node:test';
import assert from 'node:assert/strict';
import { byCategory, candidates, attendance, buildReport, summaryLines, hasReport } from '../src/app/eventreport.js';

const lines = [
  { id: 'a', date: '2026-12-10', payee: 'Juan Secret Supplier', category: 'Snacks / Food', purpose: 'Pancit for Maria Santos', amount: 1200.5, receipt: true },
  { id: 'b', date: '2026-12-10', payee: 'Print Shop of Pedro', category: 'Printing', purpose: 'Tarpaulin', amount: 800, receipt: false },
  { id: 'c', date: '2026-12-10', payee: 'Pedro again', category: 'Snacks / Food', purpose: 'Water', amount: 300, receipt: true },
];
const req = { req_no: 'FBR-2026-007', title: 'Intramurals Day', category: 'Event Expenses', activity_date: '2026-12-10', total: 3000 };
const liq = { status: 'approved', lines, actual: 2300.5, cash_returned: 699.5, audit_opinion: null, remarks: 'Paid by Maria Santos' };

test('byCategory totals and orders, drops payee text', () => {
  const c = byCategory(lines);
  assert.deepEqual(c, [{ category: 'Snacks / Food', total: 1500.5, count: 2 }, { category: 'Printing', total: 800, count: 1 }]);
  assert.deepEqual(byCategory(null), []);
  assert.equal(byCategory([{ amount: 5 }])[0].category, 'Other');
});

test('report never carries a payee, purpose, remark or name', () => {
  const r = buildReport({ req, liq, fundName: 'General fund' });
  const text = JSON.stringify(r) + summaryLines(r).join(' ');
  for (const bad of ['Secret', 'Pedro', 'Maria', 'Pancit', 'Tarpaulin', 'Water', 'payee', 'remarks']) assert.ok(!text.includes(bad), bad);
});

test('budget figures: spent, unspent, returned, final', () => {
  const r = buildReport({ req, liq });
  assert.equal(r.final, true); assert.equal(r.state, 'final');
  assert.deepEqual(r.budget, { requested: 3000, spent: 2300.5, returned: 699.5, unspent: 699.5, over: false, overBy: 0 });
  assert.deepEqual(r.receipts, { total: 3, with: 2 });
});

test('over budget is stated, not hidden', () => {
  const r = buildReport({ req: { ...req, total: 2000 }, liq });
  assert.equal(r.budget.over, true); assert.equal(r.budget.overBy, 300.5);
  assert.ok(summaryLines(r).some(s => s.includes('over the approved amount')));
});

test('no liquidation, or a draft, gives no spent figure and says so', () => {
  for (const l of [null, { status: 'draft', lines: [], actual: 0, cash_returned: 0 }]) {
    assert.equal(hasReport(l), false);
    const r = buildReport({ req, liq: l });
    assert.equal(r.state, 'none'); assert.equal(r.budget.spent, null); assert.equal(r.budget.unspent, null);
    assert.match(summaryLines(r)[0], /not been sent yet/);
  }
});

test('a sent but undecided report is marked for review, not final', () => {
  const r = buildReport({ req, liq: { ...liq, status: 'submitted' } });
  assert.equal(r.final, false); assert.equal(r.state, 'review');
});

test('candidates: only events, within 3 days, closest first', () => {
  const ev = [
    { id: 1, title: 'B', kind: 'event', event_date: '2026-12-12' }, { id: 2, title: 'A', kind: 'event', event_date: '2026-12-10' },
    { id: 3, title: 'Flag', kind: 'flag', event_date: '2026-12-10' }, { id: 4, title: 'Far', kind: 'event', event_date: '2026-12-20' },
    { id: 5, title: 'C', kind: 'event', event_date: '2026-12-09' }];
  assert.deepEqual(candidates(ev, '2026-12-10').map(e => e.id), [2, 5, 1]);
  assert.deepEqual(candidates(ev, null), []);
  assert.deepEqual(candidates(null, '2026-12-10'), []);
});

test('attendance counts people once and gives no names', () => {
  const a = attendance([{ member_id: 'x', kind: 'in' }, { member_id: 'x', kind: 'in' }, { member_id: 'y', kind: 'in' }, { member_id: 'z', kind: 'out' }], 4);
  assert.deepEqual(a, { present: 2, members: 4, rate: 50 });
  assert.equal(attendance([], 0).rate, null);
  assert.equal(attendance([{ member_id: 'a', kind: 'in' }], 0).rate, null);
});

test('attendance is attached only when an event is chosen', () => {
  const ev = { title: 'Intramurals', event_date: '2026-12-10' };
  assert.equal(buildReport({ req, liq }).attendance, null);
  const r = buildReport({ req, liq, event: ev, att: { present: 20, members: 31, rate: 65 } });
  assert.equal(r.attendance.present, 20);
  assert.ok(summaryLines(r).some(s => s.includes('20 of 31 members')));
});
