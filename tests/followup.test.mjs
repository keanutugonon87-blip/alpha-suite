import test from 'node:test';
import assert from 'node:assert/strict';
import { NOTE_MAX, PHOTO_MAX, canAssign, isOpen, daysLeft, dueState, dueText, followLine, overdueList, dueCounts, checkFollowup, cleanNote, noteLeft, officers, photoLine, canAddPhoto, followupNotReady } from '../src/app/followup.js';

const TODAY = '2026-12-10';
const V = (o = {}) => ({ id: Math.random().toString(36).slice(2), status: 'pending', due_on: null, assigned_name: null, name: 'Juan', ...o });

test('only the four assigning roles can set who clears a violation and by when', () => {
  assert.equal(canAssign('mayor'), true); assert.equal(canAssign('general_marshal'), true); assert.equal(canAssign('vp_internal'), true);
  assert.equal(canAssign('mayor', 'sails_president'), true);
  for (const r of ['marshall', 'dept_marshal', 'secretary', 'treasurer', 'vp_external', 'pio', 'sails']) assert.equal(canAssign(r), false, r);
});

test('days left counts whole calendar days and ignores the time', () => {
  assert.equal(daysLeft('2026-12-13', TODAY), 3); assert.equal(daysLeft('2026-12-10', TODAY), 0); assert.equal(daysLeft('2026-12-08', TODAY), -2);
  assert.equal(daysLeft('2026-12-13T16:00:00Z', TODAY), 3);
  assert.equal(daysLeft('2027-01-01', '2026-12-31'), 1);   // across a year end
  assert.ok(Number.isNaN(daysLeft('garbage', TODAY)));
});

test('due state: overdue, today, soon, later, and nothing for closed or undated findings', () => {
  assert.equal(dueState(V({ due_on: '2026-12-09' }), TODAY), 'overdue');
  assert.equal(dueState(V({ due_on: '2026-12-10' }), TODAY), 'today');
  assert.equal(dueState(V({ due_on: '2026-12-13' }), TODAY), 'soon');
  assert.equal(dueState(V({ due_on: '2026-12-14' }), TODAY), 'later');
  assert.equal(dueState(V(), TODAY), '');
  assert.equal(dueState(V({ due_on: '2026-12-01', status: 'resolved' }), TODAY), '');
  assert.equal(dueState(V({ due_on: '2026-12-01', status: 'rejected' }), TODAY), '');
  assert.equal(dueState(V({ due_on: '2026-12-01', status: 'resolve_requested' }), TODAY), 'overdue');   // asked to clear but not yet cleared
  assert.equal(dueState(V({ due_on: 'junk' }), TODAY), ''); assert.equal(dueState(null, TODAY), '');
  assert.equal(isOpen({ status: 'awaiting_approval' }), true);
});

test('wording of the due date', () => {
  const f = x => '@' + x.slice(5, 10);
  assert.equal(dueText(V({ due_on: '2026-12-09' }), TODAY, f), '1 day overdue (was due @12-09)');
  assert.equal(dueText(V({ due_on: '2026-12-05' }), TODAY, f), '5 days overdue (was due @12-05)');
  assert.equal(dueText(V({ due_on: '2026-12-10' }), TODAY, f), 'Due today');
  assert.equal(dueText(V({ due_on: '2026-12-11' }), TODAY, f), 'Due @12-11 · 1 day left');
  assert.equal(dueText(V({ due_on: '2026-12-20' }), TODAY, f), 'Due @12-20 · 10 days left');
  assert.equal(dueText(V(), TODAY), '');
  assert.equal(followLine(V({ assigned_name: 'Ana Cruz', due_on: '2026-12-11' }), TODAY, f), 'for Ana Cruz · Due @12-11 · 1 day left');
  assert.equal(followLine(V({ assigned_name: 'Ana Cruz' }), TODAY, f), 'for Ana Cruz');
  assert.equal(followLine(V(), TODAY, f), '');
});

test('overdue list is the longest overdue first and skips closed findings', () => {
  const l = [V({ id: 'a', due_on: '2026-12-08' }), V({ id: 'b', due_on: '2026-12-01' }), V({ id: 'c', due_on: '2026-12-20' }), V({ id: 'd', due_on: '2026-12-01', status: 'resolved' }), V({ id: 'e', due_on: '2026-12-01', name: 'Aaron' })];
  assert.deepEqual(overdueList(l, TODAY).map(x => x.id), ['e', 'b', 'a']);   // b and e tie, so by name
  assert.deepEqual(dueCounts(l, TODAY), { overdue: 3, today: 0, soon: 0, later: 1, noDate: 0 });
  assert.deepEqual(dueCounts([V(), V({ status: 'resolved' })], TODAY), { overdue: 0, today: 0, soon: 0, later: 0, noDate: 1 });
});

test('checks before saving', () => {
  assert.equal(checkFollowup({ assigned_to: 'u1', due_on: '2026-12-10' }, TODAY), '');
  assert.equal(checkFollowup({ assigned_to: 'u1', due_on: '' }, TODAY), '');
  assert.equal(checkFollowup({ assigned_to: '', due_on: '' }, TODAY), '');
  assert.equal(checkFollowup({ assigned_to: 'u1', due_on: '2026-12-09' }, TODAY), 'Choose a due date from today on');
  assert.equal(checkFollowup({ assigned_to: '', due_on: '2026-12-15' }, TODAY), 'Choose who must clear it, or leave the date empty');
  assert.equal(checkFollowup({ assigned_to: 'u1', due_on: 'junk' }, TODAY), 'Choose a valid due date');
  assert.equal(checkFollowup(undefined, TODAY), '');
});

test('notes are tidied and capped at the database limit', () => {
  assert.equal(cleanNote('  Hair   too long\n on the sides  '), 'Hair too long on the sides');
  assert.equal(cleanNote('x'.repeat(400)).length, NOTE_MAX);
  assert.equal(cleanNote(null), '');
  assert.equal(noteLeft('abc'), 297);
});

test('officer list, photo caption and photo limit', () => {
  assert.deepEqual(officers([{ user_id: '2', full_name: 'Zed' }, { user_id: '1', full_name: 'Ana' }, { user_id: '3', full_name: '' }, null]).map(p => p.user_id), ['1', '2']);
  assert.deepEqual(officers(null), []);
  assert.equal(photoLine({ added_by_name: 'Ana', created_at: '2026-12-10T00:00:00Z' }, x => '@' + x.slice(0, 10)), 'Ana · @2026-12-10');
  assert.equal(photoLine({}), 'An officer');
  assert.equal(canAddPhoto(PHOTO_MAX - 1), true); assert.equal(canAddPhoto(PHOTO_MAX), false);
});

test('knows when v100 has not been run', () => {
  assert.equal(followupNotReady({ message: 'column v2_violations.due_on does not exist' }), true);
  assert.equal(followupNotReady({ message: 'relation "public.v2_violation_photos" does not exist' }), true);
  assert.equal(followupNotReady({ message: 'Could not find the table public.v2_violation_photos in the schema cache' }), true);
  assert.equal(followupNotReady({ message: 'Only the Class Mayor sets who must clear a violation' }), false);
  assert.equal(followupNotReady(null), false);
});
