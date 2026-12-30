import { sb, db, watch, esc, peso, fmtDate, fmtDateTime, toast, modal, skeleton, uuid, fundOptions, fundLabel, askText, confirmDialog } from '../core.js';
import { exportXLSX } from '../xlsx.js';
import { percentPaid } from '../money.js';
import { isGlobalRole, canManageCharges, pickClass, newChargeRow, isCollecting, collectStatus, collectedBy, ALL_CLASSES, targetUnits } from '../chargescope.js';

export async function mountBalances(el, ctx) {
  const canWrite = !!ctx.collects, canRemind = ctx.can('mayor', 'vp_internal', 'vp_external', 'treasurer', 'auditor'), canWaive = ctx.profile.role === 'treasurer' || ctx.profile.real === 'sails_president' || ctx.can('vp_internal', 'vp_external'), canUndo = ctx.profile.role === 'treasurer';   // the SAILS Treasurer, both SAILS VPs and the SAILS President excuse a charge (v123); only the SAILS Treasurer undoes one; the Class Mayor does neither
  const canCharge = canManageCharges(ctx.profile), canOpen = canCharge, isGlobal = isGlobalRole(ctx.profile);   // the SAILS Treasurer adds, changes and closes charges for any class; the Class Treasurer for the own class
  let units = [], unitSel = (() => { try { return sessionStorage.getItem('sails-unit') || ''; } catch { return ''; } })();   // same class choice as the Treasury screen
  let sel = null, only = 'owing';
  el.innerHTML = skeleton(5);

  async function draw() {
    if (isGlobal && !units.length) { units = await db(sb.from('v2_units').select('id,name').eq('kind', 'section').order('name')).catch(() => []); unitSel = pickClass(units, unitSel); }
    const className = (units.find(u => u.id === unitSel) || {}).name || '';
    const [charges, bal] = await Promise.all([db((q => isGlobal && unitSel ? q.eq('unit_id', unitSel) : q)(sb.from('v2_charges').select('*').order('created_at', { ascending: false }))), db(sb.rpc('v2_balances'))]);
    const open = charges.filter(c => !c.closed);
    if (!sel || !charges.find(c => c.id === sel)) sel = (open[0] || charges[0])?.id;
    const c = charges.find(x => x.id === sel), rows = bal.filter(b => b.charge_id === sel);
    const by = c ? collectedBy(await db(sb.from('v2_entries').select('amount,recorded_by_name,status').eq('charge_id', c.id).eq('kind', 'collection')).catch(() => [])) : [];   // who collected how much
    const paid = rows.filter(r => r.owed <= 0), owing = rows.filter(r => r.owed > 0);
    const totalDue = rows.reduce((s, r) => s + +r.due, 0), totalPaid = rows.reduce((s, r) => s + Math.min(r.paid, r.due), 0);
    const shown = only === 'owing' ? owing : only === 'paid' ? paid : rows;
    el.innerHTML = `${isGlobal && units.length ? `<div class="seg" style="margin-bottom:10px"><label style="display:flex;gap:8px;align-items:center"><small class="muted">Class</small><select id="unitsel" style="width:auto">${units.map(u => `<option value="${u.id}"${u.id === unitSel ? ' selected' : ''}>${esc(u.name)}</option>`).join('')}</select></label></div>` : ''}<div class="bar"><select id="ch" class="grow">${charges.map(x => `<option value="${x.id}"${x.id === sel ? ' selected' : ''}>${esc(x.title)} — ${peso(x.amount)}${x.closed ? ' (closed)' : x.collecting === false ? ' (not open)' : ''}</option>`).join('') || '<option>No charges yet</option>'}</select>
      ${canCharge ? '<button class="btn gold" id="new">+ New charge</button>' : ''}</div>
      ${c ? `<div class="grid"><div class="stat gold"><small>Collected</small><b>${peso(totalPaid)}</b></div><div class="stat"><small>Still owed</small><b>${peso(totalDue - totalPaid)}</b></div><div class="stat"><small>Paid / owing</small><b>${paid.length} / ${owing.length}</b></div></div>
      <div class="prog"><i style="width:${totalDue ? Math.min(100, totalPaid / totalDue * 100) : 0}%"></i></div>
      <div class="bar" style="margin-top:12px"><select id="f" style="width:auto"><option value="owing">Owing</option><option value="paid">Paid</option><option value="all">Everyone</option></select>
        <span class="tag ${isCollecting(c) ? 'ok' : 'warn'}" title="Only the SAILS Treasurer opens a collection">${collectStatus(c)}</span><button class="btn ghost" id="csv">Export (Excel)</button>${canRemind && !c.closed && owing.length ? '<button class="btn" id="rem">🔔 Remind those who owe</button>' : ''}${canCharge ? `<button class="btn ghost" id="fnd" style="margin-left:auto">Fund: ${esc(fundLabel(c.fund))}</button><button class="btn ghost" id="cls" >${c.closed ? 'Reopen charge' : 'Close charge'}</button>${canOpen && !c.closed ? `<button class="btn ${isCollecting(c) ? 'ghost' : 'gold'}" id="opn">${isCollecting(c) ? 'Stop collecting' : 'Open collecting'}</button>${units.length > 1 ? `<button class="btn ghost" id="opnall" title="Every open charge with this title and amount, in all classes">${isCollecting(c) ? 'Stop in all classes' : 'Open in all classes'}</button>` : ''}` : ''}` : ''}</div>
      ${by.length ? `<div class="card pad" style="margin-top:12px"><b>Collected by</b>${by.map(x => `<div class="row" style="padding:6px 0"><div class="m"><b>${esc(x.name)}</b><small>${x.receipts} payment${x.receipts === 1 ? '' : 's'}</small></div><b>${peso(x.total)}</b></div>`).join('')}</div>` : ''}
      <div class="card">${shown.map(r => `<div class="row"><div class="m"><b>${esc(r.name)}</b><small>${r.waived ? `Excused: ${esc(r.waive_reason || '')}` : `Paid ${peso(r.paid)} of ${peso(r.due)}`}</small>${r.paid > 0 && !r.waived && r.owed > 0 ? `<div class="prog mini" role="img" aria-label="${percentPaid(r.paid, r.due)}% paid"><i style="width:${percentPaid(r.paid, r.due)}%"></i></div>` : ''}</div>
        <div style="display:flex;align-items:center;gap:8px"><span class="tag ${r.owed <= 0 ? 'ok' : r.paid > 0 ? 'warn' : 'bad'}">${r.waived ? 'excused' : r.owed <= 0 ? 'paid' : r.paid > 0 ? 'owes ' + peso(r.owed) : 'unpaid'}</span>
        ${canWrite && r.owed > 0 && isCollecting(c) ? `<button class="btn gold sm" data-c="${r.member_id}" data-a="${r.owed}">Collect</button>` : ''}${canWaive && r.owed > 0 && !r.waived ? `<button class="btn ghost sm" data-w="${r.member_id}" title="Excuse this student from the charge">Excuse</button>` : ''}${canUndo && r.waived ? `<button class="btn ghost sm" data-uw="${r.member_id}">Undo</button>` : ''}</div></div>`).join('') || '<p class="empty">Nobody here.</p>'}</div>`
      : `<p class="empty">No charges yet${className ? ' for ' + esc(className) : ''}. A charge is something every student owes, like dues or a contribution.</p>`}`;
    el.querySelector('#ch').onchange = e => { sel = e.target.value; draw(); };
    el.querySelector('#unitsel')?.addEventListener('change', e => { unitSel = e.target.value; sel = null; try { sessionStorage.setItem('sails-unit', unitSel); } catch { /* private window */ } draw().catch(() => {}); });
    const f = el.querySelector('#f'); if (f) { f.value = only; f.onchange = () => { only = f.value; draw(); }; }
    el.querySelector('#new')?.addEventListener('click', newCharge);
    el.querySelector('#rem')?.addEventListener('click', () => remind(c));
    el.querySelector('#csv')?.addEventListener('click', async () => {
      try { toast('Preparing Excel…'); await exportXLSX({ filename: `Alpha-Balances-${c.title.replace(/[^\w]+/g, '-')}.xlsx`, by: ctx.profile.full_name, sheets: [
        { name: 'Balances', title: c.title, subtitle: `${fundLabel(c.fund)} · ₱${c.amount} each${c.closed ? ' · closed' : ''}`, summary: [['Collected', totalPaid, 'money'], ['Still owed', totalDue - totalPaid, 'money'], ['Paid up', paid.length], ['Still owing', owing.length]],
          columns: [{ label: 'Student', key: 'name', width: 32 }, { label: 'Due', key: 'due', type: 'money', total: true }, { label: 'Paid', key: 'paid', type: 'money', total: true }, { label: 'Owed', key: 'owed', type: 'money', total: true }, { label: 'Status', get: r => r.owed <= 0 ? 'Paid' : r.paid > 0 ? 'Owed' : 'Outstanding', type: 'status' }],
          rows: rows.slice().sort((a, b) => (b.owed > 0) - (a.owed > 0) || a.name.localeCompare(b.name)) },
          ...(by.length ? [{ name: 'Collected by', title: c.title, columns: [{ label: 'Collected by', key: 'name', width: 32 }, { label: 'Payments', key: 'receipts' }, { label: 'Total', key: 'total', type: 'money', total: true }], rows: by }] : [])] }); toast('Excel ready'); } catch (e) { toast(e.message, true); } });
    el.querySelector('#fnd')?.addEventListener('click', () => modal(`<h3>Fund for ${esc(c.title)}</h3><p class="muted">Every collection under this charge follows it.</p><form id="ff"><select name="fu">${fundOptions(c.fund)}</select><div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" style="flex:1">Save</button><button type="button" class="btn ghost" id="cx">Cancel</button></div><div class="err" id="er"></div></form>`, (m, close) => { m.querySelector('#cx').onclick = close; m.querySelector('#ff').onsubmit = async e => { e.preventDefault(); try { await db(sb.from('v2_charges').update({ fund: new FormData(e.target).get('fu') || null }).eq('id', c.id)); toast('Fund updated'); close(); } catch (x) { m.querySelector('#er').textContent = x.message; } }; }));
    el.querySelector('#opn')?.addEventListener('click', async () => { const on = !isCollecting(c); try { await db(sb.from('v2_charges').update({ collecting: on }).eq('id', c.id)); toast(on ? 'Open. Class Treasurers can collect now.' : 'Stopped. Collecting is paused.'); draw().catch(() => {}); } catch (e) { toast(/collecting|schema cache/i.test(e.message) ? 'Opening collections is not switched on in the database yet (v125).' : e.message, true); } });
    el.querySelector('#opnall')?.addEventListener('click', async () => { const on = !isCollecting(c); try { const r = await db(sb.from('v2_charges').update({ collecting: on }).eq('title', c.title).eq('amount', c.amount).eq('closed', false).select('id')); toast(`${on ? 'Opened' : 'Stopped'} in ${r.length} class${r.length === 1 ? '' : 'es'}`); draw().catch(() => {}); } catch (e) { toast(e.message, true); } });
    el.querySelector('#cls')?.addEventListener('click', async () => { try { await db(sb.from('v2_charges').update({ closed: !c.closed }).eq('id', c.id)); toast(c.closed ? 'Reopened' : 'Closed'); } catch (e) { toast(e.message, true); } });
    const NEED = e => /function|schema cache|does not exist/i.test(e.message) ? 'Excusing students is not switched on in the database yet. Run the v5 SQL.' : e.message;
    el.querySelectorAll('[data-w]').forEach(b => b.onclick = async () => {
      const who = rows.find(r => r.member_id === b.dataset.w)?.name || 'this student';
      const why = await askText(`Excuse ${who}`, `Reason (they will owe nothing for "${c.title}")`, { ok: 'Excuse' }); if (!why) return;
      try { await db(sb.rpc('v2_waive_charge', { p_charge: sel, p_member: b.dataset.w, p_reason: why })); toast('Excused'); draw(); } catch (e) { toast(NEED(e), true); } });
    el.querySelectorAll('[data-uw]').forEach(b => b.onclick = async () => {
      if (!await confirmDialog('The student will owe this charge again.', { ok: 'Undo excuse', title: 'Undo the excuse?' })) return;
      try { await db(sb.rpc('v2_unwaive_charge', { p_charge: sel, p_member: b.dataset.uw })); toast('Excuse removed'); draw(); } catch (e) { toast(NEED(e), true); } });
    el.querySelectorAll('[data-c]').forEach(b => b.onclick = () => { sessionStorage.setItem('alpha-prefill', JSON.stringify({ member: b.dataset.c, charge: sel, amount: b.dataset.a })); location.hash = '#/staff/treasury'; });
  }


  /* Payment reminder: a phone alert with each student's own amount, only to students who linked their phone in My Status. */
  async function remind(c) {
    let st, roster = [];
    try { st = await db(sb.rpc('v2_reminder_status', { p_charge: c.id })); }
    catch (e) { return toast(/function|schema cache/i.test(e.message) ? 'Reminders are not switched on in the database yet.' : e.message, true); }
    try { roster = await db(sb.rpc('v2_reminder_roster', { p_charge: c.id })); } catch { /* older database: no roster yet */ }
    const recent = st.last && Date.now() - new Date(st.last) < 6 * 3600e3, unreach = roster.filter(r => !r.linked), reach = roster.filter(r => r.linked);
    const text = `Reminder from the Class Treasurer: ${c.title} (${peso(c.amount)} each${c.due_on ? ', due ' + fmtDate(c.due_on) : ''}). Still owing:\n${unreach.map(r => `• ${r.name} — ${peso(r.owed)}`).join('\n')}\nPlease settle with the SAILS Treasurer. Salamat!`;
    modal(`<h3>Remind those who owe</h3><p class="muted" style="margin:0 0 10px">${esc(c.title)} · ${peso(c.amount)} each</p>
      <div class="grid"><div class="stat"><small>Still owe</small><b>${st.owing}</b></div><div class="stat gold"><small>Phone alert works</small><b>${st.reachable}</b></div></div>
      <p class="muted" style="margin:10px 0 0">Each student gets a phone alert with their own amount. Only students who turned on reminders in <b>My Status</b> can be reached.</p>
      ${st.last ? `<p class="muted" style="margin:6px 0 0">Last reminder: ${fmtDateTime(st.last)}${recent ? ' (wait a few hours before sending another)' : ''}</p>` : ''}
      ${roster.length ? `<details style="margin-top:10px"><summary><b>${reach.length}</b> will get the alert · <b>${unreach.length}</b> will not</summary>
        <div class="card" style="max-height:30vh;overflow:auto;margin-top:6px">${roster.map(r => `<div class="row"><div class="m"><b>${esc(r.name)}</b><small>${peso(r.owed)}</small></div><span class="tag ${r.linked ? 'ok' : 'warn'}">${r.linked ? 'alert on' : 'no alert'}</span></div>`).join('')}</div></details>` : ''}
      ${unreach.length ? `<p class="muted" style="margin:10px 0 4px">For those without alerts, copy this and post it in the class group chat:</p><textarea id="tx" rows="5" readonly style="width:100%">${esc(text)}</textarea><button class="btn ghost sm" id="cp" style="margin-top:6px">Copy message</button>` : ''}
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" id="rs" style="flex:1" ${st.reachable && !recent ? '' : 'disabled'}>Send to ${st.reachable} ${st.reachable === 1 ? 'student' : 'students'}</button><button class="btn ghost" id="rc">Cancel</button></div><div class="err" id="er"></div>`,
      (m, close) => {
        m.querySelector('#rc').onclick = close;
        m.querySelector('#cp')?.addEventListener('click', async () => { try { await navigator.clipboard.writeText(text); toast('Message copied'); } catch { const t = m.querySelector('#tx'); t.select(); toast('Select the text and copy it'); } });
        m.querySelector('#rs').onclick = async e => { e.target.disabled = true;
          try { const r = await db(sb.rpc('v2_send_reminder', { p_charge: c.id })); toast(`Reminder sent to ${r.reached} ${r.reached === 1 ? 'student' : 'students'}`); close(); }
          catch (x) { m.querySelector('#er').textContent = x.message; e.target.disabled = false; } };
      });
  }

  function newCharge() {
    const cn = (units.find(u => u.id === unitSel) || {}).name;
    modal(`<h3>New charge</h3><p class="muted">${isGlobal && cn ? `For <b>${esc(cn)}</b>: applies to every active student of that class.` : 'Applies to every active student of your class.'}</p>${isGlobal ? `<form id="cf"><label>Class</label><select name="u">${units.length > 1 ? `<option value="${ALL_CLASSES}">All classes (${units.length})</option>` : ''}${units.map(u => `<option value="${u.id}"${u.id === unitSel ? ' selected' : ''}>${esc(u.name)}</option>`).join('')}</select>` : '<form id="cf">'}<label>Title</label><input name="t" required placeholder="e.g. Foundation Week shirt">
      <label>Amount per student (₱)</label><input name="a" type="number" min="1" step="0.01" required inputmode="decimal"><label>Category</label><select name="cg"><option>Contribution</option><option>Event or activity fund</option><option>Donation</option><option>Fines</option></select><label>Fund</label><select name="fu">${fundOptions('')}</select><label>Due date (optional)</label><input name="d" type="date">
      <label class="ck" style="margin-top:10px"><input type="checkbox" name="op" checked><span>Open for collecting now</span></label>
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" style="flex:1">Create</button><button type="button" class="btn ghost" id="cx">Cancel</button></div><div class="err" id="er"></div></form>`, (m, close) => {
      m.querySelector('#cx').onclick = close;
      m.querySelector('#cf').onsubmit = async e => { e.preventDefault(); const f = new FormData(e.target);
        try { const chosen = f.get('u') || unitSel, targets = isGlobal ? targetUnits(chosen, units) : [chosen]; if (!targets.length) throw new Error('Choose a class'); await db(sb.from('v2_charges').insert(targets.map(t => newChargeRow({ id: uuid(), title: f.get('t'), amount: f.get('a'), due: f.get('d'), fund: f.get('fu'), category: f.get('cg'), by: ctx.profile.full_name, open: f.get('op') === 'on' }, isGlobal, t)))); if (isGlobal && chosen !== ALL_CLASSES && chosen !== unitSel) { unitSel = chosen; sel = null; try { sessionStorage.setItem('sails-unit', unitSel); } catch { /* private window */ } } toast(targets.length > 1 ? `Charge created in ${targets.length} classes` : 'Charge created'); close(); draw().catch(() => {}); }
        catch (x) { m.querySelector('#er').textContent = x.message; } };
    });
  }
  await draw();
  return watch(['v2_charges', 'v2_entries', 'v2_members', 'v2_waivers'], () => draw().catch(() => {}));
}
