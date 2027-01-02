/* The gateway screen's small rules, kept pure so they can be tested.
   Shown before sign-in on every open, unless the visitor ticked "skip" (kept on this phone) or already passed it in this browser session. */
export const GATE_SKIP = 'alpha-gate-skip', GATE_SEEN = 'alpha-gate-seen';
export const GATE_SUBTITLE = { tagline: 'Unity and strength towards a common goal', school: 'PIT-COMED · College of Maritime Education' };

const rd = (s, k) => { try { return s.getItem(k); } catch { return null; } };
const wr = (s, k, v) => { try { v == null ? s.removeItem(k) : s.setItem(k, v); } catch { /* storage blocked: the gateway just shows again */ } };

export const gateSkipped = (ls = globalThis.localStorage) => rd(ls, GATE_SKIP) === '1';
export const setGateSkip = (on, ls = globalThis.localStorage) => wr(ls, GATE_SKIP, on ? '1' : null);
export const markGateSeen = (ss = globalThis.sessionStorage) => wr(ss, GATE_SEEN, '1');
export const gateWanted = (ls = globalThis.localStorage, ss = globalThis.sessionStorage) => !gateSkipped(ls) && rd(ss, GATE_SEEN) !== '1';
