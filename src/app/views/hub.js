import { esc } from '../core.js';
import { pageHead } from '../pagehead.js';
import { getLang } from '../i18n.js';
import { FIN_INFO, financeLabel, financeGroups } from '../finance.js';

/* A hub is one menu entry that holds several related screens, with a row of buttons to switch between them.
   sections: [[id, label, load]]; the last one used is remembered per hub. */
/* One plain line about what each screen is for, shown under the buttons. */
const HINT = {
  treasury: 'Money in and out. Entries wait here for approval.', balances: 'Who has paid and who still owes.', desk: 'Collect from students and follow up on promises to pay.',
  watch: 'Violations and attendance problems that need a decision.', attendance: 'Events, scans and the attendance sheet.', students: 'The class list and each student’s record.', officers: 'Who holds which officer role.', notices: 'Announcements for the class.',
  procurement: 'Initiatives and purchases you are tracking.', treqs: 'Requests sent to the Treasurer.', batches: 'Cash turned over in batches.', statements: 'Statements of account and balances.',
  access: 'Student sign-in help: PINs and locked accounts.', reqlog: 'Every record request, with its status.', helplog: 'What students asked the Help Desk and what it could not answer.', archives: 'Filed records and past reports.', receipts: 'Documents received and logged.',
  requests: 'Budget requests and liquidation reports.', fundreq: 'Fund requests and where the money went.',
};
export async function mountHub(el, ctx, hubId, sections, hubLabel = '') {
  // Finance (the 'money' hub): an Overview first, plain business names, and the buttons grouped the way money moves (see finance.js).
  const fin = hubId === 'money';
  if (fin) { const own = sections; sections = [['fhome', 'Overview', () => import('./financehome.js').then(m => (e2, c2) => m.mountFinanceHome(e2, c2, { sections: own, go: id => show(id) }))], ...own.map(([k, l, load]) => [k, financeLabel(k, l, getLang()), load])]; }
  const SK = 'alpha-hub-' + hubId;
  let cur = ctx.section && sections.some(s => s[0] === ctx.section) ? ctx.section : (() => { try { const s = localStorage.getItem(SK); return sections.some(x => x[0] === s) ? s : sections[0][0]; } catch { return sections[0][0]; } })();
  let stop = null, token = 0;
  el.innerHTML = `<div class="hubhead"></div><div class="hubbar" role="tablist" aria-label="${esc(hubLabel || 'Sections')}" style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px"></div><div class="hubbody"></div>`;
  const bar = el.querySelector('.hubbar'), head = el.querySelector('.hubhead'), body = el.querySelector('.hubbody');
  async function show(id) {
    cur = id; const my = ++token;
    try { localStorage.setItem(SK, id); } catch { /* ignore */ }
    const tab = ([k, l]) => `<button class="btn ${k === id ? 'gold' : 'ghost'} sm" role="tab" aria-selected="${k === id}" data-s="${k}">${esc(l)}</button>`;
    if (fin) {
      const lab = k => (sections.find(x => x[0] === k) || [])[1] || k;
      bar.className = 'hubbar fin-bar'; bar.style.cssText = '';
      bar.innerHTML = `<div class="fin-g">${tab(['fhome', 'Overview'])}</div>` + financeGroups(sections.map(x => x[0])).map(g => `<div class="fin-g"><small>${esc(g.title)}</small><div>${g.ids.map(k => tab([k, lab(k)])).join('')}</div></div>`).join('');
    } else bar.innerHTML = sections.map(tab).join('');
    const cur2 = sections.find(x => x[0] === id) || [];
    head.innerHTML = pageHead({ trail: [hubLabel, id === 'fhome' ? 'Overview' : cur2[1]], title: id === 'fhome' ? 'Finance overview' : cur2[1], desc: fin ? (id === 'fhome' ? 'Where money comes in, where it goes, and where the records are.' : (FIN_INFO[id] || {}).what || HINT[id] || '') : HINT[id] || '' });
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
