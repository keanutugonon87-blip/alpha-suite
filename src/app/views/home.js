import { sb, db, esc, peso, ROLE_LABEL, skeleton, watch, todayISO, toast, toastUndo, modal, fmtDate } from '../core.js';
import { deskItems } from './inbox.js';
import { ymManila } from '../money.js';
import { t, tt, getLang } from '../i18n.js';

/* Today: the first screen after sign-in. It shows what needs this officer, by role, and a quick view of the class. */
const quiet = p => Promise.resolve(p).then(r => (r && r.error ? null : r), () => null);
const count = q => quiet(q).then(r => (r ? r.count || 0 : null));
const go = h => { location.hash = '#/staff/' + h; };

/* Your duties today: tick them off; add a short note (for example "3 late, 1 out of uniform"). */
const DUE = d => { const n = Math.round((new Date(d + 'T00:00:00+08:00') - new Date(todayISO() + 'T00:00:00+08:00')) / 864e5); return n < 0 ? `overdue by ${-n} day${n === -1 ? '' : 's'}` : n === 0 ? 'due today' : n === 1 ? 'due tomorrow' : `due in ${n} days`; };
function dutyCard(list) {
  if (!list || !list.length) return '';
  const done = list.filter(d => d.done).length, pct = Math.round(100 * done / list.length);
  return `<h3 class="sec">${t('dutiesToday')}</h3><div class="card" id="duties">
    <div class="pad" style="padding-bottom:0"><div style="display:flex;justify-content:space-between;gap:8px"><b>${done === list.length ? t('allDone') : tt('dutiesDone', done, list.length)}</b><span class="muted">${pct}%</span></div><div class="prog" role="img" aria-label="${pct} percent of today's duties done"><i style="width:${pct}%"></i></div></div>
    ${list.map(d => `<div class="row duty${d.done ? ' done' : ''}"><button class="dbox" data-duty="${d.id}" role="checkbox" aria-checked="${d.done}" aria-label="${esc(d.title)}"><span aria-hidden="true">${d.done ? '✓' : ''}</span></button>
      <div class="m"><b>${esc(d.title)}</b>${d.detail ? `<small>${esc(d.detail)}</small>` : ''}${d.repeat === 'once' && d.due_on ? `<small class="${!d.done && d.due_on < todayISO() ? 'err' : ''}">One-off task, ${DUE(d.due_on)}</small>` : ''}${d.note ? `<small>📝 ${esc(d.note)}</small>` : ''}</div>
      <button class="btn ghost sm" data-dnote="${d.id}">${d.note ? t('editNote') : t('note')}</button></div>`).join('')}</div>`;
}
function wireDuties(el, list, redraw) {
  const find = id => (list || []).find(d => d.id === id);
  el.querySelectorAll('[data-duty]').forEach(b => b.onclick = async () => {
    const d = find(b.dataset.duty); if (!d) return; b.disabled = true;
    try { await db(sb.rpc('v2_duty_tick_off', { p_duty: d.id, p_done: !d.done, p_note: d.done ? null : d.note || null })); await redraw();
      const undo = () => db(sb.rpc('v2_duty_tick_off', { p_duty: d.id, p_done: d.done, p_note: d.note || null })).then(redraw).catch(x => toast(x.message, true));
      toastUndo(d.done ? 'Marked not done.' : 'Marked done.', undo); }
    catch (x) { toast(x.message, true); b.disabled = false; }
  });
  el.querySelectorAll('[data-dnote]').forEach(b => b.onclick = () => {
    const d = find(b.dataset.dnote); if (!d) return;
    modal(`<h3>Note for this duty</h3><p class="muted">${esc(d.title)}</p><form id="nf"><input name="n" maxlength="200" value="${esc(d.note || '')}" placeholder="For example: 3 late, 1 out of uniform"><p class="muted" style="margin:6px 0 0">Saving a note also marks the duty done.</p>
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" style="flex:1">Save note</button><button type="button" class="btn ghost" id="x">Cancel</button></div></form>`, (m, close) => {
      m.querySelector('#x').onclick = close;
      m.querySelector('#nf').onsubmit = async e => { e.preventDefault(); try { await db(sb.rpc('v2_duty_tick_off', { p_duty: d.id, p_done: true, p_note: new FormData(e.target).get('n') })); close(); toast('Saved'); await redraw(); } catch (x) { toast(x.message, true); } };
    });
  });
}

