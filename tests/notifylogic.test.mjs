import test from 'node:test';
import assert from 'node:assert/strict';
import { unreadCount, badgeText, dayLabel, timeText, groupByDay, markRead, needsV121 } from '../src/app/notifylogic.js';

test('the bell number: blank for none, 9+ above nine', () => {
  assert.equal(badgeText(0), ''); assert.equal(badgeText(null), ''); assert.equal(badgeText(1), '1'); assert.equal(badgeText(9), '9'); assert.equal(badgeText(10), '9+'); assert.equal(badgeText(250), '9+');
});

test('unread count ignores read ones and tolerates nothing', () => {
  assert.equal(unreadCount([{ read_at: null }, { read_at: '2026-12-29T00:00:00Z' }, {}]), 2); assert.equal(unreadCount(null), 0); assert.equal(unreadCount([]), 0);
});

// 29 Dec 2026, 11:00 in Manila = 03:00 UTC
const NOW = Date.parse('2026-12-29T03:00:00Z');
test('days are Philippine days: Today, Yesterday, then the date', () => {
  assert.equal(dayLabel('2026-12-29T02:00:00Z', NOW), 'Today');
  assert.equal(dayLabel('2026-12-28T16:30:00Z', NOW), 'Today');       // 00:30 on 29 Dec in Manila
  assert.equal(dayLabel('2026-12-28T15:30:00Z', NOW), 'Yesterday');   // 23:30 on 28 Dec in Manila
  assert.match(dayLabel('2026-12-20T05:00:00Z', NOW), /Dec/); assert.equal(dayLabel('nonsense', NOW), 'Earlier');
});

test('times are shown in Philippine time', () => {
  assert.match(timeText('2026-12-29T03:05:00Z'), /11:05/); assert.equal(timeText('x'), '');
});

test('groups are newest first and one per day', () => {
  const list = [
    { id: 'a', created_at: '2026-12-28T10:00:00Z' }, { id: 'b', created_at: '2026-12-29T02:00:00Z' },
    { id: 'c', created_at: '2026-12-29T01:00:00Z' }, { id: 'd', created_at: '2026-12-20T01:00:00Z' }];
  const g = groupByDay(list, NOW);
  assert.deepEqual(g.map(x => x.label.slice(0, 5)), ['Today', 'Yeste', 'Sun, ']);
  assert.deepEqual(g[0].items.map(n => n.id), ['b', 'c']); assert.equal(g.length, 3);
  assert.deepEqual(groupByDay(null), []);
});

test('marking read changes only unread ones and does not touch the original', () => {
  const list = [{ id: 'a', read_at: null }, { id: 'b', read_at: '2026-12-01T00:00:00Z' }, { id: 'c', read_at: null }];
  const one = markRead(list, ['a'], 'T'); assert.deepEqual(one.map(n => n.read_at), ['T', '2026-12-01T00:00:00Z', null]);
  const all = markRead(list, null, 'T'); assert.deepEqual(all.map(n => n.read_at), ['T', '2026-12-01T00:00:00Z', 'T']);
  assert.equal(list[0].read_at, null);
});

test('missing v121 is recognised, other errors are not', () => {
  assert.equal(needsV121({ message: 'relation "public.v2_notifications" does not exist' }), true);
  assert.equal(needsV121({ code: '42P01' }), true);
  assert.equal(needsV121({ message: 'Could not find the function public.v2_notifications_mark_read in the schema cache' }), true);
  assert.equal(needsV121({ message: 'JWT expired' }), false); assert.equal(needsV121(null), false);
});
