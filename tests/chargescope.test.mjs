import test from 'node:test';
import assert from 'node:assert/strict';
import { isGlobalRole, canManageCharges, pickClass, newChargeRow } from '../src/app/chargescope.js';

test('who manages charges', () => {
  assert.equal(canManageCharges({ role: 'treasurer' }, false), true);      // the SAILS Treasurer
  assert.equal(canManageCharges({ role: 'class_treasurer' }, true), true);  // the Class Treasurer (ctx.collects)
  for (const role of ['mayor', 'vp_internal', 'vp_external', 'secretary', 'auditor', 'pio', 'marshall']) assert.equal(canManageCharges({ role }, false), false, role);
  assert.equal(canManageCharges(null, false), false);
});
test('who picks a class', () => {
  assert.equal(isGlobalRole({ role: 'treasurer' }), true);
  assert.equal(isGlobalRole({ role: 'mayor', real: 'sails_president' }), true);
  assert.equal(isGlobalRole({ role: 'class_treasurer' }), false);
  assert.equal(isGlobalRole({ role: 'mayor' }), false);   // a Class Mayor stays in the own class
  assert.equal(isGlobalRole(null), false);
});
test('pickClass keeps the saved class, else 1-Alpha, else the first', () => {
  const u = [{ id: 'b', name: '1-Bravo' }, { id: 'a', name: '1-Alpha' }];
  assert.equal(pickClass(u, 'b'), 'b'); assert.equal(pickClass(u, 'gone'), 'a'); assert.equal(pickClass(u, ''), 'a');
  assert.equal(pickClass([{ id: 'x', name: '2-Delta' }], ''), 'x'); assert.equal(pickClass([], 'a'), ''); assert.equal(pickClass(null, 'a'), '');
});
test('a SAILS officer saves the chosen class; a Class Treasurer does not send one', () => {
  const f = { id: 'i', title: '  Shirt ', amount: '150', due: '', fund: '', category: '', by: 'T' };
  assert.deepEqual(newChargeRow(f, true, 'u-bravo'), { id: 'i', title: 'Shirt', amount: 150, due_on: null, fund: null, category: 'Contribution', created_by_name: 'T', unit_id: 'u-bravo' });
  assert.equal('unit_id' in newChargeRow(f, false, 'u-bravo'), false);
});
