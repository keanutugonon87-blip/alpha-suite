import test from 'node:test';
import assert from 'node:assert/strict';
import { roleHistory, rolesOverview, eraseConfirmed, settingChanges, settingLabel } from '../src/app/acctlogic.js';

const L = r => ({ mayor: 'Mayor', secretary: 'SAILS Secretary', pending: 'Pending' }[r] || r);
test('role history: newest first, only that person, approval worded as approval', () => {
  const log = [{ user_id: 'u1', old_role: 'pending', new_role: 'secretary', by_name: 'Pres', at: '2026-12-01T00:00:00Z' }, { user_id: 'u2', old_role: 'pending', new_role: 'mayor', by_name: 'Pres', at: '2026-12-02T00:00:00Z' },
    { user_id: 'u1', old_role: 'secretary', new_role: 'mayor', by_name: null, at: '2026-12-05T00:00:00Z' }];
  assert.deepEqual(roleHistory(log, 'u1', L).map(x => x.text), ['Someone changed the role from SAILS Secretary to Mayor', 'Pres approved the account as SAILS Secretary']);
  assert.deepEqual(roleHistory(log, 'nobody', L), []); assert.deepEqual(roleHistory(null, 'u1'), []);
});
test('roles overview keeps roles nobody holds and sorts holders', () => {
  const o = rolesOverview([{ role: 'mayor', full_name: 'Zed' }, { role: 'mayor', full_name: 'Ana' }, { role: 'secretary', email: 'x@y.z' }], ['mayor', 'treasurer', 'secretary'], L, { mayor: 'Full control' });
  assert.deepEqual(o.map(r => [r.role, r.count]), [['mayor', 2], ['treasurer', 0], ['secretary', 1]]);
  assert.deepEqual(o[0].holders, ['Ana', 'Zed']); assert.equal(o[0].info, 'Full control'); assert.deepEqual(o[2].holders, ['x@y.z']); assert.equal(o[1].label, 'treasurer');
});
test('erasing needs the full name typed back', () => {
  const who = { full_name: 'Juan  Dela Cruz' };
  assert.equal(eraseConfirmed('juan dela cruz', who), true); assert.equal(eraseConfirmed('  Juan Dela Cruz ', who), true);
  assert.equal(eraseConfirmed('Juan', who), false); assert.equal(eraseConfirmed('', who), false);
  assert.equal(eraseConfirmed('', { full_name: '' }), false); assert.equal(eraseConfirmed('x', null), false);
});
test('setting changes list the name and who, never the value', () => {
  const a = [{ at: '1', table_name: 'v2_settings', actor_name: 'Pres', action: 'UPDATE', new_row: { key: 'expense_second_approval', value: '5000' } }, { at: '2', table_name: 'v2_entries', action: 'INSERT', new_row: {} }, { at: '3', table_name: 'v2_settings', actor_name: null, action: 'INSERT', new_row: {} }];
  const c = settingChanges(a, settingLabel);
  assert.deepEqual(c.map(x => [x.by, x.key]), [['Pres', 'Second approval amount'], ['the database', 'a setting']]);
  assert.ok(!JSON.stringify(c).includes('5000'));
  assert.equal(settingLabel('some_new_key'), 'some new key');
});

import { signinInfo, suspendedLine, canSuspend } from '../src/app/acctlogic.js';
const NOW = Date.parse('2026-12-28T02:00:00Z'), ISO = d => new Date(NOW - d * 86400000).toISOString();
test('signinInfo: never, recent, newer activity than sign-in, quiet', () => {
  assert.equal(signinInfo(undefined, NOW), null);
  assert.deepEqual(signinInfo({ last_sign_in_at: null, last_active_at: null }, NOW), { text: 'Never signed in', quiet: false, never: true });
  const a = signinInfo({ last_sign_in_at: ISO(20), last_active_at: ISO(0.01) }, NOW);
  assert.match(a.text, /^Last active .*· last sign-in 20 days ago$/); assert.equal(a.quiet, false);
  const b = signinInfo({ last_sign_in_at: ISO(3), last_active_at: ISO(3) }, NOW);
  assert.equal(b.text, 'Last active 3 days ago');
  const c = signinInfo({ last_sign_in_at: ISO(90), last_active_at: null }, NOW);
  assert.equal(c.quiet, true); assert.match(c.text, /3 months ago/);
});
test('suspendedLine and canSuspend', () => {
  assert.equal(suspendedLine({ suspended_at: null }), '');
  assert.equal(suspendedLine({ suspended_at: '2026-12-28', suspended_by_name: 'Pres', suspend_note: 'term ended' }, x => 'on ' + x), 'Suspended on 2026-12-28 by Pres: term ended');
  assert.equal(canSuspend({ user_id: 'a', role: 'secretary' }, 'me'), true);
  assert.equal(canSuspend({ user_id: 'me', role: 'secretary' }, 'me'), false);
  assert.equal(canSuspend({ user_id: 'a', role: 'sails_president' }, 'me'), false);
  assert.equal(canSuspend({ user_id: 'a', role: 'pending' }, 'me'), false);
  assert.equal(canSuspend({ user_id: 'a', role: 'secretary', suspended_at: 'x' }, 'me'), false);
});
