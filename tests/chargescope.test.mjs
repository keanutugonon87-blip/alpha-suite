import test from 'node:test';
import assert from 'node:assert/strict';
import { isGlobalRole, canManageCharges, pickClass, newChargeRow, isCollecting, collectStatus, collectedBy, ALL_CLASSES, targetUnits } from '../src/app/chargescope.js';

test('who manages charges', () => {
  assert.equal(canManageCharges({ role: 'treasurer' }, false), true);      // the SAILS Treasurer
  assert.equal(canManageCharges({ role: 'class_treasurer' }, true), false);  // v125: the Class Treasurer only collects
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

test('a collection is a charge the SAILS Treasurer opened (v125)', () => {
  assert.equal(isCollecting({ closed: false, collecting: true }), true);
  assert.equal(isCollecting({ closed: false, collecting: false }), false);   // not opened yet
  assert.equal(isCollecting({ closed: true, collecting: true }), false);     // closed wins
  assert.equal(isCollecting({ closed: false }), true);                        // database before v125 has no such field
  assert.equal(isCollecting(null), false);
  assert.equal(collectStatus({ closed: false, collecting: true }), 'Collecting');
  assert.equal(collectStatus({ closed: false, collecting: false }), 'Not open yet');
  assert.equal(collectStatus({ closed: true, collecting: false }), 'Closed');
});

test('a new charge is opened only when the SAILS Treasurer asks for it', () => {
  const f = { id: 'i', title: 'Shirt', amount: '150', by: 'T' };
  assert.equal(newChargeRow({ ...f, open: true }, true, 'u').collecting, true);
  assert.equal('collecting' in newChargeRow({ ...f, open: false }, true, 'u'), false);
  assert.equal('collecting' in newChargeRow({ ...f, open: true }, false, 'u'), false);   // never from a Class Treasurer's row
});

test('who collected how much on a charge (v126)', () => {
  const r = collectedBy([
    { amount: 50, recorded_by_name: 'Ana', status: 'approved' }, { amount: '50', recorded_by_name: 'Ana', status: 'approved' },
    { amount: 100, recorded_by_name: 'Ben', status: 'approved' }, { amount: 70, recorded_by_name: 'Ben', status: 'voided' },
    { amount: 5, recorded_by_name: null, status: 'approved' }, { amount: 9, recorded_by_name: 'Cy', status: 'rejected' }]);
  assert.deepEqual(r, [{ name: 'Ana', receipts: 2, total: 100 }, { name: 'Ben', receipts: 1, total: 100 }, { name: 'Not recorded', receipts: 1, total: 5 }]);
  assert.deepEqual(collectedBy(null), []);
});

test('"All classes" means every section', () => {
  const sections = [{ id: 'a' }, { id: 'b' }];
  assert.deepEqual(targetUnits(ALL_CLASSES, sections), ['a', 'b']);
  assert.deepEqual(targetUnits('b', sections), ['b']);
  assert.deepEqual(targetUnits('', sections), []);
});
