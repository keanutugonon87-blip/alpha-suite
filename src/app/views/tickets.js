import { sb, db, watch, esc, fmtDateTime, toast, modal, skeleton, resizeImage, blobToDataUrl } from '../core.js';
import { pageHead } from '../pagehead.js';
import { CATEGORIES, catLabel, statusLabel, statusTone, handlerNames, isOverdue, waitText, sortQueue, filterQueue, counts, checkReply, checkResolve, notReady, assignable, canHandle } from '../tickets.js';

/* Tickets: help requests students open from their own page. Each officer sees only the kinds of ticket they handle
   (the President sees all). Answer in the thread, take it or hand it to another officer, and close it with a note
   saying what was done. Needs the v98 SQL. The list never loads photos; a photo loads only when a ticket is opened. */
const COLS = 'id,ticket_no,member_id,requester_name,category,subject,status,assigned_to,assigned_name,last_reply_by,created_at,updated_at,resolved_at';

export async function mountTickets(el, ctx) {
  const me = ctx.profile?.user_id || null, role = ctx.profile?.role, isPres = ctx.profile?.real === 'sails_president';
  let rows = [], st = 'active', cat = 'all', q = '', officers = null, failed = '';
  el.innerHTML = skeleton(4);

  async function load() {
    try { rows = await db(sb.from('v2_tickets').select(COLS).order('updated_at', { ascending: true }).limit(400)); failed = ''; }
    catch (e) { failed = notReady(e) ? 'Run the v98 SQL in Supabase first (supabase/v98_help_desk_tickets.sql).' : e.message || 'Could not load the tickets.'; rows = []; }
    draw();
  }
  async function loadOfficers() {
    if (officers) return officers;
    try { officers = (await db(sb.from('v2_profiles').select('user_id,full_name,role'))).filter(o => o.user_id && o.full_name); } catch { officers = []; }
    return officers;
  }

  const row = t => `<button class="row tk-row${t.status === 'resolved' ? ' off' : ''}" data-id="${esc(t.id)}" style="width:100%;text-align:left;background:none;border:0;border-bottom:1px solid var(--line);cursor:pointer">
    <div class="m"><b>${esc(t.subject)}</b><small>${esc(t.ticket_no || '')} · ${esc(t.requester_name)} · ${esc(catLabel(t.category))}${t.assigned_name ? ' · ' + esc(t.assigned_name) : ' · not taken yet'}</small><small>${esc(waitText(t))}</small></div>
    <span style="display:flex;gap:4px;flex-wrap:wrap;justify-content:flex-end">${isOverdue(t) ? '<span class="tag bad">Overdue</span>' : ''}<span class="tag ${statusTone(t.status)}">${esc(statusLabel(t.status))}</span></span></button>`;

  function draw() {
    if (failed) { el.innerHTML = pageHead({ trail: ['Admin', 'Tickets'], title: 'Tickets' }) + `<div class="card pad"><p class="empty">${esc(failed)}</p></div>`; return; }
    const c = counts(rows), list = sortQueue(filterQueue(rows, { status: st, cat, q }), me);
    const cats = CATEGORIES.filter(k => isPres || canHandle(role, k.id));
    el.innerHTML = pageHead({ trail: ['Admin', 'Tickets'], title: 'Tickets', desc: 'Help requests from students. You see the kinds that your office handles.' }) + `
      <div class="grid" style="margin:0 0 10px"><div class="stat"><small>Need an answer</small><b>${c.needsReply}</b></div><div class="stat"><small>Overdue (3+ days)</small><b>${c.overdue}</b></div><div class="stat"><small>Waiting for student</small><b>${c.waiting}</b></div><div class="stat"><small>Resolved</small><b>${c.resolved}</b></div></div>
      <div class="card pad" style="margin-bottom:10px"><div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:8px">
        <div><label for="tf-s">Show</label><select id="tf-s">${[['active', 'Not resolved'], ['open', 'Open'], ['in_progress', 'In progress'], ['waiting', 'Waiting for student'], ['resolved', 'Resolved'], ['all', 'Everything']].map(([k, l]) => `<option value="${k}"${k === st ? ' selected' : ''}>${l}</option>`).join('')}</select></div>
        ${cats.length > 1 ? `<div><label for="tf-c">Kind</label><select id="tf-c"><option value="all">All kinds</option>${cats.map(k => `<option value="${k.id}"${k.id === cat ? ' selected' : ''}>${esc(k.en)}</option>`).join('')}</select></div>` : ''}
        <div><label for="tf-q">Search</label><input id="tf-q" type="search" value="${esc(q)}" placeholder="Name, subject or HD number"></div></div></div>
      <div class="card">${list.length ? list.map(row).join('') : `<p class="empty">${rows.length ? 'No tickets match these filters.' : 'No tickets yet. They appear here when a student asks for help from their page.'}</p>`}</div>`;
    el.querySelector('#tf-s').onchange = e => { st = e.target.value; draw(); };
    const cs = el.querySelector('#tf-c'); if (cs) cs.onchange = e => { cat = e.target.value; draw(); };
    const qi = el.querySelector('#tf-q'); qi.oninput = () => { q = qi.value; const pos = qi.selectionStart; draw(); const n = el.querySelector('#tf-q'); n.focus(); n.setSelectionRange(pos, pos); };
    el.querySelectorAll('[data-id]').forEach(b => b.onclick = () => open(b.dataset.id));
  }

  const zoom = (src, alt) => modal(`<h3 style="margin-bottom:8px">${esc(alt)}</h3><img src="${src}" alt="${esc(alt)}" style="width:100%;border-radius:8px"><button class="btn ghost" id="zx" style="width:100%;margin-top:10px">Close</button>`, (mm, cl) => { mm.querySelector('#zx').onclick = cl; });
  const pic = (src, alt) => (src ? `<img class="tk-pic" src="${src}" alt="${esc(alt)}" data-zoom="${esc(alt)}">` : '');

  async function open(id) {
    let t, msgs;
    try {
      t = await db(sb.from('v2_tickets').select('*').eq('id', id).single());
      msgs = await db(sb.from('v2_ticket_messages').select('*').eq('ticket_id', id).order('created_at', { ascending: true }));
    } catch (e) { return toast(e.message, true); }
    const mine = t.assigned_to === me;
    modal(`<h3 style="margin:0 0 2px">${esc(t.subject)}</h3>
      <p class="muted" style="margin:0 0 8px">${esc(t.ticket_no || '')} · ${esc(t.requester_name)} · ${esc(catLabel(t.category))} · ${esc(fmtDateTime(t.created_at))}</p>
      <div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:8px"><span class="tag ${statusTone(t.status)}">${esc(statusLabel(t.status))}</span>${isOverdue(t) ? '<span class="tag bad">Overdue</span>' : ''}<span class="tag">${t.assigned_name ? 'With ' + esc(t.assigned_name) : 'Not taken yet'}</span></div>
      <div class="tk-thread" id="th"><div class="tk-msg"><b>${esc(t.requester_name)}</b><span>${esc(t.body)}</span>${pic(t.photo, 'Photo from ' + t.requester_name)}</div>
        ${msgs.map(m => `<div class="tk-msg ${m.author === 'staff' ? 'staff' : ''}"><b>${esc(m.author_name || (m.author === 'staff' ? 'Officer' : t.requester_name))} <small>${esc(fmtDateTime(m.created_at))}</small></b>${m.body ? `<span>${esc(m.body)}</span>` : ''}${pic(m.photo, 'Photo in reply')}</div>`).join('')}</div>
      ${t.status === 'resolved' ? `<p class="muted" style="margin:8px 0 0"><b>Resolved:</b> ${esc(t.resolution_note || '')}</p>` : ''}
      <label for="tr-b" style="margin-top:10px">${t.status === 'resolved' ? 'Reopen with a reply' : 'Your reply'}</label>
      <textarea id="tr-b" rows="3" maxlength="1000" placeholder="Write to ${esc(t.requester_name.split(' ')[0] || 'the student')}…"></textarea>
      <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:end;margin-top:6px">
        <div style="flex:1;min-width:150px"><label for="tr-s">After sending, mark it</label><select id="tr-s">${t.status === 'resolved' || t.status === 'in_progress' || t.status === 'open' ? '<option value="in_progress">In progress</option><option value="waiting">Waiting for student</option>' : '<option value="waiting">Waiting for student</option><option value="in_progress">In progress</option>'}</select></div>
        <input type="file" id="tr-f" accept="image/*" hidden><button class="btn ghost sm" id="tr-p" type="button">+ Photo</button><button class="btn gold" id="tr-go">Send reply</button></div>
      <small id="tr-pn" class="muted"></small><p id="er" class="err" role="alert" style="margin:6px 0 0"></p>
      <div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:12px;border-top:1px solid var(--line);padding-top:10px">
        ${!mine ? '<button class="btn ghost sm" id="tk-me">Take it myself</button>' : ''}<button class="btn ghost sm" id="tk-as">Hand to another officer</button>
        ${t.status !== 'resolved' ? '<button class="btn ghost sm" id="tk-rs">Resolve…</button>' : ''}<button class="btn ghost sm" id="tk-x" style="margin-left:auto">Close</button></div>`, (m, close) => {
      let photo = null; const er = m.querySelector('#er'), th = m.querySelector('#th'); th.scrollTop = th.scrollHeight;
      m.querySelectorAll('[data-zoom]').forEach(i => i.onclick = () => zoom(i.src, i.dataset.zoom));
      m.querySelector('#tk-x').onclick = close;
      m.querySelector('#tr-p').onclick = () => m.querySelector('#tr-f').click();
      m.querySelector('#tr-f').onchange = async e => { const f = e.target.files[0]; if (!f) return; try { photo = await blobToDataUrl(await resizeImage(f, 1000, 0.6)); m.querySelector('#tr-pn').textContent = 'Photo ready: ' + (f.name || 'photo').slice(0, 40); } catch { photo = null; er.textContent = 'That picture could not be read.'; } };
      const run = async (btn, fn, ok) => { btn.disabled = true; er.textContent = ''; try { await fn(); toast(ok); close(); await load(); } catch (x) { btn.disabled = false; er.textContent = x.message || String(x); } };
      m.querySelector('#tr-go').onclick = e => {
        const body = m.querySelector('#tr-b').value, bad = checkReply(body, !!photo); if (bad) { er.textContent = bad; return; }
        run(e.target, async () => { const { error } = await sb.rpc('v2_ticket_staff_reply', { p_id: t.id, p_body: body.trim(), p_status: m.querySelector('#tr-s').value, p_image: photo }); if (error) throw error; }, 'Reply sent');
      };
      m.querySelector('#tk-me')?.addEventListener('click', e => run(e.target, async () => { const { error } = await sb.rpc('v2_ticket_assign', { p_id: t.id, p_user: me }); if (error) throw error; }, 'You took this ticket'));
      m.querySelector('#tk-as').onclick = async () => {
        const list = assignable(await loadOfficers(), t.category);
        close();
        modal(`<h3>Hand this ticket to…</h3><p class="muted" style="margin:0 0 8px">Only officers who handle “${esc(catLabel(t.category))}” (${esc(handlerNames(t.category))}) and the President can be chosen.</p>
          ${list.length ? `<label for="as-u">Officer</label><select id="as-u">${list.map(o => `<option value="${esc(o.user_id)}">${esc(o.full_name)}</option>`).join('')}</select>` : '<p class="empty">The list of officers could not be loaded. Use “Take it myself” instead.</p>'}
          <p id="er2" class="err" role="alert"></p><div style="display:flex;gap:8px;margin-top:12px">${list.length ? '<button class="btn gold" id="as-go" style="flex:1">Hand over</button>' : ''}<button class="btn ghost" id="as-x">Cancel</button></div>`, (m2, c2) => {
          m2.querySelector('#as-x').onclick = c2;
          const go = m2.querySelector('#as-go'); if (go) go.onclick = async () => { go.disabled = true; const { error } = await sb.rpc('v2_ticket_assign', { p_id: t.id, p_user: m2.querySelector('#as-u').value }); if (error) { go.disabled = false; m2.querySelector('#er2').textContent = error.message; return; } toast('Ticket handed over'); c2(); await load(); };
        });
      };
      m.querySelector('#tk-rs')?.addEventListener('click', () => {
        close();
        modal(`<h3>Resolve this ticket</h3><p class="muted" style="margin:0 0 8px">Say what was done. The student sees this note.</p>
          <label for="rs-n">What was done</label><textarea id="rs-n" rows="3" maxlength="500"></textarea><p id="er2" class="err" role="alert"></p>
          <div style="display:flex;gap:8px;margin-top:12px"><button class="btn gold" id="rs-go" style="flex:1">Resolve</button><button class="btn ghost" id="rs-x">Cancel</button></div>`, (m2, c2) => {
          m2.querySelector('#rs-x').onclick = c2;
          m2.querySelector('#rs-go').onclick = async e => { const n = m2.querySelector('#rs-n').value, bad = checkResolve(n); if (bad) { m2.querySelector('#er2').textContent = bad; return; } e.target.disabled = true; const { error } = await sb.rpc('v2_ticket_resolve', { p_id: t.id, p_note: n.trim() }); if (error) { e.target.disabled = false; m2.querySelector('#er2').textContent = error.message; return; } toast('Ticket resolved'); c2(); await load(); };
        });
      });
    });
  }

  await load();
  return watch(['v2_tickets', 'v2_ticket_messages'], () => load().catch(() => {}));
}
