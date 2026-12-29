import test from 'node:test';
import assert from 'node:assert/strict';
import { isRequirement, checkable, hasChecklist, requirementsFor, pickedRequirements, checkRow, describeTotals, namesByClass, classRows, requirementRows, needsV120 } from '../src/app/inspchecklist.js';

const S = [
  { id: 's1', title: 'Haircut', active: true }, { id: 's2', title: 'Nails', active: true }, { id: 's3', title: 'Belt', active: true },
  { id: 'a1', title: 'Flag Ceremony', active: true }, { id: 'a2', title: 'Event Log In / Log Out', active: true },
  { id: 't1', title: 'Tardy', kind: 'tardy', active: true }, { id: 'x1', title: 'Old rule', active: false },
];

test('only grooming and uniform standards are requirements', () => {
  assert.deepEqual(checkable(S).map(s => s.id), ['s1', 's2', 's3']);
  assert.equal(isRequirement(S[3]), false); assert.equal(isRequirement(S[5]), false); assert.equal(isRequirement(S[6]), false); assert.equal(isRequirement(null), false);
});

test('an inspection with no list checks every requirement; one with a list keeps its order', () => {
  assert.equal(hasChecklist({ requirements: null }), false); assert.equal(hasChecklist({ requirements: [] }), false); assert.equal(hasChecklist({ requirements: ['s2'] }), true);
  assert.deepEqual(requirementsFor({ requirements: null }, S).map(s => s.id), ['s1', 's2', 's3']);
  assert.deepEqual(requirementsFor(null, S).map(s => s.id), ['s1', 's2', 's3']);
  assert.deepEqual(requirementsFor({ requirements: ['s3', 's1'] }, S).map(s => s.id), ['s3', 's1']);
  assert.deepEqual(requirementsFor({ requirements: ['s3', 'gone'] }, S).map(s => s.id), ['s3']);
});

test('the picked list drops repeats, attendance standards and unknown ids', () => {
  assert.deepEqual(pickedRequirements(['s1', 's1', 'a1', 'zz', 's3'], S), ['s1', 's3']);
  assert.deepEqual(pickedRequirements([], S), []);
});

test('the saved row holds each failed requirement once', () => {
  assert.deepEqual(checkRow({ id: 'c1', inspectionId: 'i1', memberId: 'm1', failed: ['s1', 's1', 's2'] }), { id: 'c1', inspection_id: 'i1', member_id: 'm1', failed: ['s1', 's2'] });
  assert.deepEqual(checkRow({ id: 'c2', inspectionId: 'i1', memberId: 'm2', at: '2026-12-28T01:00:00Z' }), { id: 'c2', inspection_id: 'i1', member_id: 'm2', failed: [], checked_at: '2026-12-28T01:00:00Z' });
});

const T = { requirements: ['s1', 's2', 'gone'], classes: [
  { unit_id: 'u1', unit: '1-Alpha', students: 30, checked: 20, passed: 12, failed_by: { s1: 5, s2: 4 } },
  { unit_id: 'u2', unit: '1-Bravo', students: 0, checked: 0, passed: 0, failed_by: {} },
  { unit_id: 'u3', unit: '1-Charlie', students: 10, checked: 5, passed: 5, failed_by: {} }] };

test('totals become coverage and pass rates per class and per requirement', () => {
  const d = describeTotals(T, S);
  assert.equal(d.hasList, true);
  assert.deepEqual(d.all, { students: 40, checked: 25, passed: 17, coveragePct: 63, passPct: 68 });
  const a = d.classes[0]; assert.equal(a.coveragePct, 67); assert.equal(a.passPct, 60); assert.equal(a.failedStudents, 8);
  assert.equal(d.classes[1].coveragePct, null); assert.equal(d.classes[1].passPct, null);
  assert.deepEqual(d.byRequirement.map(r => [r.title, r.checked, r.failed, r.passed, r.passPct]), [['Haircut', 25, 5, 20, 80], ['Nails', 25, 4, 21, 84], ['Requirement no longer listed', 25, 0, 25, 100]]);
});

test('totals with no list or nothing checked do not divide by zero', () => {
  const d = describeTotals({ requirements: null, classes: [] }, S);
  assert.equal(d.hasList, false); assert.equal(d.all.coveragePct, null); assert.equal(d.all.passPct, null); assert.deepEqual(d.byRequirement, []);
  const e = describeTotals(null, S); assert.equal(e.classes.length, 0);
  const z = describeTotals({ requirements: ['s1'], classes: [{ unit: 'x', students: 5, checked: 0, passed: 0, failed_by: {} }] }, S);
  assert.equal(z.byRequirement[0].passPct, null);
});

test('names list puts students who failed first, then sorts by name', () => {
  const members = [{ id: 'm1', full_name: 'Zed', student_no: '1' }, { id: 'm2', full_name: 'Ana', student_no: '2' }, { id: 'm3', full_name: 'Bea', student_no: '3' }];
  const checks = [{ member_id: 'm1', unit_id: 'u1', failed: [] }, { member_id: 'm2', unit_id: 'u1', failed: [] }, { member_id: 'm3', unit_id: 'u1', failed: ['s1', 'gone'], checked_by_name: 'Mayor' }];
  const g = namesByClass(checks, members, S);
  assert.deepEqual(g.u1.map(x => x.name), ['Bea', 'Ana', 'Zed']);
  assert.deepEqual(g.u1[0].failed, ['Haircut', 'Requirement no longer listed']); assert.equal(g.u1[0].ok, false); assert.equal(g.u1[1].ok, true);
});

test('excel rows show percentages', () => {
  const d = describeTotals(T, S);
  assert.deepEqual(classRows(d)[0], { unit: '1-Alpha', students: 30, checked: 20, cov: '67%', passed: 12, failed: 8, pass: '60%' });
  assert.equal(classRows(d)[1].cov, ''); assert.deepEqual(requirementRows(d)[0], { title: 'Haircut', checked: 25, passed: 20, failed: 5, pass: '80%' });
});

test('a missing v120 piece is recognised, other errors are not', () => {
  assert.equal(needsV120({ message: 'relation "public.v2_inspection_checks" does not exist' }), true);
  assert.equal(needsV120({ message: 'Could not find the function public.v2_inspection_open(p_note, p_requirements) in the schema cache' }), true);
  assert.equal(needsV120({ code: '42P01' }), true);
  assert.equal(needsV120({ message: 'Inspection is closed. Checks are saved only while the SAILS General Marshal has an inspection open' }), false);
  assert.equal(needsV120({ message: 'That student was already checked in this inspection' }), false);
  assert.equal(needsV120({ message: 'Choose the requirements from the standards list' }), false);
  assert.equal(needsV120({ message: 'column v2_inspections.requirements does not exist' }), true);
  assert.equal(needsV120(null), false);
});
