import { sb, db, esc, toast, fmtDate, fmtDateTime, confirmDialog } from '../core.js';
import { PRINT_DOCS, CONFIRM_WORD, printedRecently, retentionBanner, approvalState, logLine, listRows } from '../retention.js';

/* Records retention (President only). Shows who is past the review date, lets the President log printed hard copies,
   and approves each batch by hand. Nothing here runs on its own. The database checks every rule again. */
const NEED_SQL = e => /function|schema cache|does not exist/i.test(e?.message || '');

export async function mountRetention(el, ctx) {
  let sel = new Set(), docs = new Set(), note = '', typed = '', pnote = '';
  async function draw() {
    let ov = null;
    try { ov = await db(sb.rpc('v2_retention_overview')); }
    catch (e) { el.innerHTML = `<h3 class="sec">Records retention</h3><div class="card pad"><p class="muted" style="margin:0">${NEED_SQL(e) ? 'Not switched on in the database yet (v127).' : esc(e.message)}</p></div>`; return; }
    const due = ov.due || [], up = ov.upcoming || [], log = ov.log || [], years = Math.round((ov.months || 24) / 12);
    const printed = printedRecently(ov.last_printed);
    const banner = retentionBanner(ov);
    sel = new Set([...sel].filter(id => due.some(d => d.id === id)));
    const st = approvalState({ selected: [...sel], typed, note, printed });
    const person = u => `<div class="m"><b>${esc(u.name)}</b><small>${esc(u.class || '')}${u.student_no ? ' · ' + esc(u.student_no) : ''} · left ${esc(fmtDate(u.left_on))} · review ${esc(fmtDate(u.review_on))}</small></div>`;
    el.innerHTML = `<h3 class="sec">Records retention</h3>
      ${banner ? `<div class="alertbar ${banner.level}"><span>🗂️ ${esc(banner.text)}</span></div>` : ''}
      <div class="card pad"><p style="margin:0 0 6px"><b>How it works</b></p>
        <p class="muted" style="margin:0">A former student’s details and photos are kept for ${years} years after they leave. Then they come here for your review. Nothing is removed on its own: you print the hard copies, log them, then approve each batch. Money records, receipts and violation evidence are never removed here.</p></div>

      <h3 class="sec">1. Hard copies</h3><div class="card pad">
        <p class="muted" style="margin:0 0 8px">All data and records, financial statements, students’ statements of account and the rest must be printed and well documented. Print them from Statements, Balances and Archives, then log what you printed.</p>
        <p style="margin:0 0 8px"><span class="tag ${printed ? 'ok' : 'warn'}">${printed ? 'Logged ' + esc(fmtDateTime(ov.last_printed)) : 'Not logged in the last 12 months'}</span></p>
        ${PRINT_DOCS.map((d, i) => `<label class="row" style="border:0;cursor:pointer;gap:10px;padding:4px 0"><input type="checkbox" data-doc="${i}"${docs.has(d) ? ' checked' : ''} style="width:auto"><span>${esc(d)}</span></label>`).join('')}
        <input id="rtpn" maxlength="200" placeholder="Where the copies are kept, e.g. SAILS office cabinet 2" value="${esc(pnote)}" style="margin-top:8px">
        <button class="btn gold sm" id="rtlog" style="margin-top:8px"${docs.size ? '' : ' disabled'}>Log printed copies</button></div>

      <h3 class="sec">2. Due for review (${due.length})</h3><div class="card${due.length ? '' : ' pad'}">
        ${due.length ? due.map(u => `<label class="row" style="cursor:pointer;gap:10px"><input type="checkbox" data-st="${esc(u.id)}"${sel.has(u.id) ? ' checked' : ''} style="width:auto">${person(u)}</label>`).join('') : '<p class="muted" style="margin:0">No one is past the review date.</p>'}</div>
      ${due.length ? `<div class="card pad" style="margin-top:10px"><p class="muted" style="margin:0 0 8px">Approving replaces the name and student number with “Former student …”, and removes the PIN, sign-in account, login history, push devices, access record, record requests and the photos the student sent. It cannot be undone.</p>
        <input id="rtnote" maxlength="200" placeholder="Note for this batch, e.g. Batch 1, left before 2024" value="${esc(note)}">
        <input id="rttype" placeholder="Type ${CONFIRM_WORD} to confirm" value="${esc(typed)}" autocomplete="off" style="margin-top:8px">
        <p class="muted" id="rtwhy" style="margin:6px 0 0;font-size:.85rem">${esc(st.why)}</p>
        <button class="btn danger sm" id="rtgo" style="margin-top:8px"${st.ok ? '' : ' disabled'}>Approve this batch (${sel.size})</button></div>` : ''}

      <h3 class="sec">Coming up in the next 6 months (${up.length})</h3><div class="card${up.length ? '' : ' pad'}">
        ${up.length ? up.map(u => `<div class="row">${person(u)}</div>`).join('') : '<p class="muted" style="margin:0">No one reaches the review date in the next 6 months.</p>'}</div>
      ${due.length || up.length ? '<button class="btn ghost sm" id="rtx" style="margin-top:10px">Download the list (Excel)</button>' : ''}

      <h3 class="sec">History</h3><div class="card${log.length ? '' : ' pad'}">
        ${log.length ? log.map(e => `<div class="row"><div class="m"><b>${esc(logLine(e))}</b><small>${esc(fmtDateTime(e.at))}</small></div></div>`).join('') : '<p class="muted" style="margin:0">Nothing logged yet.</p>'}</div>`;

    const refresh = () => { const s = approvalState({ selected: [...sel], typed, note, printed }); const go = el.querySelector('#rtgo'); if (go) { go.disabled = !s.ok; go.textContent = `Approve this batch (${sel.size})`; } const w = el.querySelector('#rtwhy'); if (w) w.textContent = s.why; };
    el.querySelectorAll('[data-doc]').forEach(c => c.onchange = () => { const d = PRINT_DOCS[+c.dataset.doc]; c.checked ? docs.add(d) : docs.delete(d); el.querySelector('#rtlog').disabled = !docs.size; });
    el.querySelector('#rtpn').oninput = e => { pnote = e.target.value; };
    el.querySelectorAll('[data-st]').forEach(c => c.onchange = () => { c.checked ? sel.add(c.dataset.st) : sel.delete(c.dataset.st); refresh(); });
    const nn = el.querySelector('#rtnote'); if (nn) nn.oninput = e => { note = e.target.value; refresh(); };
    const tt = el.querySelector('#rttype'); if (tt) tt.oninput = e => { typed = e.target.value; refresh(); };

    el.querySelector('#rtlog').onclick = async () => {
      try { await db(sb.rpc('v2_retention_log_printed', { p_documents: [...docs], p_note: pnote.trim() || null })); toast('Logged'); docs = new Set(); pnote = ''; draw(); }
      catch (x) { toast(x.message, true); } };
    const go = el.querySelector('#rtgo');
    if (go) go.onclick = async () => {
      const names = due.filter(u => sel.has(u.id)).map(u => u.name);
      if (!await confirmDialog(`The personal details of ${names.length} former student${names.length === 1 ? '' : 's'} will be removed for good: ${names.slice(0, 5).join(', ')}${names.length > 5 ? ', …' : ''}. Hard copies stay with you. This cannot be undone.`, { ok: 'Remove', title: 'Approve this batch?', danger: true })) return;
      try { const n = await db(sb.rpc('v2_retention_anonymize', { p_members: [...sel], p_note: note.trim() })); toast(`Done. ${n} former student${n === 1 ? '' : 's'} anonymized.`); sel = new Set(); note = ''; typed = ''; draw(); }
      catch (x) { toast(x.message, true); } };
    const xl = el.querySelector('#rtx');
    if (xl) xl.onclick = async () => {
      try { toast('Preparing Excel…'); const { exportXLSX } = await import('../xlsx.js');
        await exportXLSX({ filename: 'Records-retention-review.xlsx', by: ctx.profile.full_name, sheets: [{ name: 'Review list', title: 'Records retention review', columns: [{ label: 'Name', key: 'name', width: 30 }, { label: 'Student ID', key: 'student_no', width: 16 }, { label: 'Class', key: 'class', width: 14 }, { label: 'Left on', key: 'left_on', width: 14 }, { label: 'Review on', key: 'review_on', width: 14 }, { label: 'Status', key: 'status', width: 16 }], rows: listRows(ov) }] });
        toast('Excel ready'); } catch (x) { toast(x.message, true); } };
  }
  await draw();
}
