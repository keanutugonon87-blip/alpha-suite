import test from 'node:test';
import assert from 'node:assert/strict';
import { stageOf, isFinding, attribute, summarize, lasted, versus, buildReports, statusWord, exportRows } from '../src/app/inspreport.js';

const I = (id, opened, closed, extra = {}) => ({ id, status: closed ? 'closed' : 'open', opened_at: opened, closed_at: closed || null, note: 'n', ...extra });
const V = (id, at, o = {}) => ({ id, created_at: at, status: 'pending', member_id: 'm1', name: 'Juan', room: 'A1', title: 'Haircut', excused: false, ...o });
const NOW = Date.parse('2026-12-20T00:00:00Z');

test('which statuses are real findings', () => {
  assert.equal(stageOf('pending'), 'open'); assert.equal(stageOf('resolve_requested'), 'requested');
  assert.equal(stageOf('resolve_forwarded'), 'forwarded'); assert.equal(stageOf('resolved'), 'resolved');
  assert.equal(stageOf('awaiting_approval'), null); assert.equal(stageOf('rejected'), null);
  assert.equal(isFinding({ status: 'pending' }), true); assert.equal(isFinding({ status: 'rejected' }), false);
});

test('a violation belongs to the inspection that was open when it was recorded', () => {
  const a = I('a', '2026-11-01T00:00:00Z', '2026-11-02T00:00:00Z'), b = I('b', '2026-12-01T00:00:00Z', null);
  const items = [V('1', '2026-11-01T05:00:00Z'), V('2', '2026-11-03T00:00:00Z'), V('3', '2026-12-05T00:00:00Z'), V('4', '2026-10-01T00:00:00Z'), V('5', 'garbage')];
  const r = attribute([a, b], items, NOW);
  assert.deepEqual(r.by.a.map(x => x.id), ['1']);
  assert.deepEqual(r.by.b.map(x => x.id), ['3']);        // still open: runs up to now
  assert.deepEqual(r.outside.map(x => x.id).sort(), ['2', '4', '5']);
  assert.deepEqual(attribute([], items).outside.length, 5);
});

test('summary counts findings, students, requirements, rooms and corrective-action stages', () => {
  const items = [
    V('1', 'x', { title: 'Haircut' }), V('2', 'x', { title: 'Haircut', member_id: 'm2', room: 'B2', status: 'resolved' }),
    V('3', 'x', { title: 'Nails', member_id: 'm2', room: 'B2', status: 'resolve_requested' }), V('4', 'x', { title: 'Belt', status: 'resolve_forwarded', excused: true }),
    V('5', 'x', { status: 'awaiting_approval' }), V('6', 'x', { status: 'rejected' }),
  ];
  const s = summarize(items);
  assert.equal(s.total, 4); assert.equal(s.students, 2);
  assert.deepEqual(s.stages, { open: 1, requested: 1, forwarded: 1, resolved: 1 });
  assert.equal(s.resolvedPct, 25); assert.equal(s.excused, 1); assert.equal(s.waitingApproval, 1); assert.equal(s.rejected, 1);
  assert.deepEqual(s.byRequirement.map(x => [x.title, x.n]), [['Haircut', 2], ['Belt', 1], ['Nails', 1]]);
  assert.deepEqual(s.byRoom, [{ room: 'A1', n: 2, students: 1 }, { room: 'B2', n: 2, students: 1 }]);
});

test('an empty inspection is zero, not an error', () => {
  const s = summarize([]);
  assert.equal(s.total, 0); assert.equal(s.resolvedPct, 0); assert.deepEqual(s.byRequirement, []); assert.deepEqual(s.byRoom, []);
});

test('how long an inspection lasted', () => {
  assert.equal(lasted(I('a', '2026-12-01T00:00:00Z', '2026-12-01T00:20:00Z')), '20 minutes');
  assert.equal(lasted(I('a', '2026-12-01T00:00:00Z', '2026-12-01T01:00:00Z')), '1 hour');
  assert.equal(lasted(I('a', '2026-12-01T00:00:00Z', '2026-12-01T05:00:00Z')), '5 hours');
  assert.equal(lasted(I('a', '2026-11-08T21:00:00Z', '2026-11-30T00:48:00Z')), '21 days');
  assert.equal(lasted(I('a', '2026-12-19T00:00:00Z', null), NOW), '24 hours');   // still open: counts up to now
  assert.equal(lasted({ opened_at: 'bad' }), '');
});

