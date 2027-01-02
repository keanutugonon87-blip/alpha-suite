import { sb, esc, peso, skeleton } from '../core.js';
import { FIN_INFO, FLOW, financeGroups, monthStart, monthFigures } from '../finance.js';

/* Finance overview: what each Finance screen is for, grouped the way money moves, with this month's figures and what is waiting.
   sections: the Finance screens this person can open [[id, label, load]]. go(id) opens one. */
export async function mountFinanceHome(el, ctx, { sections, go }) {
  const ids = sections.map(s => s[0]).filter(i => i !== 'fhome'), groups = financeGroups(ids), labelOf = id => (sections.find(s => s[0] === id) || [])[1] || id;
  const figs = ids.some(i => ['treasury', 'desk', 'balances'].includes(i));
  el.innerHTML = skeleton(3);
  let f = null, waiting = null;
  if (figs) {
    const since = monthStart();
    [f, waiting] = await Promise.all([
      sb.from('v2_entries').select('kind,amount,status').eq('status', 'approved').gte('occurred_at', since).limit(3000).then(r => r.error ? null : monthFigures(r.data), () => null),
      sb.from('v2_entries').select('id', { count: 'exact', head: true }).eq('status', 'pending').then(r => r.error ? null : r.count || 0, () => null),
    ]);
  }
  const SEEN = 'alpha-fin-flow-seen'; let seen = false; try { seen = localStorage.getItem(SEEN) === '1'; } catch { /* first visit every time */ }
  const month = new Date().toLocaleDateString('en-PH', { month: 'long', year: 'numeric', timeZone: 'Asia/Manila' });
  const strip = f ? `<h3 class="sec">${esc(month)}</h3><div class="grid" style="margin-bottom:6px"><div class="stat"><small>Collected</small><b>${peso(f.collected)}</b></div><div class="stat"><small>Spent</small><b>${peso(f.spent)}</b></div><div class="stat gold"><small>Net this month</small><b>${peso(f.net)}</b></div><div class="stat"><small>Waiting for approval</small><b>${waiting ?? 0}</b></div></div>
    <p class="muted" style="margin:0 2px 12px;font-size:.85rem">Approved entries only. ${waiting ? `${waiting} more ${waiting === 1 ? 'entry is' : 'entries are'} waiting for approval in the Ledger.` : 'Nothing is waiting for approval.'}</p>` : '';
  const card = id => { const i = FIN_INFO[id] || {};
    return `<div class="row"><div class="m"><b>${esc(i.name || labelOf(id))}</b>${i.what ? `<small>${esc(i.what)}</small>` : ''}${i.when ? `<small><span class="fin-w">Open it when:</span> ${esc(i.when)}</small>` : ''}</div>
      <div class="acts">${id === 'treasury' && waiting ? `<span class="tag warn">${waiting} waiting</span>` : ''}<button class="btn gold sm" data-go="${esc(id)}">Open</button></div></div>`; };
  el.innerHTML = `${strip}
    <details class="card pad fin-flow"${seen ? '' : ' open'}><summary><b>How money moves</b> <span class="muted">Read this once</span></summary><ol>${FLOW.map(([h, t]) => `<li><b>${esc(h)}.</b> ${esc(t)}</li>`).join('')}</ol></details>
    ${groups.map(g => `<h3 class="sec">${esc(g.title)}</h3>${g.lead ? `<p class="muted" style="margin:0 2px 6px">${esc(g.lead)}</p>` : ''}<div class="card">${g.ids.map(card).join('')}</div>`).join('')}
    ${groups.length ? '' : '<p class="empty">No Finance screens are open to your role.</p>'}`;
  el.querySelectorAll('[data-go]').forEach(b => b.onclick = () => go(b.dataset.go));
  const fl = el.querySelector('.fin-flow'); if (fl) fl.addEventListener('toggle', () => { if (!fl.open) { try { localStorage.setItem(SEEN, '1'); } catch { /* ignore */ } } });
}
