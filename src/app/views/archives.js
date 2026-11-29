import { sb, db, watch, esc, fmtDate, fmtDateTime, toast, modal, skeleton, confirmDialog } from '../core.js';

/* Archives: the official minutes and other non-confidential documents that the students can read in Records.
   The SAILS Secretary writes them, the SAILS President approves, and an approved document is published to everyone.
   Needs the v86 SQL. */
export const KINDS = { minutes: 'Minutes', resolution: 'Resolution', cbl: 'CBL and amendments', membership: 'Membership records', election: 'Election documents', plan: 'Annual plan', accomplishment: 'Accomplishment report', financial: 'Financial report', inventory: 'Inventory and turnover', other: 'Other' };
const ST = { draft: ['Draft', ''], returned: ['Returned', 'bad'], pending: ['Waiting for the President', 'warn'], published: ['Published', 'ok'] };
const missing = e => /relation|schema cache|does not exist|function/i.test(e?.message || '');

export async function mountArchives(el, ctx) {
  const isSec = ctx.profile.role === 'secretary', isPres = ctx.profile.real === 'sails_president';
  let rows = [], kind = 'all', open = null;
  el.innerHTML = skeleton(3);
  async function load() {
    const r = await sb.from('v2_archive').select('*').order('on_date', { ascending: false }).order('created_at', { ascending: false }).limit(300);
    if (r.error) { el.innerHTML = `<div class="card pad"><p class="empty">${esc(missing(r.error) ? 'Run the v86 SQL in Supabase first (supabase/v86_archives.sql).' : r.error.message)}</p></div>`; return; }
    rows = r.data || []; draw();
  }
  const card = r => {
    const [word, tone] = ST[r.status] || [r.status, ''], isOpen = open === r.id;
    const acts = [];
    if (isSec && ['draft', 'returned'].includes(r.status)) acts.push(`<button class="btn gold sm" data-a="send" data-id="${r.id}">Send for approval</button>`, `<button class="btn ghost sm" data-a="edit" data-id="${r.id}">Edit</button>`, `<button class="btn ghost sm" data-a="del" data-id="${r.id}">Delete</button>`);
    if (isPres && r.status === 'pending') acts.push(`<button class="btn gold sm" data-a="ok" data-id="${r.id}">Approve and publish</button>`, `<button class="btn ghost sm" data-a="back" data-id="${r.id}">Return</button>`);
    if (isPres && r.status === 'published') acts.push(`<button class="btn ghost sm" data-a="back" data-id="${r.id}">Take down</button>`);
    return `<div class="card pad" style="margin-bottom:10px"><div style="display:flex;justify-content:space-between;gap:8px;align-items:flex-start"><div class="m" style="cursor:pointer" data-open="${r.id}"><b>${esc(r.title)}</b><small>${esc([r.ref_no, KINDS[r.kind], fmtDate(r.on_date + 'T00:00:00+08:00')].filter(Boolean).join(' · '))}</small></div><span class="tag ${tone}">${word}</span></div>
      <small class="muted" style="display:block;margin-top:4px">By ${esc(r.created_by_name || 'SAILS Secretary')}${r.published_at ? ` · approved by ${esc(r.decided_by_name || 'SAILS President')} ${fmtDateTime(r.published_at)}` : r.submitted_at && r.status === 'pending' ? ' · sent ' + fmtDateTime(r.submitted_at) : ''}</small>
      ${r.note && r.status === 'returned' ? `<p style="margin:8px 0 0"><b>${esc(r.decided_by_name || 'SAILS President')}:</b> ${esc(r.note)}</p>` : ''}
      ${isOpen ? `${r.body ? `<div style="margin-top:8px;white-space:pre-wrap">${esc(r.body)}</div>` : ''}${r.link ? `<p style="margin:8px 0 0"><a href="${esc(r.link)}" target="_blank" rel="noopener noreferrer">Open the document</a></p>` : ''}` : `<small class="muted" style="display:block;margin-top:4px">Tap the title to read it.</small>`}
      ${acts.length ? `<div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:10px">${acts.join('')}</div>` : ''}</div>`;
  };
  function draw() {
    const need = rows.filter(r => isSec ? ['draft', 'returned'].includes(r.status) : isPres && r.status === 'pending');
    const wait = rows.filter(r => r.status === 'pending' && !need.includes(r));
    const pub = rows.filter(r => r.status === 'published' && (kind === 'all' || r.kind === kind));
    const sect = (h, list) => list.length ? `<h4 style="margin:14px 2px 6px">${h} (${list.length})</h4>${list.map(card).join('')}` : '';
    el.innerHTML = `<p class="muted" style="margin:0 2px 8px">The official minutes and other non-confidential documents. The SAILS Secretary writes them and the SAILS President approves them. Once approved, every student can read them in Records.</p>
      ${isSec ? '<div class="bar"><span class="grow"></span><button class="btn gold sm" id="ar-new">+ New document</button></div>' : ''}
      ${sect(isSec ? 'Needs you' : 'Waiting for your approval', need)}${sect('Waiting for the President', wait)}
      <h4 style="margin:14px 2px 6px">Published</h4>
      <select id="ar-k" style="margin-bottom:10px"><option value="all">All kinds</option>${Object.entries(KINDS).map(([k, n]) => `<option value="${k}"${kind === k ? ' selected' : ''}>${esc(n)}</option>`).join('')}</select>
      ${pub.length ? pub.map(card).join('') : '<div class="card pad"><p class="empty">Nothing published yet.</p></div>'}`;
    el.querySelector('#ar-k').onchange = e => { kind = e.target.value; draw(); };
    el.querySelectorAll('[data-open]').forEach(b => b.onclick = () => { open = open === b.dataset.open ? null : b.dataset.open; draw(); });
    el.querySelector('#ar-new')?.addEventListener('click', () => form(null));
    el.querySelectorAll('[data-a]').forEach(b => b.onclick = () => act(b.dataset.a, rows.find(r => r.id === b.dataset.id)));
  }
  function form(r) {
    modal(`<h3>${r ? 'Edit document' : 'New archive document'}</h3><form id="f"><label>Kind</label><select name="k">${Object.entries(KINDS).map(([k, n]) => `<option value="${k}"${r && r.kind === k ? ' selected' : ''}>${esc(n)}</option>`).join('')}</select>
      <label>Title</label><input name="t" required maxlength="120" value="${esc(r?.title || '')}" placeholder="Minutes of the General Assembly, Nov 28"><label>Date of the document</label><input name="o" type="date" value="${esc(r?.on_date || '')}">
      <label>Text (the minutes, the resolution)</label><textarea name="b" rows="8" maxlength="6000">${esc(r?.body || '')}</textarea>
      <label>Or a link to the document (https://)</label><input name="l" type="url" maxlength="300" value="${esc(r?.link || '')}" placeholder="https://drive.google.com/…">
      <p class="muted" style="margin:8px 0 0">Only non-confidential documents. The SAILS President reads this before it is published.</p>
      <div style="display:flex;gap:8px;margin-top:14px;flex-wrap:wrap"><button class="btn gold" style="flex:1" data-go="send">Save and send for approval</button><button type="button" class="btn ghost" data-go="save">Save draft</button><button type="button" class="btn ghost" id="cx">Cancel</button></div><div class="err" id="er"></div></form>`, (m, close) => {
      m.querySelector('#cx').onclick = close;
      const f = m.querySelector('#f'); let how = 'send';
      m.querySelectorAll('[data-go]').forEach(b => b.onclick = () => { how = b.dataset.go; f.requestSubmit ? f.requestSubmit() : f.dispatchEvent(new Event('submit', { cancelable: true })); });
      f.onsubmit = async e => { e.preventDefault(); const d = new FormData(f); m.querySelectorAll('button').forEach(b => b.disabled = true);
        try { const id = await db(sb.rpc('v2_archive_save', { p_id: r?.id || null, p_kind: d.get('k'), p_title: d.get('t'), p_on: d.get('o') || null, p_body: d.get('b'), p_link: d.get('l') }));
          if (how === 'send') await db(sb.rpc('v2_archive_submit', { p_id: id }));
          toast(how === 'send' ? 'Sent to the SAILS President' : 'Draft saved'); close(); load(); }
        catch (x) { m.querySelector('#er').textContent = x.message; m.querySelectorAll('button').forEach(b => b.disabled = false); } };
    });
  }
  function reason(title, go, label) {
    modal(`<h3>${esc(title)}</h3><form id="f"><label>Reason (the Secretary will see it)</label><textarea name="n" rows="3" maxlength="300" required></textarea>
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" style="flex:1">${label}</button><button type="button" class="btn ghost" id="cx">Cancel</button></div><div class="err" id="er"></div></form>`, (m, close) => {
      m.querySelector('#cx').onclick = close;
      m.querySelector('#f').onsubmit = async e => { e.preventDefault(); try { await go(new FormData(e.target).get('n')); close(); load(); } catch (x) { m.querySelector('#er').textContent = x.message; } };
    });
  }
  async function act(a, r) {
    if (!r) return;
    try {
      if (a === 'edit') return form(r);
      if (a === 'send') { await db(sb.rpc('v2_archive_submit', { p_id: r.id })); toast('Sent to the SAILS President'); return load(); }
      if (a === 'del') { if (!(await confirmDialog(`Delete “${r.title}”?`, { ok: 'Delete', danger: true }))) return; await db(sb.rpc('v2_archive_delete', { p_id: r.id })); toast('Deleted'); return load(); }
      if (a === 'ok') { await db(sb.rpc('v2_archive_decide', { p_id: r.id, p_ok: true, p_note: null })); toast('Approved and published'); return load(); }
      if (a === 'back') return reason(r.status === 'published' ? `Take down: ${r.title}` : `Return: ${r.title}`, n => db(sb.rpc('v2_archive_decide', { p_id: r.id, p_ok: false, p_note: n })).then(() => toast(r.status === 'published' ? 'Taken down' : 'Returned')), r.status === 'published' ? 'Take down' : 'Return');
    } catch (x) { toast(x.message, true); }
  }
  await load();
  let stop = () => {}; try { stop = watch(['v2_archive'], () => load().catch(() => {})) || stop; } catch { /* refreshes on the next visit */ }
  return stop;
}