test('comparison with the previous inspection', () => {
  assert.equal(versus({ total: 5 }, null), '');
  assert.equal(versus({ total: 5 }, { total: 5 }), 'Same number of findings as the previous inspection');
  assert.equal(versus({ total: 7 }, { total: 4 }), '3 findings more than the previous inspection');
  assert.equal(versus({ total: 3 }, { total: 4 }), '1 finding fewer than the previous inspection');
});

test('reports come newest first, with the previous one for comparison and the leftover violations apart', () => {
  const a = I('a', '2026-11-01T00:00:00Z', '2026-11-02T00:00:00Z'), b = I('b', '2026-12-01T00:00:00Z', '2026-12-02T00:00:00Z');
  const items = [V('1', '2026-11-01T05:00:00Z'), V('2', '2026-12-01T05:00:00Z'), V('3', '2026-12-01T06:00:00Z'), V('4', '2026-10-01T00:00:00Z')];
  const r = buildReports([a, b], items, NOW);
  assert.deepEqual(r.reports.map(x => x.insp.id), ['b', 'a']);
  assert.equal(r.reports[0].sum.total, 2); assert.equal(r.reports[1].sum.total, 1);
  assert.equal(r.reports[0].versus, '1 finding more than the previous inspection'); assert.equal(r.reports[1].versus, '');
  assert.equal(r.outside.length, 1); assert.equal(r.outsideSum.total, 1);
  assert.equal(r.reports[0].open, false);
  assert.equal(buildReports([], [], NOW).reports.length, 0);
  const open = buildReports([a, I('c', '2026-12-10T00:00:00Z', null)], [V('9', '2026-12-10T01:00:00Z')], NOW).reports[0];
  assert.equal(open.open, true); assert.equal(open.versus, '');   // no comparison while it is still open
});

test('Excel rows list findings only, newest first, in plain words', () => {
  const rows = exportRows([V('1', '2026-12-01T00:00:00Z'), V('2', '2026-12-02T00:00:00Z', { status: 'resolved', excused: true }), V('3', '2026-12-03T00:00:00Z', { status: 'rejected' })], x => x.slice(0, 10));
  assert.deepEqual(rows.map(r => [r.date, r.status, r.excused]), [['2026-12-02', 'Resolved', 'Yes'], ['2026-12-01', 'Open', '']]);
  assert.equal(statusWord('awaiting_approval'), 'Waiting for approval');
});

test('findings past their due date are counted and shown in the Excel rows', () => {
  const a = I('a', '2026-12-01T00:00:00Z', '2026-12-02T00:00:00Z');
  const items = [V('1', '2026-12-01T05:00:00Z', { due_on: '2026-12-10', assigned_name: 'Ana Cruz', note: 'Hair too long' }), V('2', '2026-12-01T06:00:00Z', { due_on: '2026-12-10', status: 'resolved' }), V('3', '2026-12-01T07:00:00Z', { due_on: '2026-12-30' })];
  const r = buildReports([a], items, NOW);   // NOW is 20 Dec 2026
  assert.equal(r.reports[0].sum.overdue, 1);   // resolved and future-dated ones do not count
  assert.equal(summarize(items).overdue, 0);   // no date given: nothing to compare
  const row = exportRows(items, x => x.slice(0, 10), x => 'due ' + x.slice(5)).find(x => x.name === 'Juan' && x.note);
  assert.deepEqual([row.note, row.responsible, row.due], ['Hair too long', 'Ana Cruz', 'due 12-10']);
  assert.deepEqual(exportRows([V('9', '2026-12-01T00:00:00Z')], x => x).map(x => [x.note, x.responsible, x.due]), [['', '', '']]);
});
