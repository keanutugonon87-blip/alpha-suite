import test from 'node:test';
import assert from 'node:assert/strict';
import { CATEGORIES, rolesFor, canHandle, visibleCategories, needsStaff, daysSince, isOverdue, waitText, sortQueue, filterQueue, counts, studentAction, studentCounts, checkNew, checkReply, checkResolve, notReady, assignable, statusLabel, studentStatusLabel, catLabel, handlerNames } from '../src/app/tickets.js';

const NOW = Date.parse('2026-12-10T04:00:00Z');
const iso = d => new Date(NOW - d * 86400000).toISOString();
const T = (o = {}) => ({ id: Math.random().toString(36).slice(2), ticket_no: 'HD-2026-001', category: 'other', subject: 'Help', requester_name: 'Ana', status: 'open', updated_at: iso(0), assigned_to: null, assigned_name: null, ...o });

test('category handlers match the database list', () => {
  assert.deepEqual(rolesFor('access'), ['vp_internal', 'secretary']);
  assert.deepEqual(rolesFor('payments'), ['treasurer']);
  assert.deepEqual(rolesFor('records'), ['secretary']);
  assert.deepEqual(rolesFor('discipline'), ['vp_internal']);
  assert.deepEqual(rolesFor('website'), ['secretary', 'vp_internal']);
  assert.deepEqual(rolesFor('other'), ['secretary', 'vp_internal']);
  assert.deepEqual(rolesFor('nonsense'), ['secretary', 'vp_internal']);   // unknown falls back to "other"
});

test('who can handle what, and the president sees all', () => {
  assert.equal(canHandle('treasurer', 'payments'), true);
  assert.equal(canHandle('treasurer', 'records'), false);
  assert.equal(canHandle('secretary', 'payments'), false);
  assert.equal(canHandle('mayor', 'payments', true), true);
  assert.deepEqual(visibleCategories('treasurer'), ['payments']);
  assert.deepEqual(visibleCategories('secretary'), ['access', 'records', 'website', 'other']);
  assert.equal(visibleCategories('x', true).length, CATEGORIES.length);
  assert.deepEqual(visibleCategories('auditor'), []);
});

test('labels in English and Bisaya', () => {
  assert.equal(statusLabel('waiting'), 'Waiting for student');
  assert.equal(statusLabel('resolved', 'ceb'), 'Nasulbad');
  assert.equal(studentStatusLabel('waiting'), 'Waiting for your reply');
  assert.equal(studentStatusLabel('waiting', 'ceb'), 'Naghulat sa imong tubag');
  assert.equal(studentStatusLabel('open'), 'Open');
  assert.equal(catLabel('payments', 'ceb'), 'Bayad ug resibo');
  assert.equal(handlerNames('access'), 'VP Internal and Secretary');
  assert.equal(handlerNames('access', 'ceb'), 'VP Internal ug Secretary');
});

test('who the ticket waits for, and when it is overdue', () => {
  assert.equal(needsStaff(T({ status: 'open' })), true);
  assert.equal(needsStaff(T({ status: 'in_progress' })), true);
  assert.equal(needsStaff(T({ status: 'waiting' })), false);
  assert.equal(needsStaff(T({ status: 'resolved' })), false);
  assert.equal(daysSince(iso(2), NOW), 2);
  assert.equal(daysSince('garbage', NOW), 0);
  assert.equal(isOverdue(T({ updated_at: iso(2) }), NOW), false);
  assert.equal(isOverdue(T({ updated_at: iso(3) }), NOW), true);
  assert.equal(isOverdue(T({ status: 'waiting', updated_at: iso(9) }), NOW), false);   // waiting on the student is not the officers' delay
  assert.equal(waitText(T({ updated_at: iso(0) }), NOW), 'Updated today · waiting for officers');
  assert.equal(waitText(T({ status: 'waiting', updated_at: iso(1) }), NOW), '1 day · waiting for student');
  assert.equal(waitText(T({ status: 'resolved' }), NOW), 'Resolved');
});

test('queue order: mine first, oldest first, waiting next, resolved last', () => {
  const a = T({ id: 'a', updated_at: iso(1) }), b = T({ id: 'b', updated_at: iso(5) }), c = T({ id: 'c', updated_at: iso(3), assigned_to: 'me' });
  const w = T({ id: 'w', status: 'waiting', updated_at: iso(8) }), r1 = T({ id: 'r1', status: 'resolved', updated_at: iso(9) }), r2 = T({ id: 'r2', status: 'resolved', updated_at: iso(2) });
  const ids = sortQueue([r1, a, w, r2, b, c], 'me').map(x => x.id);
  assert.deepEqual(ids, ['c', 'b', 'a', 'w', 'r2', 'r1']);
  assert.deepEqual(sortQueue([], 'me'), []);
});

