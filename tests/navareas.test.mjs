import test from 'node:test';
import assert from 'node:assert/strict';
import { AREAS, AREA_ICON, OLD_HUB, GROUPS, resolveOldHub } from '../src/app/navareas.js';

const SCREENS = ['home', 'calendar', 'marshal', 'directives', 'report', 'receipts', 'procurement', 'treqs', 'batches', 'statements', 'mayorfunds', 'classup', 'vp', 'office', 'treasury', 'desk', 'balances', 'watch', 'attendance', 'requests', 'access', 'reqlog', 'helplog', 'tickets', 'fundreq', 'students', 'officers', 'notices', 'accounts', 'archives', 'docs', 'pack', 'duties', 'roles', 'system', 'ai'];

test('an area id never equals a screen id (a hub would hide the screen)', () => {
  for (const [id] of AREAS) assert.ok(!SCREENS.includes(id), id);
});
test('every screen sits in at most one area, and every listed screen exists', () => {
  const seen = new Map();
  for (const [id, , ids] of AREAS) for (const s of ids) { assert.ok(SCREENS.includes(s), s); assert.ok(!seen.has(s), `${s} in ${seen.get(s)} and ${id}`); seen.set(s, id); }
});
test('the screens of the old Money, Class and Admin hubs are all still in an area', () => {
  const old = ['treasury', 'desk', 'balances', 'batches', 'treqs', 'statements', 'procurement', 'requests', 'fundreq', 'mayorfunds', 'pack', 'watch', 'attendance', 'students', 'officers', 'notices', 'docs', 'archives', 'duties', 'accounts', 'access', 'reqlog', 'helplog', 'tickets', 'roles', 'system'];
  const inArea = new Set(AREAS.flatMap(a => a[2]));
  for (const s of old) assert.ok(inArea.has(s), s);
});
test('each area has an icon source and the money hub keeps its id', () => {
  assert.ok(AREAS.some(a => a[0] === 'money'));
  for (const [id] of AREAS) if (id !== 'money') assert.ok(AREA_ICON[id], id);
});
test('old class and admin links open the first area that exists', () => {
  assert.equal(resolveOldHub('class', ['money', 'events', 'governance']), 'events');
  assert.equal(resolveOldHub('admin', ['money', 'comms']), 'comms');
  assert.equal(resolveOldHub('class', ['money']), null);
  assert.equal(resolveOldHub('money', ['money']), null);
  assert.equal(resolveOldHub('__proto__', ['money']), null);
  for (const t of Object.values(OLD_HUB).flat()) assert.ok(AREAS.some(a => a[0] === t), t);
});
test('side menu headings do not list a screen twice', () => {
  const all = GROUPS.flatMap(g => g[1]).filter(x => x !== 'classup');
  assert.equal(new Set(all).size, all.length);
});
