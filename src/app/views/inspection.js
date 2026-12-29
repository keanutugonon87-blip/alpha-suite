import { sb, db, watch, esc, fmtDate, skeleton, toast } from '../core.js';
import { buildReports, STAGES, exportRows, statusWord } from '../inspreport.js';
import { overdueList, dueText, dueCounts } from '../followup.js';
import { describeTotals, namesByClass, classRows, requirementRows, needsV120 } from '../inspchecklist.js';

/* Inspection monitor for the SAILS President and the Class Mayor (also shown as a sub-tab of Watch).
   Notifications: every time the SAILS General Marshal opens or closes inspection.
   Current violators, history, and total fines by classroom and by individual.
   Needs v58 (inspections). Everything else comes from the Watch ledger. */
const FINE = 25;   // fine for the 2nd and later offence of a standard that has no fine of its own (as in Watch)
const ATT = /flag|log\s*in|log\s*out|event log/i;
const peso = n => '₱' + Number(n || 0).toLocaleString('en-PH');
const OPEN = ['pending', 'resolve_requested', 'resolve_forwarded'];
const STATUS = { awaiting_approval: 'awaiting approval', pending: 'pending', resolve_requested: 'resolve requested', resolve_forwarded: 'awaiting VP approval', resolved: 'resolved', rejected: 'rejected' };
const SEEN = uid => 'alpha-insp-seen-' + (uid || 'x');
const readSeen = uid => { try { return localStorage.getItem(SEEN(uid)) || ''; } catch { return ''; } };
const writeSeen = (uid, v) => { try { localStorage.setItem(SEEN(uid), v); } catch { /* ignore */ } };

/* Opened and closed events, newest first. */
export const inspEvents = rows => rows.flatMap(i => [
  { at: i.opened_at, kind: 'opened', by: i.opened_by_name, note: i.note },
  ...(i.closed_at ? [{ at: i.closed_at, kind: 'closed', by: i.closed_by_name, note: i.note }] : []),
]).sort((a, b) => String(b.at).localeCompare(String(a.at)));

/* For the dashboards: is an inspection open, and how many events has this person not seen yet? */
export async function inspectionAlerts(uid) {
  const rows = await sb.from('v2_inspections').select('*').order('opened_at', { ascending: false }).limit(20).then(r => r.data || [], () => []);
  const seen = readSeen(uid), ev = inspEvents(rows);
  return { open: rows.find(r => r.status === 'open') || null, unread: ev.filter(e => String(e.at) > seen).length, latest: ev[0] || null };
}

