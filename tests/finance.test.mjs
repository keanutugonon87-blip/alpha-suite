import test from 'node:test';
import assert from 'node:assert/strict';
import { FIN_GROUPS, FIN_INFO, financeLabel, financeGroups, monthStart, monthFigures } from '../src/app/finance.js';

const ALL = ['treasury', 'desk', 'balances', 'batches', 'treqs', 'statements', 'procurement', 'requests', 'fundreq', 'pack'];

test('every Finance screen has a group and a plain description, and the Mayor fund requests are gone', () => {
  const grouped = FIN_GROUPS.flatMap(g => g.ids);
  assert.deepEqual([...grouped].sort(), [...ALL].sort());
  assert.equal(new Set(grouped).size, grouped.length);                 // no screen sits in two groups
  for (const id of ALL) { assert.ok(FIN_INFO[id].name && FIN_INFO[id].what && FIN_INFO[id].when, id); }
  assert.equal('mayorfunds' in FIN_INFO, false);
});
test('groups keep only what the person can open, in order', () => {
  const g = financeGroups(['balances', 'desk', 'treasury']);
  assert.deepEqual(g.map(x => [x.title, x.ids]), [['Collect money', ['desk', 'balances']], ['Books and reports', ['treasury']]]);
  assert.deepEqual(financeGroups([]), []);
});
test('a screen no group names is listed under More, and the Overview is never a group item', () => {
  const g = financeGroups(['fhome', 'desk', 'something-new']);
  assert.deepEqual(g.map(x => [x.title, x.ids]), [['Collect money', ['desk']], ['More', ['something-new']]]);
});
test('labels: plain names in English, the translated label in Bisaya, unknown screens unchanged', () => {
  assert.equal(financeLabel('desk', 'Desk', 'en'), 'Collect payments');
  assert.equal(financeLabel('treasury', 'Treasury', 'en'), 'Ledger');
  assert.equal(financeLabel('desk', 'Desk sa Bisaya', 'ceb'), 'Desk sa Bisaya');
  assert.equal(financeLabel('zzz', 'Zzz', 'en'), 'Zzz');
});
test('this month starts on the 1st in Manila time', () => {
  assert.equal(monthStart(new Date('2027-01-15T10:00:00+08:00')), '2027-01-01T00:00:00+08:00');
  assert.equal(monthStart(new Date('2026-12-31T20:00:00Z')), '2027-01-01T00:00:00+08:00');   // already 1 Jan in Manila
});
test('month figures count approved collections and expenses only', () => {
  const f = monthFigures([
    { kind: 'collection', amount: '500', status: 'approved' }, { kind: 'collection', amount: 250, status: 'approved' },
    { kind: 'expense', amount: '300', status: 'approved' }, { kind: 'expense', amount: 999, status: 'pending' },
    { kind: 'collection', amount: 100, status: 'voided' }, { kind: 'transfer', amount: 5000, status: 'approved' },
  ]);
  assert.deepEqual(f, { collected: 750, spent: 300, net: 450, n: 3 });
  assert.deepEqual(monthFigures(null), { collected: 0, spent: 0, net: 0, n: 0 });
});