/* Approved meetings and programs from the SAILS VPs, for the Class Mayor (read only) */
function vpCard(rows) {
  if (!rows || !rows.length) return '';
  return `<h3 class="sec">From the SAILS VPs</h3><div class="card">${rows.map(r => `<div class="row" style="display:block"><b>${esc(r.title)}</b>
    <small class="muted" style="display:block">${esc([r.kind === 'program' ? 'Program' : 'Meeting', fmtDate(r.held_on), r.held_at, r.venue].filter(Boolean).join(' · '))}</small>
    ${r.agenda ? `<small style="display:block;margin-top:2px">${esc(r.agenda)}</small>` : ''}${r.assigned ? `<small class="muted" style="display:block">Assigned: ${esc(r.assigned)}</small>` : ''}</div>`).join('')}</div>`;
}

export async function mountHome(el, ctx) {
  const role = ctx.profile.role, can = ctx.can;
  el.innerHTML = skeleton(5);

  async function draw() {
    const today = todayISO(), week = new Date(Date.now() + 7 * 864e5).toLocaleDateString('en-CA', { timeZone: 'Asia/Manila' });
    const prevMonth = ymManila(new Date(Date.now() - 31 * 864e5));
    const desk = await deskItems(ctx).catch(() => []);
    const [pending, vioWait, dueSoon, requests, closes, apprMonth, signup, sec, tre, vioOpen, duties, vpUp] = await Promise.all([
      can('mayor', 'vp_internal', 'vp_external', 'auditor', 'treasurer') ? count(sb.from('v2_entries').select('id', { count: 'exact', head: true }).eq('status', 'pending')) : null,
      can('mayor', 'vp_internal', 'vp_external', 'secretary') ? count(sb.from('v2_violations').select('id', { count: 'exact', head: true }).in('status', ['awaiting_approval', 'resolve_requested', 'resolve_forwarded'])) : null,
      can('mayor', 'vp_internal', 'vp_external', 'treasurer', 'auditor', 'secretary') ? quiet(sb.from('v2_charges').select('id,title,due_on').eq('closed', false).not('due_on', 'is', null).lte('due_on', week)).then(r => r ? r.data || [] : null) : null,
      can('mayor') ? count(sb.from('v2_profiles').select('user_id', { count: 'exact', head: true }).eq('role', 'pending')) : null,
      can('mayor', 'treasurer') ? quiet(sb.from('v2_month_close').select('month,status')).then(r => r ? r.data || [] : null) : null,
      can('mayor', 'treasurer') ? quiet(sb.from('v2_entries').select('id', { count: 'exact', head: true }).eq('status', 'approved').gte('occurred_at', prevMonth + '-01T00:00:00+08:00').lt('occurred_at', prevMonth + '-31T23:59:59+08:00')).then(r => r ? r.count || 0 : null) : null,
      can('mayor', 'vp_internal', 'vp_external', 'secretary', 'treasurer') ? quiet(sb.rpc('v2_signup_status')).then(r => r ? r.data || null : null) : null,
      can('mayor', 'vp_internal', 'vp_external') ? quiet(sb.rpc('v2_security_overview')).then(r => r ? r.data || null : null) : null,
      quiet(sb.rpc('v2_public_treasury')).then(r => r ? r.data || null : null),
      quiet(sb.rpc('v2_public_standing')).then(r => r ? r.data || null : null),
      quiet(sb.rpc('v2_my_duties')).then(r => r ? r.data || [] : null),
      role === 'mayor' ? quiet(sb.rpc('v2_vp_upcoming')).then(r => r ? r.data || [] : null) : null,
    ]);
    const items = [];
    if (pending) items.push(['💰', getLang() === 'ceb' ? tt('entriesWait', pending + ' ka entry') : tt('entriesWait', `${pending} entr${pending === 1 ? 'y' : 'ies'}`), can('mayor') ? t('reviewApprove') : t('waitMayor'), 'treasury']);
    if (vioWait) items.push(['🛡️', getLang() === 'ceb' ? tt('violNeed', vioWait) : `${vioWait} violation item${vioWait === 1 ? '' : 's'} need a decision`, t('approvalsRes'), 'watch']);
    if (dueSoon && dueSoon.length) items.push(['📅', getLang() === 'ceb' ? tt('chargesDue', dueSoon.length) : `${dueSoon.length} charge${dueSoon.length === 1 ? '' : 's'} due within a week or late`, dueSoon.slice(0, 2).map(c => c.title).join(', '), 'balances']);
    if (requests) items.push(['👤', `${requests} officer access request${requests === 1 ? '' : 's'}`, 'Assign a role or reject', 'accounts']);
    if (closes && apprMonth && !closes.some(c => c.month === prevMonth && c.status === 'closed')) items.push(['🔒', 'Last month is not closed yet', 'Count the money, then close the month', 'treasury']);
    if (sec && sec.locked_now.length) items.push(['🚨', `${sec.locked_now.length} student${sec.locked_now.length === 1 ? ' is' : 's are'} locked out`, sec.locked_now.slice(0, 3).map(l => l.name).join(', '), 'system']);
    const nopin = signup ? signup.filter(m => !m.has_pin).length : 0;
    if (signup && nopin) items.push(['📲', tt('noPinYet', nopin, signup.length), t('sendRemind'), 'system']);

    desk.forEach(d => items.push(d));

    const stat = (l, v, cls = '') => `<div class="stat ${cls}"><small>${l}</small><b>${v}</b></div>`;
    const first = role === 'vp_internal' || (role === 'mayor' && ctx.mode === 'class');
    const needs = `      <h3 class="sec">${items.length ? (first ? `Waiting for you · ${items.length}` : t('needsYou')) : t('allClear')}</h3>
      <div class="card">${items.length ? items.map(([ic, t, s, h]) => `<button class="row todo-row" data-go="${h}" style="width:100%;background:none;border:0;border-bottom:1px solid var(--line);text-align:left;cursor:pointer"><span style="font-size:1.3rem;margin-right:10px">${ic}</span><div class="m"><b>${esc(t)}</b><small>${esc(s)}</small></div><span aria-hidden="true">›</span></button>`).join('')
        : `<p class="empty"><b>${t('nothingWaiting')}</b>New approvals, due dates and sign-in problems will show up here.</p>`}</div>`;
    el.innerHTML = `<div class="card pad"><small class="muted">${new Date().toLocaleDateString('en-PH', { weekday: 'long', month: 'long', day: 'numeric', timeZone: 'Asia/Manila' })}</small>
      <h2 style="margin:2px 0 0;border:0;padding:0">${t('hello')}, ${esc(ctx.profile.full_name.split(' ')[0])}</h2><small class="muted">${ROLE_LABEL[role]}</small>${role === 'class_secretary' ? '<p class="muted" style="margin:8px 0 0">You answer to the <b>SAILS Secretary</b>, who sends you directives. The SAILS President oversees every officer and can direct you too. The attendance you take goes to the SAILS VP External.</p>' : ''}</div>
      ${first ? needs : ''}${dutyCard(duties)}${vpCard(vpUp)}
      ${first ? '' : needs}
      <h3 class="sec">${t('classNow')}</h3>
      <div class="grid">${tre ? stat(t('fundBal'), peso(tre.balance), 'gold') : ''}${vioOpen ? stat(t('openViol'), vioOpen.length) : ''}${signup ? stat(t('havePin'), `${signup.length - nopin} / ${signup.length}`) : ''}</div>`;
    el.querySelectorAll('[data-go]').forEach(b => b.onclick = () => go(b.dataset.go));
    wireDuties(el, duties, draw);
  }
  await draw();
  return watch(['v2_entries', 'v2_charges', 'v2_violations', 'v2_profiles', 'v2_budget_requests', 'v2_liquidations', 'v2_office_records', 'v2_vp_meetings', 'v2_vp_partners', 'v2_vp_activities', 'v2_vp_delegations'], () => draw().catch(() => {}));
}