test('someone else’s ticket does not jump ahead of an unassigned older one', () => {
  const other = T({ id: 'o', updated_at: iso(6), assigned_to: 'x' }), free = T({ id: 'f', updated_at: iso(4) });
  assert.deepEqual(sortQueue([other, free], 'me').map(x => x.id), ['f', 'o']);
});

test('filter by status, category and search', () => {
  const list = [T({ id: '1', category: 'payments', subject: 'Wrong receipt' }), T({ id: '2', status: 'resolved', category: 'payments' }), T({ id: '3', category: 'records', requester_name: 'Ben Cruz' }), T({ id: '4', status: 'waiting' })];
  assert.deepEqual(filterQueue(list).map(x => x.id), ['1', '3', '4']);
  assert.deepEqual(filterQueue(list, { status: 'resolved' }).map(x => x.id), ['2']);
  assert.deepEqual(filterQueue(list, { status: 'all', cat: 'payments' }).map(x => x.id), ['1', '2']);
  assert.deepEqual(filterQueue(list, { q: 'cruz' }).map(x => x.id), ['3']);
  assert.deepEqual(filterQueue(list, { q: 'RECEIPT' }).map(x => x.id), ['1']);
  assert.deepEqual(filterQueue(list, { status: 'waiting' }).map(x => x.id), ['4']);
});

test('counts for the officer’s inbox', () => {
  const list = [T({ updated_at: iso(0) }), T({ updated_at: iso(4) }), T({ status: 'in_progress', updated_at: iso(1) }), T({ status: 'waiting', updated_at: iso(7) }), T({ status: 'resolved' })];
  assert.deepEqual(counts(list, NOW), { active: 4, needsReply: 3, overdue: 1, waiting: 1, resolved: 1 });
  assert.deepEqual(counts([], NOW), { active: 0, needsReply: 0, overdue: 0, waiting: 0, resolved: 0 });
});

test('what the student has to do', () => {
  assert.equal(studentAction(T({ status: 'waiting' })), 'reply');
  assert.equal(studentAction(T({ status: 'open' })), null);
  assert.deepEqual(studentCounts([T(), T({ status: 'waiting' }), T({ status: 'resolved' })]), { active: 2, needsYou: 1 });
});

test('checks before sending', () => {
  assert.equal(checkNew({ category: 'bogus', subject: 'abc', body: 'abc' }), 'Choose what the ticket is about');
  assert.equal(checkNew({ category: 'other', subject: ' a ', body: 'long enough' }), 'Give the ticket a short subject');
  assert.equal(checkNew({ category: 'other', subject: 'x'.repeat(121), body: 'long enough' }), 'The subject is too long (120 letters at most)');
  assert.equal(checkNew({ category: 'other', subject: 'Subject', body: ' x ' }), 'Describe the problem');
  assert.equal(checkNew({ category: 'other', subject: 'Subject', body: 'x'.repeat(1001) }), 'The description is too long (1000 letters at most)');
  assert.equal(checkNew({ category: 'payments', subject: 'Receipt', body: 'I paid 100' }), '');
  assert.equal(checkReply('  ', false), 'Write your reply');
  assert.equal(checkReply('  ', true), '');
  assert.equal(checkReply('x'.repeat(1001)), 'That reply is too long (1000 letters at most)');
  assert.equal(checkResolve(' '), 'Write what was done to solve it');
  assert.equal(checkResolve('Fixed the entry'), '');
  assert.equal(checkResolve('x'.repeat(501)), 'The note is too long (500 letters at most)');
});

test('knows when the database update is missing', () => {
  assert.equal(notReady({ message: 'Could not find the function public.v2_my_tickets(p_token) in the schema cache' }), true);
  assert.equal(notReady({ message: 'relation "public.v2_tickets" does not exist' }), true);
  assert.equal(notReady({ message: 'You already have 5 open tickets.' }), false);
  assert.equal(notReady(null), false);
});

test('officers that can be given a ticket', () => {
  const offs = [{ role: 'treasurer', user_id: 't' }, { role: 'secretary', user_id: 's' }, { role: 'sails_president', user_id: 'p' }, { role: 'pio', user_id: 'x' }];
  assert.deepEqual(assignable(offs, 'payments').map(o => o.user_id), ['t', 'p']);
  assert.deepEqual(assignable(offs, 'records').map(o => o.user_id), ['s', 'p']);
});
