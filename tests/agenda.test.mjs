import { test } from 'node:test';
import assert from 'node:assert/strict';
import { todayManila, addDays, phase, relative, toItems, filterItems, agenda, groupByDate, monthGrid, stepMonth, rangeLabel, shortRange, weekday } from '../src/app/agenda.js';

const T = '2026-12-06';   // a Sunday
const coa = [
  { id: 'a', title: 'Fun run', category: 'activity', starts_on: '2026-12-10', ends_on: null, status: 'approved', venue: 'Oval', time_note: '6 AM', created_by_name: 'Sec' },
  { id: 'b', title: 'Foundation week', category: 'program', starts_on: '2026-12-04', ends_on: '2026-12-08', status: 'approved' },
  { id: 'c', title: 'Draft idea', category: 'meeting', starts_on: '2026-12-20', status: 'proposed' },
  { id: 'd', title: 'Called off', category: 'activity', starts_on: '2026-12-12', status: 'cancelled' },
  { id: 'e', title: 'Returned', category: 'activity', starts_on: '2026-12-13', status: 'returned' },
  { id: 'f', title: 'No date', category: 'activity', starts_on: null, status: 'approved' },
];
const directives = [
  { id: '1', title: 'Send report', assignee_id: 'me', issued_by: 'pres', due_on: '2026-12-05', status: 'sent', issued_by_name: 'President' },
  { id: '2', title: 'Check lists', assignee_id: 'x', assignee_name: 'Ana', issued_by: 'me', due_on: '2026-12-09', status: 'working' },
  { id: '3', title: 'Finished', assignee_id: 'me', due_on: '2026-12-09', status: 'confirmed' },
  { id: '4', title: 'Not mine', assignee_id: 'x', issued_by: 'y', due_on: '2026-12-09', status: 'sent' },
];

