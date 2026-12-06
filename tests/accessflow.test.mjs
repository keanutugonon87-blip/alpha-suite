import { test } from 'node:test';
import assert from 'node:assert/strict';
import { stages, owner, age, isOld } from '../src/app/accessflow.js';

const base = { requested_at: '2026-12-01T00:00:00Z', rules_at: '2026-12-01T00:00:00Z', grandfathered: false };
const st = r => stages(r).map(s => s.state).join(',');

test('a new request waits for the VP Internal', () => {
  const r = { ...base, status: 'pending' };
  assert.equal(st(r), 'done,now,todo,todo');
  assert.match(owner(r), /VP Internal/);
});
test('after the VP step the President is next', () => {
  const r = { ...base, status: 'vpi_ok', vpi_name: 'Ana', vpi_at: '2026-12-02T00:00:00Z' };
  assert.equal(st(r), 'done,done,now,todo');
  assert.equal(owner(r), 'SAILS President');
});
test('direct approval skips the VP step and says so', () => {
  const r = { ...base, status: 'approved', pres_direct: true, pres_name: 'Ben', pres_at: '2026-12-02T00:00:00Z' };
  assert.equal(st(r), 'done,skip,done,done');
  assert.equal(owner(r), '');
});
test('a decline never shows later steps as done', () => {
  const r = { ...base, status: 'denied', denied_at: '2026-12-02T00:00:00Z', denied_by_name: 'Ana' };
  assert.equal(st(r), 'done,stop,todo,todo');
  assert.equal(st({ ...r, vpi_at: '2026-12-01T05:00:00Z' }), 'done,done,stop,todo');
  assert.equal(owner(r), '');
});
test('age in plain words and the 3-day flag', () => {
  const now = Date.parse('2026-12-05T00:00:00Z');
  assert.equal(age('2026-12-04T22:00:00Z', now), '2 hours');
  assert.equal(age('2026-12-01T00:00:00Z', now), '4 days');
  assert.equal(age('garbage', now), '');
  assert.equal(isOld({ ...base, status: 'pending' }, now), true);
  assert.equal(isOld({ ...base, status: 'approved' }, now), false);
});
