import { test } from 'node:test';
import assert from 'node:assert/strict';
import { amounts, stage, daysWaiting, waitText, sortQueue, exportRows, EXPORT_COLUMNS, missingForSend } from '../src/app/fundtrail.js';

const req = (o = {}) => ({ id: 'r1', req_no: 'FBR-2026-001', title: 'Sports Fest', total: '1000', status: 'approved', category: 'Supplies', fund: 'sails', ...o });

test('four amounts stay separate', () => {
  const a = amounts(req(), null, [{ amount: 400 }, { amount: '300.50' }]);
  assert.equal(a.requested, 1000); assert.equal(a.approved, 1000); assert.equal(a.released, 700.5);
  assert.equal(a.liquidated, null); assert.equal(a.toRelease, 299.5);
});
test('approved is zero until the President approves', () => {
  for (const s of ['draft', 'submitted', 'returned']) assert.equal(amounts(req({ status: s })).approved, 0);
  assert.equal(amounts(req({ status: 'filed' })).approved, 1000);
});
test('released is unknown (null), not zero, when nothing is tracked', () => {
  assert.equal(amounts(req(), null, null).released, null);
  assert.equal(amounts(req(), null, []).released, 0);
  assert.equal(amounts(req(), null, null).toRelease, null);
});
test('liquidated counts only after the President approves the report', () => {
  assert.equal(amounts(req(), { status: 'draft', actual: 900, cash_returned: 100 }).liquidated, null);
  assert.equal(amounts(req(), { status: 'submitted', actual: 900, cash_returned: 100 }).liquidated, null);
  const a = amounts(req(), { status: 'approved', actual: 900, cash_returned: 100 }, [{ amount: 1000 }]);
  assert.equal(a.liquidated, 900); assert.equal(a.returned, 100); assert.equal(a.unaccounted, 0);
});
test('unaccounted shows cash released but neither spent nor returned', () => {
  const a = amounts(req(), { status: 'audited', actual: 800, cash_returned: 50 }, [{ amount: 1000 }]);
  assert.equal(a.unaccounted, 150);
});
test('rounding to centavos', () => {
  assert.equal(amounts(req(), null, [{ amount: 0.1 }, { amount: 0.2 }]).released, 0.3);
});
test('stage follows the request, then the liquidation', () => {
  assert.equal(stage(req({ status: 'draft' })).owner, 'SAILS Treasurer');
  assert.equal(stage(req({ status: 'submitted' })).label, 'Waiting for the President');
  assert.equal(stage(req({ status: 'approved' })).owner, 'SAILS Secretary');
  assert.equal(stage(req({ status: 'filed' })).label, 'Needs a liquidation report');
  assert.equal(stage(req({ status: 'filed' }), { status: 'submitted' }).owner, 'President');
  assert.equal(stage(req({ status: 'filed' }), { status: 'approved' }).owner, 'SAILS Auditor');
  assert.equal(stage(req({ status: 'filed' }), { status: 'audited' }).owner, 'SAILS Secretary');
  assert.equal(stage(req({ status: 'filed' }), { status: 'returned' }).owner, 'SAILS Treasurer');
  const done = stage(req({ status: 'filed' }), { status: 'filed', filed_at: '2026-12-01T00:00:00Z' });
  assert.equal(done.done, true); assert.equal(done.label, 'Complete');
});
test('days waiting count Philippine calendar days', () => {
  const now = new Date('2026-12-06T02:00:00Z');   // 10 AM in Manila
  assert.equal(daysWaiting('2026-12-06T00:30:00Z', now), 0);
  assert.equal(daysWaiting('2026-12-05T23:00:00Z', now), 0);   // 7 AM on 6 Dec in Manila
  assert.equal(daysWaiting('2026-12-05T10:00:00Z', now), 1);
  assert.equal(daysWaiting('2026-12-01T10:00:00Z', now), 5);
  assert.equal(daysWaiting('2026-12-09T10:00:00Z', now), 0);   // never negative
  assert.equal(daysWaiting(null, now), null);
  assert.equal(waitText(0), 'since today'); assert.equal(waitText(1), '1 day'); assert.equal(waitText(4), '4 days'); assert.equal(waitText(4, true), '');
});
test('queue puts my items first, then the longest waiting', () => {
  const now = new Date('2026-12-06T02:00:00Z');
  const rows = [
    { req: req({ id: 'a', status: 'submitted', prepared_at: '2026-12-05T01:00:00Z' }) },
    { req: req({ id: 'b', status: 'submitted', prepared_at: '2026-12-01T01:00:00Z' }) },
    { req: req({ id: 'c', status: 'submitted', prepared_at: '2026-11-20T01:00:00Z' }) },
  ];
  const mine = r => r.req.id !== 'c';
  assert.deepEqual(sortQueue(rows, mine, now).map(r => r.req.id), ['b', 'a', 'c']);
  const withDone = [{ req: req({ id: 'old', status: 'filed', filed_at: '2026-10-01T00:00:00Z' }), liq: { status: 'filed', filed_at: '2026-10-01T00:00:00Z' } }, ...rows];
  assert.equal(sortQueue(withDone, () => false, now).at(-1).req.id, 'old');   // complete requests sit at the bottom
});
test('export rows leave untracked amounts empty and use Philippine dates', () => {
  const r = req({ id: 'r9', prepared_by_name: 'Ana', prepared_at: '2026-12-01T17:00:00Z', decided_at: '2026-12-03T01:00:00Z' });
  const rows = exportRows([r], [{ request_id: 'r9', status: 'approved', actual: 900, cash_returned: 100, audit_opinion: null }], null, f => 'Fund ' + f, new Date('2026-12-06T02:00:00Z'));
  const get = label => EXPORT_COLUMNS.find(c => c[0] === label)[1](rows[0]);
  assert.equal(get('Released'), ''); assert.equal(get('Liquidated'), 900); assert.equal(get('Unaccounted'), '');
  assert.equal(get('Prepared on'), '2026-12-02');   // 1 AM on 2 Dec in Manila
  assert.equal(get('Fund'), 'Fund sails'); assert.equal(get('Waiting for'), 'SAILS Auditor');
  const tracked = exportRows([r], [], [{ request_id: 'r9', amount: 250 }]);
  assert.equal(EXPORT_COLUMNS.find(c => c[0] === 'Released')[1](tracked[0]), 250);
});
test('what is required before sending', () => {
  assert.deepEqual(missingForSend({ title: 'X', purpose: 'Y', activity_date: '2026-12-20', items: [{ item: 'a', qty: 1, unit: 5 }] }), []);
  assert.equal(missingForSend({ title: '', purpose: '', activity_date: '', items: [] }).length, 4);
  assert.match(missingForSend({ title: 'X', purpose: 'Y', activity_date: '2026-12-20', items: [{ item: 'a', qty: 0, unit: 5 }] })[0], /item/);
});