export async function mountInspection(el, ctx) {
  const uid = ctx.profile.user_id || ctx.user?.id;
  let tab = 'notes', q = '', D = null, repOpen = null;
  const CK = {};   // checklist of each inspection, loaded when its report is opened (needs v120)
  const canNames = ctx.can('mayor');   // the list of who was checked: the SAILS President and the Class Mayor (the database enforces it)
  el.innerHTML = skeleton(4);

  async function loadChecks(id) {
    CK[id] = { state: 'loading' };
    try {
      const d = describeTotals(await db(sb.rpc('v2_inspection_check_totals', { p_inspection: id })), D.standards);
      let names = null;
      if (canNames && d.all.checked) names = namesByClass(await db(sb.from('v2_inspection_checks').select('member_id,unit_id,failed,checked_by_name,checked_at').eq('inspection_id', id).limit(2000)), D.members, D.standards);
      CK[id] = { state: 'ready', d, names };
    } catch (e) { CK[id] = { state: needsV120(e) ? 'none' : 'error', msg: e.message || 'error' }; }
    if (repOpen === id && document.contains(el)) paint();
  }

  async function exp(which) {
    try {
      toast('Preparing Excel…');
      const { exportXLSX } = await import('../xlsx.js'), by = ctx.profile.full_name;
      const money = { type: 'money' };
      if (which.startsWith('rep:')) {
        const rp = buildReports(D.insp, D.items).reports.find(x => x.insp.id === which.slice(4)); if (!rp) return;
        const when = t => fmtDate(String(t).slice(0, 10) + 'T00:00:00+08:00'), sm = rp.sum;
        await exportXLSX({ filename: `Alpha-Inspection-Report-${String(rp.insp.opened_at).slice(0, 10)}.xlsx`, by, sheets: [
          { name: 'Summary', title: 'Inspection report: ' + rp.insp.note, subtitle: `Opened ${when(rp.insp.opened_at)} by ${rp.insp.opened_by_name || '?'}${rp.insp.closed_at ? `, closed ${when(rp.insp.closed_at)} by ${rp.insp.closed_by_name || '?'}` : ' (still open)'}`,
            summary: [['Findings', sm.total], ['Students', sm.students], ['Resolved', sm.stages.resolved], ['Still open', sm.total - sm.stages.resolved], ['Past their due date', sm.overdue]],
            columns: [{ label: 'Requirement', key: 'title', width: 34 }, { label: 'Findings', key: 'n' }], rows: sm.byRequirement },
          { name: 'By classroom', title: 'Findings by classroom', columns: [{ label: 'Classroom', key: 'room', width: 24 }, { label: 'Students', key: 'students' }, { label: 'Findings', key: 'n' }], rows: sm.byRoom },
          { name: 'Findings', title: 'Every finding', columns: [{ label: 'Recorded', key: 'date', width: 14 }, { label: 'Student', key: 'name', width: 30 }, { label: 'Classroom', key: 'room', width: 18 }, { label: 'Requirement', key: 'title', width: 28 }, { label: 'Corrective action', key: 'status', width: 22 }, { label: 'Excused', key: 'excused' }, { label: 'Note', key: 'note', width: 34 }, { label: 'Must clear it', key: 'responsible', width: 22 }, { label: 'Clear by', key: 'due', width: 14 }],
            rows: exportRows(rp.items, when, fmtDate) }, ...await checklistSheets(rp.insp.id)] });
        db(sb.rpc('v2_log_export', { p_what: 'Inspection report', p_rows: sm.total })).catch(() => {});
      } else if (which === 'hist') {
        await exportXLSX({ filename: 'Alpha-Inspection-History.xlsx', by, sheets: [{ name: 'Violation history', title: 'Violation history', subtitle: 'Every approved violation, newest first',
          summary: [['Violations', D.rows.length], ['Fines', total(D.rows.filter(v => v.fine)), 'money'], ['Unpaid', owed(D.rows.filter(v => v.fine)), 'money']],
          columns: [{ label: 'Date', key: 'date', width: 14 }, { label: 'Student', key: 'name', width: 30 }, { label: 'Classroom', key: 'room', width: 18 }, { label: 'Violation', key: 'title', width: 32 }, { label: 'Status', key: 'status', width: 18 }, { label: 'Fine', key: 'fine', ...money, total: true }, { label: 'Paid', key: 'paidtxt', width: 10 }],
          rows: D.rows.slice().reverse().map(v => ({ date: v.occurred_on, name: v.name, room: v.room, title: v.title, status: STATUS[v.status] || v.status, fine: v.fine, paidtxt: v.fine ? (v.paid ? 'Paid' : 'Unpaid') : '' })) }] });
      } else {
        const byRoom = group(D.rows, v => v.room), byPerson = group(D.rows.filter(v => v.fine), v => v.member_id);
        await exportXLSX({ filename: 'Alpha-Fines.xlsx', by, sheets: [
          { name: 'By classroom', title: 'Fines by classroom', subtitle: 'Approved violations with a fine', columns: [{ label: 'Classroom', key: 'room', width: 24 }, { label: 'Students', key: 'n' }, { label: 'Violations', key: 'v' }, { label: 'Fines', key: 'tot', ...money, total: true }, { label: 'Unpaid', key: 'ow', ...money, total: true }],
            rows: Object.keys(byRoom).sort().map(r => ({ room: r, n: new Set(byRoom[r].map(v => v.member_id)).size, v: byRoom[r].length, tot: total(byRoom[r]), ow: owed(byRoom[r]) })) },
          { name: 'By individual', title: 'Fines by individual', subtitle: 'Largest unpaid first', columns: [{ label: 'Student', key: 'name', width: 32 }, { label: 'Classroom', key: 'room', width: 18 }, { label: 'Fines', key: 'n' }, { label: 'Total', key: 'tot', ...money, total: true }, { label: 'Unpaid', key: 'ow', ...money, total: true }],
            rows: Object.values(byPerson).sort((a, b) => owed(b) - owed(a) || total(b) - total(a)).map(l => ({ name: l[0].name, room: l[0].room, n: l.length, tot: total(l), ow: owed(l) })) }] });
      }
      toast('Excel ready');
    } catch (e) { toast(e.message || 'Could not make the file', true); }
  }
  async function checklistSheets(id) {
    if (!CK[id]) await loadChecks(id);
    const c = CK[id]; if (c?.state !== 'ready' || !c.d.all.checked) return [];
    const d = c.d, by = Object.fromEntries(d.classes.map(x => [x.unitId, x.unit]));
    const sheets = [
      { name: 'Checklist by requirement', title: 'Checklist by requirement', subtitle: `${d.all.checked} of ${d.all.students} students checked`, summary: [['Students checked', d.all.checked], ['Passed every requirement', d.all.passed]],
        columns: [{ label: 'Requirement', key: 'title', width: 34 }, { label: 'Checked', key: 'checked' }, { label: 'Passed', key: 'passed' }, { label: 'Failed', key: 'failed' }, { label: 'Pass rate', key: 'pass' }], rows: requirementRows(d) },
      { name: 'Checklist by class', title: 'Checklist by class', columns: [{ label: 'Class', key: 'unit', width: 20 }, { label: 'Students', key: 'students' }, { label: 'Checked', key: 'checked' }, { label: 'Coverage', key: 'cov' }, { label: 'Passed all', key: 'passed' }, { label: 'Failed some', key: 'failed' }, { label: 'Pass rate', key: 'pass' }], rows: classRows(d) }];
    if (c.names) sheets.push({ name: 'Who was checked', title: 'Who was checked', subtitle: 'Students who failed are listed first', columns: [{ label: 'Class', key: 'unit', width: 16 }, { label: 'Student', key: 'name', width: 30 }, { label: 'Student ID', key: 'no', width: 14 }, { label: 'Result', key: 'res', width: 12 }, { label: 'Failed', key: 'failed', width: 40 }],
      rows: Object.entries(c.names).flatMap(([u, l]) => l.map(x => ({ unit: by[u] || '', name: x.name, no: x.no, res: x.ok ? 'Passed' : 'Failed', failed: x.failed.join(', ') }))) });
    return sheets;
  }
  async function load() {
    const [insp, members, units, standards, viol, ent] = await Promise.all([
      sb.from('v2_inspections').select('*').order('opened_at', { ascending: false }).limit(60).then(r => r.data || [], () => []),
      db(sb.from('v2_members').select('id,full_name,student_no,unit_id,status')).catch(() => []),
      sb.from('v2_units').select('id,name').then(r => r.data || [], () => []),
      db(sb.from('v2_standards').select('id,title,fine,kind')).catch(() => []),
      db(sb.from('v2_violations').select('id,member_id,standard_id,occurred_on,status,excuse_status,created_at,note,assigned_name,due_on').order('created_at'))
        .catch(() => db(sb.from('v2_violations').select('id,member_id,standard_id,occurred_on,status,excuse_status,created_at').order('created_at'))).catch(() => []),   // the first form needs v100
      sb.from('v2_entries').select('violation_id').not('violation_id', 'is', null).neq('status', 'voided').then(r => r.data || [], () => []),
    ]);
    const mem = Object.fromEntries(members.map(m => [m.id, m])), std = Object.fromEntries(standards.map(s => [s.id, s]));
    const unitName = Object.fromEntries(units.map(u => [u.id, u.name]));
    const room = m => (m && unitName[m.unit_id]) || 'No classroom';
    const paid = new Set(ent.map(x => x.violation_id));
    const counted = viol.filter(v => !['awaiting_approval', 'rejected'].includes(v.status) && !(std[v.standard_id]?.kind) && !ATT.test(std[v.standard_id]?.title || ''));
    const seen = {}, num = {};
    counted.forEach(v => { const s = std[v.standard_id]; if (s && s.fine) return; seen[v.member_id] = (seen[v.member_id] || 0) + 1; num[v.id] = seen[v.member_id]; });
    const fineOf = v => { if (v.excuse_status === 'accepted') return 0; const s = std[v.standard_id]; if (s && s.fine) return Number(s.fine); return (num[v.id] || 0) >= 2 ? FINE : 0; };
    const rows = counted.map(v => { const m = mem[v.member_id]; return { ...v, name: m?.full_name || '?', no: m?.student_no || '', room: room(m), title: std[v.standard_id]?.title || 'Violation', fine: fineOf(v), paid: paid.has(v.id) }; });
    const items = viol.filter(v => !(std[v.standard_id]?.kind) && !ATT.test(std[v.standard_id]?.title || '')).map(v => { const m = mem[v.member_id]; return { id: v.id, created_at: v.created_at, status: v.status, member_id: v.member_id, name: m?.full_name || '?', room: room(m), title: std[v.standard_id]?.title || 'Violation', excused: v.excuse_status === 'accepted', note: v.note || '', assigned_name: v.assigned_name || '', due_on: v.due_on || null }; });
    D = { insp, rows, items, ev: inspEvents(insp), members, standards };
    for (const i of insp) if (i.status === 'open') delete CK[i.id];   // an open inspection keeps changing, so its checklist is read again
    paint();
  }

  const group = (list, keyFn) => { const o = {}; list.forEach(x => { (o[keyFn(x)] = o[keyFn(x)] || []).push(x); }); return o; };
  const owed = l => l.filter(v => !v.paid).reduce((a, v) => a + v.fine, 0), total = l => l.reduce((a, v) => a + v.fine, 0);
  const ago = t => fmtDate(String(t).slice(0, 10) + 'T00:00:00+08:00') + ' ' + new Date(t).toLocaleTimeString('en-PH', { hour: 'numeric', minute: '2-digit', timeZone: 'Asia/Manila' });

  function notes() {
    const seen = readSeen(uid), open = D.insp.find(i => i.status === 'open');
    return `${open ? `<div class="card pad" style="margin-bottom:14px"><b>Inspection is open</b><br><small class="muted">${esc(open.note)} · opened by ${esc(open.opened_by_name || '')} · ${ago(open.opened_at)}</small></div>` : '<div class="card pad" style="margin-bottom:14px"><b>Inspection is closed</b><br><small class="muted">The SAILS General Marshal opens it.</small></div>'}
      <div class="card">${D.ev.map(e => `<div class="row"><div class="m"><b>Inspection ${e.kind}</b><small>${esc(e.note)} · ${esc(e.by || '')} · ${ago(e.at)}</small></div>${String(e.at) > seen ? '<span class="tag warn">new</span>' : ''}</div>`).join('') || '<p class="empty">No inspection has been opened yet.</p>'}</div>`;
  }
  function overdueCard() {
    const today = new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Manila' }), late = overdueList(D.items, today), c = dueCounts(D.items, today);
    if (!late.length) return c.today + c.soon ? `<div class="card pad" style="margin-bottom:14px"><b>${c.today + c.soon} follow-up${c.today + c.soon === 1 ? '' : 's'} due in the next 3 days</b><small class="muted" style="display:block">Nothing is overdue.</small></div>` : '';
    return `<h3 style="margin:0 2px 8px">Overdue follow-ups <span class="muted" style="font-weight:400">· ${late.length}</span></h3><div class="card" style="margin-bottom:14px">${late.slice(0, 30).map(v => `<div class="row"><div class="m"><b>${esc(v.name)}</b><small>${esc(v.title)} · ${esc(v.room)}${v.assigned_name ? ' · to clear: ' + esc(v.assigned_name) : ''}</small></div><span class="tag bad">${esc(dueText(v, today, fmtDate).split(' (')[0])}</span></div>`).join('')}</div>`;
  }
  function now() {
    const open = D.rows.filter(v => OPEN.includes(v.status)), by = group(open, v => v.room);
    return overdueCard() + Object.keys(by).sort().map(r => {
      const people = group(by[r], v => v.member_id);
      return `<h3 style="margin:14px 2px 8px">${esc(r)} <span class="muted" style="font-weight:400">· ${Object.keys(people).length} student${Object.keys(people).length === 1 ? '' : 's'}</span></h3><div class="card">${Object.values(people).map(l => `<div class="row"><div class="m"><b>${esc(l[0].name)}</b><small>${l.length} open · ${esc([...new Set(l.map(v => v.title))].join(', '))}</small></div><div style="text-align:right"><b>${owed(l) ? peso(owed(l)) : '–'}</b></div></div>`).join('')}</div>`;
    }).join('') || '<div class="card"><p class="caught">No student has an open violation.</p></div>';
  }
  function history() {
    const f = q.trim().toLowerCase(), list = D.rows.slice().reverse().filter(v => !f || (v.name + ' ' + v.no + ' ' + v.title + ' ' + v.room).toLowerCase().includes(f)).slice(0, 150);
    return `<div style="display:flex;gap:8px;margin-bottom:10px"><input id="hq" placeholder="Search a name, student ID or violation…" value="${esc(q)}" style="flex:1"><button type="button" class="btn ghost" id="xh">Excel</button></div><div class="card">${list.map(v => `<div class="row"><div class="m"><b>${esc(v.name)}</b><small>${esc(v.title)} · ${esc(v.room)} · ${fmtDate(v.occurred_on)} · ${STATUS[v.status] || v.status}${v.excuse_status === 'accepted' ? ' · excused' : ''}</small></div><div style="text-align:right">${v.fine ? `<b>${peso(v.fine)}</b><small class="muted" style="display:block">${v.paid ? 'paid' : 'unpaid'}</small>` : '<span class="muted">–</span>'}</div></div>`).join('') || '<p class="empty">No violations.</p>'}</div>`;
  }
  function fines() {
    const byRoom = group(D.rows, v => v.room), byPerson = group(D.rows.filter(v => v.fine), v => v.member_id);
    const tot = D.rows.filter(v => v.fine);
    return `<div style="text-align:right;margin-bottom:8px"><button type="button" class="btn ghost sm" id="xf">Excel</button></div><div class="card pad" style="margin-bottom:14px;display:flex;gap:18px;flex-wrap:wrap"><div><small class="muted">All fines</small><div style="font-size:1.3rem;font-weight:700">${peso(total(tot))}</div></div><div><small class="muted">Paid</small><div style="font-size:1.3rem;font-weight:700">${peso(total(tot) - owed(tot))}</div></div><div><small class="muted">Unpaid</small><div style="font-size:1.3rem;font-weight:700">${peso(owed(tot))}</div></div></div>
      <h3 style="margin:0 2px 8px">By classroom</h3><div class="card">${Object.keys(byRoom).sort().map(r => { const l = byRoom[r]; return `<div class="row"><div class="m"><b>${esc(r)}</b><small>${new Set(l.map(v => v.member_id)).size} students · ${l.length} violations</small></div><div style="text-align:right"><b>${peso(total(l))}</b><small class="muted" style="display:block">${peso(owed(l))} unpaid</small></div></div>`; }).join('') || '<p class="empty">No fines yet.</p>'}</div>
      <h3 style="margin:14px 2px 8px">By individual</h3><div class="card">${Object.values(byPerson).sort((a, b) => owed(b) - owed(a) || total(b) - total(a)).map(l => `<div class="row"><div class="m"><b>${esc(l[0].name)}</b><small>${esc(l[0].room)} · ${l.length} fine${l.length === 1 ? '' : 's'}</small></div><div style="text-align:right"><b>${peso(total(l))}</b><small class="muted" style="display:block">${owed(l) ? peso(owed(l)) + ' unpaid' : 'all paid'}</small></div></div>`).join('') || '<p class="empty">No fines yet.</p>'}</div>`;
  }

  function reports() {
    const { reports: list, outside, outsideSum } = buildReports(D.insp, D.items);
    const num = (n, l) => `<div><small class="muted">${l}</small><div style="font-size:1.3rem;font-weight:700">${n}</div></div>`;
    const bar = (n, max) => `<span class="ir-bar" aria-hidden="true"><i style="width:${max ? Math.round(n / max * 100) : 0}%"></i></span>`;
    const checklist = id => {
      const c = CK[id];
      if (!c || c.state === 'loading') return '<h4>Checklist</h4><p class="muted" style="margin:0">Loading…</p>';
      if (c.state === 'none') return '';
      if (c.state === 'error') return `<h4>Checklist</h4><p class="muted" style="margin:0">Could not load the checklist: ${esc(c.msg)}</p>`;
      const d = c.d;
      if (!d.all.checked) return `<h4>Checklist</h4><p class="muted" style="margin:0">${d.hasList ? 'No student was scanned as checked in this inspection.' : 'This inspection was opened before checklists, so it has no list of requirements.'}</p>`;
      const pc = v => v == null ? '–' : v + '%';
      return `<h4>Checklist</h4><p class="muted" style="margin:0 0 6px">${d.all.checked} of ${d.all.students} students checked (${pc(d.all.coveragePct)}). ${d.all.passed} passed every requirement (${pc(d.all.passPct)} of those checked). Only students who were scanned count as checked.</p>
        <h4>Passed, by requirement</h4>${d.byRequirement.map(x => `<div class="ir-line"><span>${esc(x.title)} <small class="muted">· ${x.failed} failed</small></span>${bar(x.passed, x.checked)}<b>${pc(x.passPct)}</b></div>`).join('')}
        <h4>Checked, by class</h4>${d.classes.filter(x => x.checked || x.students).map(x => `<div class="ir-line"><span>${esc(x.unit)} <small class="muted">· ${x.checked} of ${x.students} checked · ${x.passed} passed all</small></span>${bar(x.checked, x.students)}<b>${pc(x.coveragePct)}</b></div>`).join('')}
        ${c.names ? `<h4>Who was checked</h4>${d.classes.filter(x => c.names[x.unitId]).map(x => `<details style="margin:4px 0"><summary><b>${esc(x.unit)}</b> <small class="muted">· ${c.names[x.unitId].length} checked, ${c.names[x.unitId].filter(n => !n.ok).length} failed</small></summary>
          ${c.names[x.unitId].map(n => `<div class="ir-line"><span>${esc(n.name)}${n.failed.length ? ` <small class="muted">· ${esc(n.failed.join(', '))}</small>` : ''}</span><b>${n.ok ? '✓' : '✗'}</b></div>`).join('')}</details>`).join('')}` : ''}`;
    };
    const detail = r => { const sm = r.sum, max = sm.byRequirement[0]?.n || 0;
      return `<div class="ir-detail">${checklist(r.insp.id)}<h4>${'Findings by requirement'}</h4>${sm.byRequirement.map(x => `<div class="ir-line"><span>${esc(x.title)}</span>${bar(x.n, max)}<b>${x.n}</b></div>`).join('') || '<p class="muted">No findings.</p>'}
        <h4>Findings by classroom</h4>${sm.byRoom.map(x => `<div class="ir-line"><span>${esc(x.room)} <small class="muted">· ${x.students} student${x.students === 1 ? '' : 's'}</small></span>${bar(x.n, sm.byRoom[0].n)}<b>${x.n}</b></div>`).join('') || '<p class="muted">No findings.</p>'}
        <h4>Corrective action</h4>${STAGES.map(([k, l, d]) => `<div class="ir-line"><span title="${esc(d)}">${l}</span>${bar(sm.stages[k], sm.total)}<b>${sm.stages[k]}</b></div>`).join('')}
        ${sm.overdue ? `<p class="muted" style="margin:6px 0 0">${sm.overdue} finding${sm.overdue === 1 ? ' is' : 's are'} past the date set for clearing ${sm.overdue === 1 ? 'it' : 'them'}.</p>` : ''}
        ${sm.waitingApproval || sm.rejected ? `<p class="muted" style="margin:6px 0 0">Not counted as findings: ${sm.waitingApproval} waiting for approval, ${sm.rejected} rejected.</p>` : ''}
        ${sm.excused ? `<p class="muted" style="margin:6px 0 0">${sm.excused} accepted excuse${sm.excused === 1 ? '' : 's'}, with no fine.</p>` : ''}
        <div style="margin-top:10px"><button type="button" class="btn ghost sm" data-xr="${r.insp.id}">Excel</button></div></div>`; };
    const card = r => { const i = r.insp, sm = r.sum, isOpen = repOpen === i.id;
      return `<div class="card pad" style="margin-bottom:10px"><div style="display:flex;justify-content:space-between;gap:8px;align-items:flex-start"><div class="m" style="cursor:pointer" data-ro="${i.id}"><b>${esc(i.note)}</b><small style="display:block">${ago(i.opened_at)} to ${r.open ? 'now' : ago(i.closed_at)} · ${esc(r.lasted)}</small><small class="muted" style="display:block">Opened by ${esc(i.opened_by_name || '?')}${i.closed_by_name ? ' · closed by ' + esc(i.closed_by_name) : ''}</small></div><span class="tag ${r.open ? 'warn' : ''}">${r.open ? 'Open now' : 'Closed'}</span></div>
        <div style="display:flex;gap:18px;flex-wrap:wrap;margin-top:8px">${num(sm.total, 'Findings')}${num(sm.students, 'Students')}${num(sm.stages.resolved, 'Resolved')}${num(sm.resolvedPct + '%', 'Cleared')}${sm.overdue ? num(sm.overdue, 'Overdue') : ''}</div>
        ${r.versus ? `<small class="muted" style="display:block;margin-top:6px">${esc(r.versus)}</small>` : ''}
        ${isOpen ? detail(r) : '<small class="muted" style="display:block;margin-top:6px">Tap the title for the full report.</small>'}</div>`; };
    return `<p class="muted" style="margin:0 2px 8px">One report for each inspection the SAILS General Marshal opened and closed. A violation counts toward the inspection that was open when it was recorded. Every change to a violation stays in the audit trail.</p>
      ${list.map(card).join('') || '<div class="card pad"><p class="empty">No inspection has been opened yet.</p></div>'}
      ${outside.length ? `<div class="card pad" style="margin-bottom:10px"><b>Not tied to an inspection</b><small class="muted" style="display:block">${outsideSum.total} finding${outsideSum.total === 1 ? '' : 's'} recorded before inspections were opened and closed, or while none was open. They still count in Current violators, History and Fines.</small></div>` : ''}`;
  }

  function paint() {
    if (tab === 'reports' && repOpen && !CK[repOpen]) loadChecks(repOpen);
    const unread = D.ev.filter(e => String(e.at) > readSeen(uid)).length;
    const T = [['notes', 'Notifications' + (unread ? ` (${unread})` : '')], ['now', 'Current violators'], ['hist', 'History'], ['fines', 'Fines'], ['reports', 'Reports']];
    el.innerHTML = `<div class="subtabs" role="tablist">${T.map(([id, l]) => `<button type="button" role="tab" aria-selected="${id === tab}" data-t="${id}">${esc(l)}</button>`).join('')}</div>
      ${tab === 'notes' && unread ? '<div style="text-align:right;margin:-4px 0 8px"><button type="button" class="btn ghost sm" id="mr">Mark all read</button></div>' : ''}
      ${{ notes, now, hist: history, fines, reports }[tab]()}`;
    el.querySelectorAll('[data-t]').forEach(b => b.onclick = () => { tab = b.dataset.t; paint(); });
    el.querySelector('#mr')?.addEventListener('click', () => { writeSeen(uid, new Date().toISOString()); paint(); });
    el.querySelector('#xh')?.addEventListener('click', () => exp('hist'));
    el.querySelector('#xf')?.addEventListener('click', () => exp('fines'));
    el.querySelectorAll('[data-ro]').forEach(b => b.onclick = () => { repOpen = repOpen === b.dataset.ro ? null : b.dataset.ro; paint(); });
    el.querySelectorAll('[data-xr]').forEach(b => b.onclick = () => exp('rep:' + b.dataset.xr));
    const hq = el.querySelector('#hq'); if (hq) hq.oninput = () => { q = hq.value; const p = hq.selectionStart; paint(); const n = el.querySelector('#hq'); n.focus(); n.setSelectionRange(p, p); };
  }

  await load();
  watch(['v2_inspections', 'v2_violations', 'v2_entries'], () => { if (document.contains(el)) load().catch(() => {}); });
}
