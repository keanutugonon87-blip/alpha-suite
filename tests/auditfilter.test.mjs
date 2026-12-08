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

import { moduleLabel, actionType, ACTION_TYPES, modules, exportRows } from '../src/app/auditfilter.js';
test('module and action type: readable names, and both filters combine with the others', () => {
  assert.equal(moduleLabel('v2_violations'), 'Violations'); assert.equal(moduleLabel('v2_violation_photos'), 'Violations');
  assert.equal(moduleLabel('v2_some_new_table'), 'Some new table'); assert.equal(moduleLabel(null), 'Other');
  assert.deepEqual(['INSERT', 'UPDATE', 'DELETE', 'ACCESS_OK', 'ACCESS_DENIED', 'WHATEVER', null].map(actionType), ['created', 'changed', 'deleted', 'access', 'access', 'other', 'other']);
  assert.deepEqual(ACTION_TYPES.map(a => a[0]), ['all', 'created', 'changed', 'deleted', 'access', 'other']);
  const r = [{ at: '2026-12-05T10:00:00Z', by: 'Ana', what: 'Update', mod: 'Violations', type: 'changed', g: 'records' }, { at: '2026-12-05T11:00:00Z', by: 'Ben', what: 'Delete', mod: 'Violations', type: 'deleted', g: 'records' }, { at: '2026-12-05T12:00:00Z', by: 'Ana', what: 'Update', mod: 'Students', type: 'changed', g: 'records' }];
  assert.equal(filterRows(r, { module: 'Violations' }).length, 2);
  assert.equal(filterRows(r, { type: 'deleted' }).length, 1);
  assert.equal(filterRows(r, { module: 'Violations', type: 'changed', by: 'Ana' }).length, 1);
  assert.equal(filterRows(r, { type: 'all', module: '' }).length, 3);
  assert.equal(filterRows(r, { q: 'students' }).length, 1);   // the module name is searchable
  assert.deepEqual(modules(r), ['Students', 'Violations']);
});
test('Excel rows carry when, who, module, what and detail', () => {
  assert.deepEqual(exportRows([{ at: '2026-12-05T10:00:00Z', by: null, what: 'Change', mod: 'Students' }], x => x.slice(0, 10)), [{ when: '2026-12-05', by: 'the database', module: 'Students', what: 'Change', detail: '' }]);
});