test('today is read in Philippine time, not the phone time zone', () => {
  assert.equal(todayManila(new Date('2026-12-06T17:00:00Z')), '2026-12-07');   // 1 AM next day in Manila
  assert.equal(todayManila(new Date('2026-12-06T15:59:00Z')), '2026-12-06');
});
test('date helpers', () => {
  assert.equal(addDays('2026-12-31', 1), '2027-01-01');
  assert.equal(addDays('2026-03-01', -1), '2026-02-28');
  assert.equal(weekday(T), 0);
});
test('phase: past, today, upcoming, and spans count as today every day', () => {
  assert.equal(phase({ date: '2026-12-05' }, T), 'past');
  assert.equal(phase({ date: T }, T), 'today');
  assert.equal(phase({ date: '2026-12-07' }, T), 'upcoming');
  assert.equal(phase({ date: '2026-12-04', end: '2026-12-08' }, T), 'today');
  assert.equal(phase({ date: '2026-12-04', end: '2026-12-05' }, T), 'past');
});
test('relative words', () => {
  assert.equal(relative({ date: T }, T), 'Today');
  assert.equal(relative({ date: '2026-12-07' }, T), 'Tomorrow');
  assert.equal(relative({ date: '2026-12-11' }, T), 'In 5 days');
  assert.equal(relative({ date: '2026-12-05' }, T), 'Yesterday');
  assert.equal(relative({ date: '2026-12-01' }, T), '5 days ago');
  assert.equal(relative({ date: '2026-12-04', end: '2026-12-08' }, T), 'Ongoing');
});
test('activities: approved, cancelled and waiting shown; returned and undated left out', () => {
  const it = toItems({ coa });
  assert.deepEqual(it.map(i => i.id).sort(), ['coa:a', 'coa:b', 'coa:c', 'coa:d']);
  assert.equal(it.find(i => i.id === 'coa:c').statusLabel, 'Waiting for approval');
  assert.equal(it.find(i => i.id === 'coa:d').status, 'cancelled');
  assert.equal(it.find(i => i.id === 'coa:a').venue, 'Oval');
});
test('directives: only open ones that involve me, with the right label', () => {
  const it = toItems({ directives, me: 'me' });
  assert.deepEqual(it.map(i => i.id), ['dir:1', 'dir:2']);
  assert.equal(it[0].kind, 'Due from you');
  assert.match(it[1].kind, /waiting on Ana/);
  assert.deepEqual(toItems({ directives }).length, 0);   // nobody signed in: nothing leaks
});
test('duties: only one-off duties with a deadline', () => {
  const it = toItems({ duties: [{ id: 'd1', title: 'Hand in', repeat: 'once', due_on: '2026-12-08', done: false }, { id: 'd2', title: 'Daily', repeat: 'daily', due_on: null }] });
  assert.deepEqual(it.map(i => i.id), ['duty:d1']);
});
test('events become items with an open or closed state', () => {
  const it = toItems({ events: [{ id: 'e1', title: 'Flag', kind: 'flag', event_date: '2026-12-06', status: 'open' }, { id: 'e2', title: 'Old', kind: 'event', event_date: '2026-11-01', finalized_at: '2026-11-02T00:00:00Z' }] });
  assert.equal(it[0].statusLabel, 'Closed'); assert.equal(it[1].statusLabel, 'Open for scanning');
});
test('filters by source, when and search word', () => {
  const it = toItems({ coa, directives, me: 'me' });
  assert.equal(filterItems(it, T, { src: 'directive' }).length, 2);
  assert.deepEqual(filterItems(it, T, { when: 'today' }).map(i => i.id), ['coa:b']);
  assert.deepEqual(filterItems(it, T, { q: 'OVAL' }).map(i => i.id), ['coa:a']);
  assert.equal(filterItems(it, T, { hideCancelled: true }).some(i => i.status === 'cancelled'), false);
});
test('agenda order: today, upcoming soonest first, past newest first', () => {
  const g = agenda(toItems({ coa, directives, me: 'me' }), T);
  assert.deepEqual(g.today.map(i => i.id), ['coa:b']);
  assert.deepEqual(g.upcoming.map(i => i.id), ['dir:2', 'coa:a', 'coa:d', 'coa:c']);
  assert.deepEqual(g.past.map(i => i.id), ['dir:1']);
});
test('grouping by date keeps order', () => {
  const g = groupByDate(toItems({ coa }));
  assert.deepEqual(g.map(x => x.date), ['2026-12-04', '2026-12-10', '2026-12-12', '2026-12-20']);
});
test('month grid: full weeks, Sunday first, spans fill every day, today marked', () => {
  const w = monthGrid(2026, 12, toItems({ coa }), T);
  assert.ok(w.every(r => r.length === 7));
  assert.equal(w[0][0].date, '2026-11-29');   // 1 Dec 2026 is a Tuesday
  assert.equal(w[0][0].inMonth, false);
  const cell = d => w.flat().find(c => c.date === d);
  assert.equal(cell(T).isToday, true);
  assert.deepEqual(cell('2026-12-06').items.map(i => i.id), ['coa:b']);
  assert.deepEqual(cell('2026-12-08').items.map(i => i.id), ['coa:b']);
  assert.equal(cell('2026-12-09').items.length, 0);
  assert.equal(w.flat().at(-1).date, '2027-01-02');
});
test('month stepping crosses years', () => {
  assert.deepEqual(stepMonth(2026, 12, 1), [2027, 1]);
  assert.deepEqual(stepMonth(2026, 1, -1), [2025, 12]);
});
test('range label for single and multi day items', () => {
  assert.match(rangeLabel({ date: '2026-12-04', end: '2026-12-08' }), /Dec 4, 2026 to .*Dec 8, 2026/);
  assert.match(rangeLabel({ date: '2026-12-10' }), /Thu, Dec 10, 2026/);
});
test('short range for list rows', () => {
  assert.equal(shortRange({ date: '2026-12-04', end: '2026-12-08' }), 'Dec 4 to Dec 8');
  assert.equal(shortRange({ date: '2026-12-04' }), 'Dec 4');
});
