import { test } from 'node:test';
import assert from 'node:assert/strict';
import { filterRows, actors, actionLabel } from '../src/app/auditfilter.js';

const rows = [
  { at: '2026-12-05T16:30:00Z', by: 'Ana', what: 'Role changed', detail: 'Ben: pending to secretary', g: 'accounts' },   // 6 Dec 00:30 PH
  { at: '2026-12-05T10:00:00Z', by: 'Ben', what: 'Student access approved', detail: '', g: 'records' },                       // 5 Dec 18:00 PH
  { at: '2026-12-01T01:00:00Z', by: 'Ana', what: 'Inspection opened', detail: 'Room 2', g: 'inspections' },
];
test('group, person and text filters combine', () => {
  assert.equal(filterRows(rows, { group: 'accounts' }).length, 1);
  assert.equal(filterRows(rows, { by: 'Ana' }).length, 2);
  assert.equal(filterRows(rows, { by: 'Ana', q: 'room' }).length, 1);
});
test('dates are whole days in Philippine time, both ends inclusive', () => {
  assert.deepEqual(filterRows(rows, { from: '2026-12-06', to: '2026-12-06' }).map(r => r.what), ['Role changed']);
  assert.equal(filterRows(rows, { from: '2026-12-05', to: '2026-12-05' }).length, 1);
  assert.equal(filterRows(rows, { from: '2026-12-01', to: '2026-12-06' }).length, 3);
});
test('bad dates are ignored, not applied', () => {
  assert.equal(filterRows(rows, { from: 'nonsense', to: '' }).length, 3);
});
test('actors are unique and sorted; action labels are readable', () => {
  assert.deepEqual(actors(rows), ['Ana', 'Ben']);
  assert.equal(actionLabel('ACCESS_OK', 'v2_access'), 'Student access approved');
  assert.equal(actionLabel('UPDATE', 'v2_office_records'), 'Update · office records');
});
