import test from 'node:test';
import assert from 'node:assert/strict';
import { gateWanted, gateSkipped, setGateSkip, markGateSeen } from '../src/app/gatelogic.js';

const mem = () => { const m = new Map(); return { getItem: k => (m.has(k) ? m.get(k) : null), setItem: (k, v) => m.set(k, String(v)), removeItem: k => m.delete(k) }; };

test('the gateway shows on a fresh open', () => {
  assert.equal(gateWanted(mem(), mem()), true);
});
test('it does not show again in the same browser session once passed', () => {
  const ls = mem(), ss = mem(); markGateSeen(ss);
  assert.equal(gateWanted(ls, ss), false);
  assert.equal(gateWanted(ls, mem()), true);   // a new session shows it again
});
test('ticking skip hides it on every later open, and unticking brings it back', () => {
  const ls = mem(); setGateSkip(true, ls);
  assert.equal(gateSkipped(ls), true); assert.equal(gateWanted(ls, mem()), false);
  setGateSkip(false, ls);
  assert.equal(gateSkipped(ls), false); assert.equal(gateWanted(ls, mem()), true);
});
test('blocked storage never breaks the page', () => {
  const bad = { getItem() { throw new Error('blocked'); }, setItem() { throw new Error('blocked'); }, removeItem() { throw new Error('blocked'); } };
  assert.equal(gateWanted(bad, bad), true);
  setGateSkip(true, bad); markGateSeen(bad);
});
