/* The Finance area, explained in plain words. Pure data and helpers (no screen, no database) so they can be tested.
   Screens are grouped the way money moves: collect it, spend it, keep the books, answer questions. Every screen a person can open is still listed;
   a screen that is not named here lands under "More" so nothing disappears. */
import { ymManila } from './money.js';

export const FIN_GROUPS = [
  { id: 'in', title: 'Collect money', lead: 'Money coming in from students.', ids: ['desk', 'balances', 'batches'] },
  { id: 'out', title: 'Spend money', lead: 'Plan spending, then account for it.', ids: ['requests', 'procurement'] },
  { id: 'books', title: 'Books and reports', lead: 'The record of every peso, and the reports built from it.', ids: ['treasury', 'statements', 'pack'] },
  { id: 'ask', title: 'Requests and transparency', lead: 'Questions and approvals between officers and students.', ids: ['treqs', 'fundreq'] },
];

/* name: the button and page title. what: what the screen is. when: the moment you open it. */
export const FIN_INFO = {
  desk: { name: 'Collect payments', what: 'Record what students pay and follow up on who has not paid yet.', when: 'A student hands you money, or you need to chase a balance.' },
  balances: { name: 'Who owes what', what: 'Every student’s paid and unpaid amount for each collection.', when: 'You want to see who still has to pay.' },
  batches: { name: 'Cash handover', what: 'Cash passed from one officer to the next, counted and signed for at each step.', when: 'You are handing over, counting or verifying cash.' },
  requests: { name: 'Budget and liquidation', what: 'Ask for funds for an activity, then report how they were spent, with receipts.', when: 'You plan to spend, or must account for money already spent.' },
  procurement: { name: 'Projects and purchases', what: 'Initiatives and purchases you are tracking from order to delivery.', when: 'You follow up a project or something being bought.' },
  treasury: { name: 'Ledger', what: 'Every peso in and out, with its receipt. New entries wait here for approval before they count.', when: 'You record or approve money, or look up a receipt.' },
  statements: { name: 'Statements', what: 'Monthly and yearly financial statements you can print.', when: 'You need a report for the class or for the SAILS.' },
  pack: { name: 'Monthly pack', what: 'One printable page that gathers the month from every office.', when: 'The month is over and the report goes up.' },
  treqs: { name: 'Requests to the Treasurer', what: 'Requests addressed to the SAILS Treasurer, for example to switch on QR scanning for a Class Treasurer.', when: 'You need something from the SAILS Treasurer, or you answer such a request.' },
  fundreq: { name: 'Fund transparency', what: 'Students can ask where money went. The answer is checked and witnessed before it is released.', when: 'A student asked about the funds, or an answer needs checking.' },
};

/* How money moves, read once. */
export const FLOW = [
  ['Collect', 'Students pay the Class Treasurer. Each payment is recorded with a receipt.'],
  ['Hand over', 'Cash is counted and signed for at each handover, then verified by the SAILS Treasurer.'],
  ['Approve', 'New entries wait in the Ledger for approval before they count toward the balance.'],
  ['Spend', 'Spending is requested in Budget, paid, then accounted for with receipts.'],
  ['Report', 'Statements and the monthly pack show the month to the class and the SAILS.'],
];

/* Button label: the plain business name in English; Bisaya keeps the screen's own translated label. */
export const financeLabel = (id, original, lang = 'en') => (lang === 'ceb' ? original : (FIN_INFO[id] && FIN_INFO[id].name) || original);

/* The groups a person actually has, in order. A screen no group names goes under "More". Empty groups are left out. */
export function financeGroups(ids) {
  const have = new Set(ids), named = new Set(FIN_GROUPS.flatMap(g => g.ids));
  const out = FIN_GROUPS.map(g => ({ ...g, ids: g.ids.filter(i => have.has(i)) })).filter(g => g.ids.length);
  const rest = ids.filter(i => i !== 'fhome' && !named.has(i));
  if (rest.length) out.push({ id: 'more', title: 'More', lead: '', ids: rest });
  return out;
}

/* First moment of the current month in Manila time, for "this month" figures. */
export const monthStart = (now = new Date()) => `${ymManila(now)}-01T00:00:00+08:00`;

/* Approved entries only. Collections add, expenses take away; other kinds are ignored. */
export function monthFigures(entries) {
  let collected = 0, spent = 0, n = 0;
  for (const e of entries || []) {
    if (e.status !== 'approved') continue;
    if (e.kind === 'collection') { collected += +e.amount || 0; n++; }
    else if (e.kind === 'expense') { spent += +e.amount || 0; n++; }
  }
  return { collected, spent, net: collected - spent, n };
}

/* Money by fund. The class fund is not one lump: each section shows its own contribution ("Class Contribution · 1-Alpha"),
   so the SAILS fund and every class can be read side by side. `funds` is the FUNDS list, `names` maps unit id to section name. */
export const CLASS_CONTRIB = 'Class Contribution';
export function fundLines(list, { funds, names = {}, fundOf = e => e.fund || '', unassigned = 'Unassigned' }) {
  const amt = e => +e.amount || 0, tot = l => ({ in: l.filter(e => e.kind === 'collection').reduce((t, e) => t + amt(e), 0), out: l.filter(e => e.kind === 'expense').reduce((t, e) => t + amt(e), 0) });
  const lines = [];
  for (const f of funds) {
    const mine = list.filter(e => fundOf(e) === f.k);
    if (f.k !== 'class') { lines.push({ k: f.k, label: f.label, ...tot(mine) }); continue; }
    const ids = [...new Set(mine.map(e => e.unit_id || ''))].sort((a, b) => String(names[a] || '~').localeCompare(String(names[b] || '~'), undefined, { numeric: true }));
    if (!ids.length) lines.push({ k: 'class', label: f.label || CLASS_CONTRIB, in: 0, out: 0 });
    for (const id of ids) lines.push({ k: 'class:' + id, label: names[id] ? `${CLASS_CONTRIB} · ${names[id]}` : id ? `${CLASS_CONTRIB} · another section` : `${CLASS_CONTRIB} · section not recorded`, ...tot(mine.filter(e => (e.unit_id || '') === id)) });
  }
  lines.push({ k: '', label: unassigned, ...tot(list.filter(e => !FUND_KEYS(funds).has(fundOf(e)))) });
  return lines.map(l => ({ ...l, net: l.in - l.out }));
}
const FUND_KEYS = funds => new Set(funds.map(f => f.k));
