import { esc } from '../core.js';
import { pageHead } from '../pagehead.js';

/* A hub is one menu entry that holds several related screens, with a row of buttons to switch between them.
   sections: [[id, label, load]]; the last one used is remembered per hub. */
/* One plain line about what each screen is for, shown under the buttons. */
const HINT = {
  treasury: 'Money in and out. Entries wait here for approval.', balances: 'Who has paid and who still owes.', desk: 'Collect from students and follow up on promises to pay.',
  watch: 'Violations and attendance problems that need a decision.', attendance: 'Events, scans and the attendance sheet.', students: 'The class list and each student’s record.', officers: 'Who holds which officer role.', notices: 'Announcements for the class.',
  procurement: 'Initiatives and purchases you are tracking.', treqs: 'Requests sent to the Treasurer.', batches: 'Cash turned over in batches.', statements: 'Statements of account and balances.', mayorfunds: 'Fund requests from Class Mayors.',
  access: 'Student sign-in help: PINs and locked accounts.', reqlog: 'Every record request, with its status.', helplog: 'What students asked the Help Desk and what it could not answer.', archives: 'Filed records and past reports.', receipts: 'Documents received and logged.',
  requests: 'Budget requests and liquidation reports.', fundreq: 'Fund requests and where the money went.',
};
export async function mountHub(el, ctx, hubId, sections, hubLabel = '') {
  const SK = 'alpha-hub-' + hubId;
  let cur = ctx.section && sections.some(s => s[0] === ctx.section) ? ctx.section : (() => { try { const s = localStorage.getItem(SK); return sections.some(x => x[0] === s) ? s : sections[0][0]; } catch { return sections[0][0]; } })();
  let stop = null, token = 0;
  el.innerHTML = `<div class="hubhead"></div><div class="hubbar" role="tablist" aria-label="${esc(hubLabel || 'Sections')}" style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px"></div><div class="hubbody"></div>`;
  const bar = el.querySelector('.hubbar'), head = el.querySelector('.hubhead'), body = el.querySelector('.hubbody');
  async function show(id) {
    cur = id; const my = ++token;
    try { localStorage.setItem(SK, id); } catch { /* ignore */ }
    bar.innerHTML = sections.map(([k, l]) => `<button class="btn ${k === id ? 'gold' : 'ghost'} sm" role="tab" aria-selected="${k === id}" data-s="${k}">${esc(l)}</button>`).join('');
    head.innerHTML = pageHead({ trail: [hubLabel, (sections.find(x => x[0] === id) || [])[1]], title: (sections.find(x => x[0] === id) || [])[1], desc: HINT[id] || '' });
    bar.querySelectorAll('[data-s]').forEach(b => b.onclick = () => { if (b.dataset.s !== cur) show(b.dataset.s); });
    if (typeof stop === 'function') { try { stop(); } catch { /* ignore */ } } stop = null;
    body.innerHTML = '';
    const mount = await sections.find(s => s[0] === id)[2]();
    if (my !== token) return;
    const sub = document.createElement('div'); body.appendChild(sub);
    const off = await mount(sub, ctx);
    if (my !== token) { if (typeof off === 'function') off(); return; }
    stop = off;
  }
  await show(cur);
  return () => { token++; if (typeof stop === 'function') { try { stop(); } catch { /* ignore */ } } };
}
