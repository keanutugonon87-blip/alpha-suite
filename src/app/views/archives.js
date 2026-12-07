import { sb, db, watch, esc, fmtDate, fmtDateTime, toast, modal, skeleton, confirmDialog } from '../core.js';
import { filterDocs, years, owners, detailRows, historyLines, historyNotReady } from '../archivefilter.js';

/* Archives: the official minutes and other non-confidential documents that the students can read in Records.
   The SAILS Secretary writes them, the SAILS VP Internal reviews them, and the SAILS President gives the final decision and publishes them to everyone.
   A Class Secretary reads published documents and can send an appeal when something is wrong. Needs the v86 and v87 SQL. */
export const KINDS = { minutes: 'Minutes', resolution: 'Resolution', cbl: 'CBL and amendments', membership: 'Membership records', election: 'Election documents', plan: 'Annual plan', accomplishment: 'Accomplishment report', financial: 'Financial report', inventory: 'Inventory and turnover', other: 'Other' };
const ST = { draft: ['Draft', ''], returned: ['Returned', 'bad'], review: ['Waiting for the VP Internal', 'warn'], pending: ['Waiting for the President', 'warn'], published: ['Published', 'ok'] };
const missing = e => /relation|schema cache|does not exist|function/i.test(e?.message || '');

export async function mountArchives(el, ctx) {
  const isSec = ctx.profile.role === 'secretary', isPres = ctx.profile.real === 'sails_president', isVpi = ctx.profile.role === 'vp_internal' && !isPres, isCS = ctx.profile.role === 'class_secretary';
  let rows = [], appeals = [], kind = 'all', open = null, q = '', year = 'all', owner = 'all';
  const isStaff = isSec || isVpi || isPres, filtered = () => q.trim() || kind !== 'all' || year !== 'all' || owner !== 'all';
  el.innerHTML = skeleton(3);
  async function load() {
    const r = await sb.from('v2_archive').select('*').order('on_date', { ascending: false }).order('created_at', { ascending: false }).limit(300);
    if (r.error) { el.innerHTML = `<div class="card pad"><p class="empty">${esc(missing(r.error) ? 'Run the v86 SQL in Supabase first (supabase/v86_archives.sql).' : r.error.message)}</p></div>`; return; }
    rows = r.data || [];
    appeals = await sb.from('v2_archive_appeals').select('*').order('created_at', { ascending: false }).limit(200).then(x => x.error ? [] : x.data || [], () => []);
    draw();
  }
  const card = r => {
    const [word, tone] = ST[r.status] || [r.status, ''], isOpen = open === r.id;
    const acts = [];
    if (isSec && ['draft', 'returned'].includes(r.status)) acts.push(`<button class="btn gold sm" data-a="send" data-id="${r.id}">Send for approval</button>`, `<button class="btn ghost sm" data-a="edit" data-id="${r.id}">Edit</button>`, `<button class="btn ghost sm" data-a="del" data-id="${r.id}">Delete</button>`);
    if (isVpi && r.status === 'review') acts.push(`<button class="btn gold sm" data-a="vok" data-id="${r.id}">Send to the President</button>`, `<button class="btn ghost sm" data-a="vno" data-id="${r.id}">Return to the Secretary</button>`);
    if (isPres && r.status === 'pending') acts.push(`<button class="btn gold sm" data-a="ok" data-id="${r.id}">Approve and publish</button>`, `<button class="btn ghost sm" data-a="back" data-id="${r.id}">Return</button>`);
    if (isPres && r.status === 'published') acts.push(`<button class="btn ghost sm" data-a="back" data-id="${r.id}">Take down</button>`);
    if (isCS && r.status === 'published') acts.push(`<button class="btn ghost sm" data-a="appeal" data-id="${r.id}">Appeal a problem</button>`);
    const aps = appeals.filter(x => x.archive_id === r.id);
    const apHtml = aps.length ? `<div style="margin-top:10px">${aps.map(x => `<div class="row" style="display:block;padding:8px 0"><small><b>Appeal</b> from ${esc(x.by_name || 'Class Secretary')} · ${fmtDateTime(x.created_at)} · <span class="tag ${x.status === 'open' ? 'warn' : 'ok'}">${x.status === 'open' ? 'Open' : 'Answered'}</span></small><p style="margin:4px 0 0">${esc(x.note)}</p>${x.reply ? `<p class="muted" style="margin:4px 0 0">${esc(x.resolved_by_name || '')}: ${esc(x.reply)}</p>` : ''}${x.status === 'open' && (isSec || isVpi || isPres) ? `<div style="margin-top:6px"><button class="btn ghost sm" data-a="answer" data-ap="${x.id}">Answer</button></div>` : ''}</div>`).join('')}</div>` : '';
    return `<div class="card pad" style="margin-bottom:10px"><div style="display:flex;justify-content:space-between;gap:8px;align-items:flex-start"><div class="m" style="cursor:pointer" data-open="${r.id}"><b>${esc(r.title)}</b><small>${esc([r.ref_no, KINDS[r.kind], fmtDate(r.on_date + 'T00:00:00+08:00')].filter(Boolean).join(' · '))}</small></div><span class="tag ${tone}">${word}</span></div>
      <small class="muted" style="display:block;margin-top:4px">By ${esc(r.created_by_name || 'SAILS Secretary')}${r.vpi_at ? ` · reviewed by ${esc(r.vpi_name || 'SAILS VP Internal')}` : ''}${r.published_at ? ` · approved by ${esc(r.decided_by_name || 'SAILS President')} ${fmtDateTime(r.published_at)}` : r.submitted_at && ['review', 'pending'].includes(r.status) ? ' · sent ' + fmtDateTime(r.submitted_at) : ''}</small>
      ${r.note && r.status === 'returned' ? `<p style="margin:8px 0 0"><b>${esc(r.decided_by_name || 'SAILS President')}:</b> ${esc(r.note)}</p>` : ''}
      ${isOpen ? `${r.body ? `<div style="margin-top:8px;white-space:pre-wrap">${esc(r.body)}</div>` : ''}${r.link ? `<p style="margin:8px 0 0"><a href="${esc(r.link)}" target="_blank" rel="noopener noreferrer">Open the document</a></p>` : ''}<dl class="ar-meta">${detailRows(r, fmtDateTime, x => fmtDate(x + 'T00:00:00+08:00')).map(([k, v]) => `<dt>${esc(k)}</dt><dd>${esc(v)}</dd>`).join('')}</dl>${isStaff ? `<button class="btn ghost sm" data-a="hist" data-id="${r.id}">History of changes</button>` : ''}` : `<small class="muted" style="display:block;margin-top:4px">Tap the title to read it and see the details.</small>`}
      ${acts.length ? `<div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:10px">${acts.join('')}</div>` : ''}${apHtml}</div>`;
  };
  function draw() {
    const f = { q, kind, year, owner }, keep = list => filterDocs(list, f);
    const need = keep(rows.filter(r => isSec ? ['draft', 'returned'].includes(r.status) : isVpi ? r.status === 'review' : isPres && r.status === 'pending'));
    const wait = keep(rows.filter(r => ['review', 'pending'].includes(r.status) && !(isSec ? ['draft', 'returned'].includes(r.status) : isVpi ? r.status === 'review' : isPres && r.status === 'pending')));
    const allPub = rows.filter(r => r.status === 'published'), pub = keep(allPub);
    const sect = (h, list) => list.length ? `<h4 style="margin:14px 2px 6px">${h} (${list.length})</h4>${list.map(card).join('')}` : '';
    const opt = (v, cur, label) => `<option value="${esc(v)}"${String(cur) === String(v) ? ' selected' : ''}>${esc(label)}</option>`;
    el.innerHTML = `<p class="muted" style="margin:0 2px 8px">The official minutes and other non-confidential documents. The SAILS Secretary writes them, the SAILS VP Internal reviews them, and the SAILS President gives the final decision. Once approved, every student can read them in Records.${isCS ? ' You can read them and send an appeal when something is wrong.' : ''}</p>
      ${isSec ? '<div class="bar"><span class="grow"></span><button class="btn gold sm" id="ar-new">+ New document</button></div>' : ''}
      <div class="card pad ar-filters"><label for="ar-q" class="sr-only">Search</label><input id="ar-q" type="search" value="${esc(q)}" placeholder="Search title, reference, owner or text" autocomplete="off">
        <div class="ar-row"><select id="ar-k" aria-label="Kind"><option value="all">All kinds</option>${Object.entries(KINDS).map(([k, n]) => opt(k, kind, n)).join('')}</select>
        <select id="ar-y" aria-label="Year"><option value="all">Any year</option>${years(rows).map(y => opt(y, year, y)).join('')}</select>
        <select id="ar-o" aria-label="Added by"><option value="all">Anyone</option>${owners(rows).map(o => opt(o, owner, o)).join('')}</select></div>
        ${filtered() ? `<small class="muted">${need.length + wait.length + pub.length} document${need.length + wait.length + pub.length === 1 ? '' : 's'} match · <button class="linklike" id="ar-clear" type="button">Clear filters</button></small>` : ''}</div>
      ${sect(isSec ? 'Needs you' : 'Waiting for your approval', need)}${sect('In review', wait)}
      <h4 style="margin:14px 2px 6px">Published</h4>
      ${pub.length ? pub.map(card).join('') : `<div class="card pad"><p class="empty">${allPub.length ? 'No published document matches these filters.' : 'Nothing published yet.'}</p></div>`}`;
    const qi = el.querySelector('#ar-q'); qi.oninput = () => { q = qi.value; const pos = qi.selectionStart; draw(); const n = el.querySelector('#ar-q'); n.focus(); n.setSelectionRange(pos, pos); };
    el.querySelector('#ar-y').onchange = e => { year = e.target.value; draw(); };
    el.querySelector('#ar-o').onchange = e => { owner = e.target.value; draw(); };
    el.querySelector('#ar-clear')?.addEventListener('click', () => { q = ''; kind = 'all'; year = 'all'; owner = 'all'; draw(); });
    el.querySelector('#ar-k').onchange = e => { kind = e.target.value; draw(); };
    el.querySelectorAll('[data-open]').forEach(b => b.onclick = () => { open = open === b.dataset.open ? null : b.dataset.open; draw(); });
    el.querySelector('#ar-new')?.addEventListener('click', () => form(null));
    el.querySelectorAll('[data-a]').forEach(b => b.onclick = () => act(b.dataset.a, rows.find(r => r.id === b.dataset.id), b.dataset.ap));
  }
  function form(r) {
    modal(`<h3>${r ? 'Edit document' : 'New archive document'}</h3><form id="f"><label>Kind</label><select name="k">${Object.entries(KINDS).map(([k, n]) => `<option value="${k}"${r && r.kind === k ? ' selected' : ''}>${esc(n)}</option>`).join('')}</select>
      <label>Title</label><input name="t" required maxlength="120" value="${esc(r?.title || '')}" placeholder="Minutes of the General Assembly, Nov 28"><label>Date of the document</label><input name="o" type="date" value="${esc(r?.on_date || '')}">
      <label>Text (the minutes, the resolution)</label><textarea name="b" rows="8" maxlength="6000">${esc(r?.body || '')}</textarea>
      <label>Or a link to the document (https://)</label><input name="l" type="url" maxlength="300" value="${esc(r?.link || '')}" placeholder="https://drive.google.com/…">
      <p class="muted" style="margin:8px 0 0">Only non-confidential documents. The SAILS VP Internal reviews it, then the SAILS President decides.</p>
      <div style="display:flex;gap:8px;margin-top:14px;flex-wrap:wrap"><button class="btn gold" style="flex:1" data-go="send">Save and send for approval</button><button type="button" class="btn ghost" data-go="save">Save draft</button><button type="button" class="btn ghost" id="cx">Cancel</button></div><div class="err" id="er"></div></form>`, (m, close) => {
      m.querySelector('#cx').onclick = close;
      const f = m.querySelector('#f'); let how = 'send';
      m.querySelectorAll('[data-go]').forEach(b => b.onclick = () => { how = b.dataset.go; f.requestSubmit ? f.requestSubmit() : f.dispatchEvent(new Event('submit', { cancelable: true })); });
      f.onsubmit = async e => { e.preventDefault(); const d = new FormData(f); m.querySelectorAll('button').forEach(b => b.disabled = true);
        try { const id = await db(sb.rpc('v2_archive_save', { p_id: r?.id || null, p_kind: d.get('k'), p_title: d.get('t'), p_on: d.get('o') || null, p_body: d.get('b'), p_link: d.get('l') }));
          if (how === 'send') await db(sb.rpc('v2_archive_submit', { p_id: id }));
          toast(how === 'send' ? 'Sent to the SAILS VP Internal' : 'Draft saved'); close(); load(); }
        catch (x) { m.querySelector('#er').textContent = x.message; m.querySelectorAll('button').forEach(b => b.disabled = false); } };
    });
  }
  function reason(title, go, label, ask = 'Reason (the Secretary will see it)') {
    modal(`<h3>${esc(title)}</h3><form id="f"><label>${esc(ask)}</label><textarea name="n" rows="3" maxlength="300" required></textarea>
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" style="flex:1">${label}</button><button type="button" class="btn ghost" id="cx">Cancel</button></div><div class="err" id="er"></div></form>`, (m, close) => {
      m.querySelector('#cx').onclick = close;
      m.querySelector('#f').onsubmit = async e => { e.preventDefault(); try { await go(new FormData(e.target).get('n')); close(); load(); } catch (x) { m.querySelector('#er').textContent = x.message; } };
    });
  }
  async function history(r) {
    let ev; try { ev = historyLines(await db(sb.rpc('v2_archive_history', { p_id: r.id }))); }
    catch (x) { return toast(historyNotReady(x) ? 'The history needs the v99 SQL in Supabase first.' : x.message, true); }
    modal(`<h3 style="margin:0 0 2px">History of changes</h3><p class="muted" style="margin:0 0 8px">${esc(r.title)}</p>
      ${ev.length ? `<ol class="ar-hist">${ev.map(e => `<li><span>${esc(e.text)}</span><small>${esc(fmtDateTime(e.at))}</small></li>`).join('')}</ol>` : '<p class="empty">No changes are recorded for this document.</p>'}
      <button class="btn ghost" id="hx" style="width:100%;margin-top:12px">Close</button>`, (m, close) => { m.querySelector('#hx').onclick = close; });
  }
  async function act(a, r, apId) {
    if (a === 'answer') return reason('Answer the appeal', n => db(sb.rpc('v2_archive_appeal_resolve', { p_id: apId, p_reply: n })).then(() => toast('Answered')), 'Send answer', 'Your answer');
    if (!r) return;
    try {
      if (a === 'hist') return history(r);
      if (a === 'edit') return form(r);
      if (a === 'send') { await db(sb.rpc('v2_archive_submit', { p_id: r.id })); toast('Sent to the SAILS VP Internal'); return load(); }
      if (a === 'vok') { await db(sb.rpc('v2_archive_review', { p_id: r.id, p_ok: true, p_note: null })); toast('Sent to the SAILS President'); return load(); }
      if (a === 'vno') return reason(`Return: ${r.title}`, n => db(sb.rpc('v2_archive_review', { p_id: r.id, p_ok: false, p_note: n })).then(() => toast('Returned to the Secretary')), 'Return');
      if (a === 'appeal') return reason(`Appeal: ${r.title}`, n => db(sb.rpc('v2_archive_appeal', { p_id: r.id, p_note: n })).then(() => toast('Appeal sent')), 'Send appeal', 'What is wrong with this document?');
      if (a === 'del') { if (!(await confirmDialog(`Delete “${r.title}”?`, { ok: 'Delete', danger: true }))) return; await db(sb.rpc('v2_archive_delete', { p_id: r.id })); toast('Deleted'); return load(); }
      if (a === 'ok') { await db(sb.rpc('v2_archive_decide', { p_id: r.id, p_ok: true, p_note: null })); toast('Approved and published'); return load(); }
      if (a === 'back') return reason(r.status === 'published' ? `Take down: ${r.title}` : `Return: ${r.title}`, n => db(sb.rpc('v2_archive_decide', { p_id: r.id, p_ok: false, p_note: n })).then(() => toast(r.status === 'published' ? 'Taken down' : 'Returned')), r.status === 'published' ? 'Take down' : 'Return');
    } catch (x) { toast(x.message, true); }
  }
  await load();
  let stop = () => {}; try { stop = watch(['v2_archive', 'v2_archive_appeals'], () => load().catch(() => {})) || stop; } catch { /* refreshes on the next visit */ }
  return stop;
}
