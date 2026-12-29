import test from 'node:test';
import assert from 'node:assert/strict';
import { cleanTerm, searchable, matchScreens, shapeStudents, shapeOfficers, yearChip, yearShort } from '../src/app/searchlogic.js';

test('the search term is cleaned for the database filter', () => {
  assert.equal(cleanTerm('  Juan,  dela (cruz)%  '), 'Juan dela cruz');
  assert.equal(cleanTerm('a*b"c\'d\\e_f'), 'a b c d e f');
  assert.equal(cleanTerm(null), ''); assert.equal(cleanTerm('x'.repeat(200)).length, 60);
  assert.equal(searchable('a'), false); assert.equal(searchable(' a '), false); assert.equal(searchable('ju'), true); assert.equal(searchable('%%'), false);
});

const TABS = [{ id: 'students', label: 'Students' }, { id: 'balances', label: 'Balances' }, { id: 'office', label: 'Desk' }, { id: 'desk', label: 'Desk' },
  { id: 'reqlog', label: 'Request log' }, { id: 'helplog', label: 'Help Desk' }, { id: 'tickets', label: 'Tickets' }, { id: 'student-access', label: 'Student access' }];

test('screens: starts-with, then word start, then contains; no duplicates; short terms find nothing', () => {
  assert.deepEqual(matchScreens(TABS, 'stud').map(x => x.id), ['student-access', 'students']);
  assert.deepEqual(matchScreens(TABS, 'desk').map(x => x.id), ['office', 'desk', 'helplog']);
  assert.deepEqual(matchScreens(TABS, 'log').map(x => x.id), ['reqlog']);
  assert.deepEqual(matchScreens(TABS, 'ances').map(x => x.id), ['balances']);
  assert.deepEqual(matchScreens(TABS, 'b'), []); assert.deepEqual(matchScreens(null, 'stud'), []);
  assert.equal(matchScreens(TABS, 'es', 2).length, 2);
});

test('students and officers are shaped for the list', () => {
  assert.deepEqual(shapeStudents([{ id: 'm1', full_name: 'Ana Reyes', student_no: '28-001', unit_id: 'u1', status: 'active' }, { id: 'm2', full_name: 'Ben', student_no: '28-002', unit_id: 'u9', status: 'inactive' }], { u1: '1-Alpha' }),
    [{ id: 'm1', name: 'Ana Reyes', sub: '28-001 · 1-Alpha' }, { id: 'm2', name: 'Ben', sub: '28-002 · inactive' }]);
  assert.deepEqual(shapeOfficers([{ id: 'o1', full_name: 'Juan', position: 'SAILS President' }, { id: 'o2', full_name: 'Mia' }]), [{ id: 'o1', name: 'Juan', sub: 'SAILS President' }, { id: 'o2', name: 'Mia', sub: '' }]);
  assert.deepEqual(shapeStudents(null), []);
});

test('the year chip shows only a proper school year', () => {
  assert.equal(yearChip('2026–2027'), 'A.Y. 2026–2027'); assert.equal(yearShort('2026–2027'), 'A.Y. 26–27');
  for (const bad of ['', null, undefined, '2026-2027', 'A.Y. 2026–2027', '26–27', ' ']) { assert.equal(yearChip(bad), ''); assert.equal(yearShort(bad), ''); }
  assert.equal(yearChip(' 2027–2028 '), 'A.Y. 2027–2028');
});
