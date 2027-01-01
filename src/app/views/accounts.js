import { studentSearch, sb, db, watch, esc, toast, modal, ROLE_LABEL, ROLES, fmtDateTime, fmtDate, confirmDialog, initials } from '../core.js';
import { pushState, enablePush, disablePush } from '../push.js';
import { roleHistory, rolesOverview, eraseConfirmed, signinInfo, suspendedLine, canSuspend } from '../acctlogic.js';

const ROLE_INFO = {
  mayor: 'Full control. Approves entries, closes periods, manages accounts.',
  vp_internal: 'Chief Mate – Internal. Everything the Vice Mayor can do, plus the VP Desk: meetings and programs, committee tasks, resolutions.',
  vp_external: 'Chief Mate – External. Everything the Vice Mayor can do, plus the VP Desk: partners, joint activities, representation log, Coordinating Council.',
  secretary: 'Keeps the student list, officer profiles and violation records.',
  treasurer: 'Records collections and expenses. Entries wait for the Mayor to approve.',
  auditor: 'Checks the money and the audit log. Does not record entries.',
  marshall: 'Class Marshal. Watches the class, inspects with the QR scan while inspection is open, reports violations.',
  class_treasurer: 'Class Treasurer. Collects the class funds and contributions. The Class Mayor supervises.',
  class_secretary: 'Class Secretary. Keeps the class records and takes attendance. Answers to the SAILS Secretary (and the SAILS President); attendance goes to the SAILS VP External.',
  pio: 'Posts notices and keeps officer profiles up to date.',
};
const ago = d => { const s = (Date.now() - new Date(d)) / 1000; if (s < 90) return 'just now'; if (s < 3600) return Math.round(s / 60) + ' min ago'; if (s < 86400) return Math.round(s / 3600) + ' h ago'; return Math.round(s / 86400) + ' d ago'; };
const changed = p => new Date(p.updated_at) - new Date(p.created_at) > 60000;
const AUDIT_TABLES = ['v2_entries', 'v2_periods', 'v2_charges', 'v2_members', 'v2_profiles', 'v2_violations', 'v2_standards', 'v2_officers', 'v2_announcements', 'v2_settings', 'v2_month_close', 'v2_secrets'];
const SKIP = new Set(['updated_at', 'photo', 'receipt_image', 'created_at']);
const short = v => { const t = typeof v === 'object' && v !== null ? JSON.stringify(v) : String(v ?? '—'); return t.length > 40 ? t.slice(0, 38) + '…' : t; };
/* One line that says what changed in a row. */
function describe(a) {
  const o = a.old_row || {}, n = a.new_row || {};
  if (a.action === 'UPDATE') { const ks = Object.keys(n).filter(k => !SKIP.has(k) && JSON.stringify(n[k]) !== JSON.stringify(o[k])); return ks.slice(0, 4).map(k => `${k}: ${short(o[k])} → ${short(n[k])}`).join(' · ') + (ks.length > 4 ? ` · +${ks.length - 4} more` : ''); }
  const r = a.action === 'DELETE' ? o : n, key = ['title', 'name', 'full_name', 'payer_name', 'key', 'month', 'category', 'purpose'].find(k => r[k]);
  return [key && short(r[key]), r.amount != null && '₱' + r.amount, r.status].filter(Boolean).join(' · ');
}
const store = { get: k => { try { return localStorage.getItem(k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem(k, v); } catch { /* ignore */ } } };

export async function mountAccounts(el, ctx) {
  const ALLOWED = ctx.mode === 'class' ? ['class_secretary', 'class_treasurer', 'marshall'] : ROLES.filter(r => r !== 'sails_president');   // a Class Mayor manages only his class officers
  const canAlert = ctx.can('mayor', 'vp_internal', 'vp_external');
  const canManage = ctx.can('mayor') && ctx.mode === 'pres';   // the SAILS President only: approve sign-ups, change roles, link officers to students, suspend, reactivate, remove (v128: the database checks it again)
  let tab = 'people', pstate = 'unsupported', af = { who: '', table: '', from: '', to: '', page: 0 };
  if (canAlert) pstate = await pushState();

  /* Erasing a signed-in officer is permanent, so the name must be typed back. Rejecting a request that was never approved keeps the simple confirmation. */
  const typedConfirm = p => new Promise(res => modal(`<h3>Delete this account?</h3><p class="muted">${esc(p.full_name)} (${esc(p.email)}) will be deleted completely. Their login is erased and they would have to sign up again. Entries they recorded stay in the ledger with their name.</p>
    <label for="tn">Type <b>${esc(p.full_name)}</b> to confirm</label><input id="tn" autocomplete="off" autocapitalize="off" spellcheck="false">
    <div style="display:flex;gap:8px;margin-top:14px"><button class="btn danger" id="y" style="flex:1" disabled>Delete account</button><button class="btn ghost" id="n">Cancel</button></div>`, (m, close) => {
    const y = m.querySelector('#y'), t = m.querySelector('#tn'); t.oninput = () => { y.disabled = !eraseConfirmed(t.value, p); };
    y.onclick = () => { close(); res(true); }; m.querySelector('#n').onclick = () => { close(); res(false); }; }));
  async function roleLog(p) {
    const rows = await sb.from('v2_role_log').select('*').eq('user_id', p.user_id).order('at', { ascending: false }).limit(50).then(r => r.error ? null : r.data || [], () => null);
    const h = rows ? roleHistory(rows, p.user_id, r => ROLE_LABEL[r] || r) : null;
    modal(`<h3>Role history</h3><p class="muted" style="margin:0 0 8px">${esc(p.full_name)} · now ${esc(ROLE_LABEL[p.role] || p.role)}</p>
      <div class="card">${h ? h.map(x => `<div class="row"><div class="m"><b>${esc(x.text)}</b><small>${fmtDateTime(x.at)}</small></div></div>`).join('') || '<p class="empty">No role change has been recorded for this account.</p>' : '<p class="empty">The role history could not be loaded.</p>'}</div>
      <button class="btn ghost" id="x" style="width:100%;margin-top:12px">Close</button>`, (m, close) => { m.querySelector('#x').onclick = close; });
  }
  /* Suspend keeps the account, its role and its history; the person simply has no access until the SAILS President reactivates it. */
  function suspendModal(p) {
    modal(`<h3>Suspend this account?</h3><p class="muted">${esc(p.full_name)} (${esc(p.email)}) will lose all access right away: no screens, no actions. Their role (${esc(ROLE_LABEL[p.role] || p.role)}), name and history stay. You can reactivate the account at any time and the same role comes back.</p>
      <label for="sn">Reason (optional, shown to you only)</label><input id="sn" maxlength="200" autocomplete="off" placeholder="For example: term ended, phone lost">
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn danger" id="sy" style="flex:1">Suspend account</button><button class="btn ghost" id="sx">Cancel</button></div><div class="err" id="er"></div>`, (m, close) => {
      m.querySelector('#sx').onclick = close;
      m.querySelector('#sy').onclick = async e => { e.target.disabled = true;
        try { await db(sb.rpc('v2_set_account_suspended', { p_user: p.user_id, p_suspend: true, p_note: m.querySelector('#sn').value.trim() || null })); toast('Account suspended'); close(); draw().catch(() => {}); }
        catch (x) { m.querySelector('#er').textContent = /function|schema cache/i.test(x.message) ? 'Suspending is not switched on in the database yet (v118).' : x.message; e.target.disabled = false; } };
    });
  }
  async function reactivate(p) {
    if (!await confirmDialog(`${p.full_name} (${p.email}) will get access back as ${ROLE_LABEL[p.role] || p.role}.`, { ok: 'Reactivate', title: 'Reactivate this account?' })) return;
    try { await db(sb.rpc('v2_set_account_suspended', { p_user: p.user_id, p_suspend: false, p_note: null })); toast('Account reactivated'); draw().catch(() => {}); }
    catch (x) { toast(x.message, true); }
  }
  async function remove(p, pending) {
    if (!pending) { if (!await typedConfirm(p)) return; try { await db(sb.rpc('v2_delete_account', { p_user: p.user_id })); toast('Account deleted'); } catch (e) { toast(/function|schema cache/i.test(e.message) ? 'Delete is not switched on in the database yet.' : e.message, true); } return; }
    const ok = await confirmDialog(`${p.full_name} (${p.email}) will be deleted completely. Their login is erased and they would have to sign up again. Entries they recorded stay in the ledger with their name.`,
      { ok: pending ? 'Reject & delete' : 'Delete account', danger: true, title: pending ? 'Reject this request?' : 'Delete this account?' });
    if (!ok) return;
    try { await db(sb.rpc('v2_delete_account', { p_user: p.user_id })); toast('Account deleted'); }
    catch (e) { toast(/function|schema cache/i.test(e.message) ? 'Delete is not switched on in the database yet.' : e.message, true); }
  }

  function review(p) {
    modal(`<h3>Review access request</h3>
      <div class="rq"><span class="ini">${esc(initials(p.full_name))}</span><div><b>${esc(p.full_name)}</b><div class="em">${esc(p.email)}</div><small class="muted">Requested ${fmtDateTime(p.created_at)} (${ago(p.created_at)})</small></div></div>
      <label>Assign a role</label>
      <div class="roles">${ALLOWED.map(r => `<label class="rl"><input type="radio" name="r" value="${r}"><span><b>${ROLE_LABEL[r]}</b><small>${esc(ROLE_INFO[r] || '')}</small></span></label>`).join('')}</div>
      <label class="ck"><input type="checkbox" id="ok"><span>I confirmed that <b>${esc(p.email)}</b> belongs to <b>${esc(p.full_name)}</b> and the role is right.</span></label>
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" id="go" style="flex:1" disabled>Approve</button><button class="btn danger" id="rj">Reject</button><button class="btn ghost" id="cx">Cancel</button></div><div class="err" id="er"></div>`,
      (m, close) => {
        const go = m.querySelector('#go'), ck = m.querySelector('#ok'), role = () => (m.querySelector('input[name=r]:checked') || {}).value;
        const sync = () => { const r = role(); go.disabled = !(r && ck.checked); go.textContent = r ? `Approve as ${ROLE_LABEL[r]}` : 'Approve'; };
        m.querySelectorAll('input').forEach(i => i.onchange = sync);
        m.querySelector('#cx').onclick = close;
        m.querySelector('#rj').onclick = () => { close(); remove(p, true); };
        go.onclick = async () => {
          go.disabled = true;
          try { await db(sb.from('v2_profiles').update({ role: role(), updated_at: new Date().toISOString() }).eq('user_id', p.user_id)); toast(`${p.full_name} approved as ${ROLE_LABEL[role()]}`); close(); }
          catch (e) { m.querySelector('#er').textContent = e.message; go.disabled = false; }
        };
      });
  }

  async function linkModal(p, cur) {
    const ms = await sb.from('v2_members').select('id,full_name,student_no').eq('status', 'active').order('full_name').then(r => r.data || [], () => []);
    modal(`<h3>Link ${esc(p.full_name)} to a student</h3><p class="muted" style="margin:4px 0 10px">Officers are students first. Once linked, this officer signs in with their Student ID and PIN like everyone else. Their current email sign-in keeps working for 30 days while they set up their PIN.</p>
      <label for="lm">Student record</label><select id="lm">${ms.map(m => `<option value="${m.id}"${cur && cur.member_id === m.id ? ' selected' : ''}>${esc(m.full_name)}${m.student_no && !/^PENDING/i.test(m.student_no) ? ' · ' + esc(m.student_no) : ''}</option>`).join('')}</select>
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" id="lg" style="flex:1">Link</button>${cur ? '<button class="btn danger" id="lu">Unlink</button>' : ''}<button class="btn ghost" id="lx">Cancel</button></div><div class="err" id="er"></div>`,
      (m, close) => {
        m.querySelector('#lx').onclick = close; studentSearch(m.querySelector('#lm'), ms);
        m.querySelector('#lg').onclick = async () => { try { await db(sb.rpc('v2_link_officer', { p_user: p.user_id, p_member: m.querySelector('#lm').value })); toast('Linked'); close(); draw(); } catch (e) { m.querySelector('#er').textContent = /function|schema cache/i.test(e.message) ? 'Run the v7 SQL first.' : e.message; } };
        m.querySelector('#lu')?.addEventListener('click', async () => { try { await db(sb.rpc('v2_unlink_officer', { p_user: p.user_id })); toast('Unlinked'); close(); draw(); } catch (e) { m.querySelector('#er').textContent = e.message; } });
      });
  }

  async function draw() {
    const people = await db(sb.from('v2_profiles').select('*').order('created_at'));
    const links = new Map(); if (tab === 'people' && canAlert) (await sb.rpc('v2_officer_links').then(r => r.data || [], () => [])).forEach(l => links.set(l.user_id, l));
    const signins = new Map(); if (tab === 'people' && canManage) (await sb.rpc('v2_account_signins').then(r => r.error ? [] : r.data || [], () => [])).forEach(x => signins.set(x.user_id, x));   // empty until the v118 SQL is run
    const canAudit = ctx.can('mayor', 'auditor', 'vp_internal', 'vp_external');
    let audit = [], hasNext = false;
    if (tab === 'audit' && canAudit) {
      let q = sb.from('v2_audit').select('id,at,actor_name,action,table_name,row_id,old_row,new_row').order('at', { ascending: false }).range(af.page * 40, af.page * 40 + 40);
      if (af.who.trim()) q = q.ilike('actor_name', '%' + af.who.trim().replace(/[%,]/g, '') + '%');
      if (af.table) q = q.eq('table_name', af.table);
      if (af.from) q = q.gte('at', af.from + 'T00:00:00+08:00');
      if (af.to) q = q.lte('at', af.to + 'T23:59:59.999+08:00');
      const rows = await db(q); hasNext = rows.length > 40; audit = rows.slice(0, 40);
    }
    let files = [], bErr = '', logs = [];
    if (tab === 'backups' && canAlert) {
      const r = await sb.storage.from('v2-backups').list('', { limit: 50, sortBy: { column: 'name', order: 'desc' } }); files = (r.data || []).filter(f => f.name.startsWith('alpha28-backup-')); bErr = r.error ? r.error.message : '';
      logs = await sb.from('v2_backup_log').select('at,ok,name,bytes,errors,note').order('at', { ascending: false }).limit(8).then(x => x.data || [], () => []);   // empty until the v4 SQL is run
    }
    const pend = people.filter(p => p.role === 'pending'), active = people.filter(p => p.role !== 'pending');
    const bar = () => {
      if (!canAlert) return '';
      const box = (t, b) => `<div class="alertbar"><span>🔔 ${t}</span>${b}</div>`;
      if (pstate === 'off') return box('Get a phone alert when someone asks for access', '<button class="btn gold sm" id="pon">Turn on</button>');
      if (pstate === 'on') return box('Sign-up alerts are on for this device', '<button class="btn ghost sm" id="poff">Turn off</button>');
      if (pstate === 'ios-install') return box('On iPhone, add the site to your Home Screen first, then turn alerts on from there.', '');
      if (pstate === 'denied') return box('Alerts are blocked in your browser settings.', '');
      return '';
    };
    el.innerHTML = `<div class="bar"><button class="btn ${tab === 'people' ? '' : 'ghost'}" data-k="people">Accounts${pend.length ? ` <span class="badge">${pend.length}</span>` : ''}</button>
      ${canAudit ? `<button class="btn ${tab === 'audit' ? '' : 'ghost'}" data-k="audit">Audit log</button>` : ''}<button class="btn ${tab === 'roles' ? '' : 'ghost'}" data-k="roles">Roles</button>${canAlert ? `<button class="btn ${tab === 'backups' ? '' : 'ghost'}" data-k="backups">Backups</button>` : ''}</div>
      ${tab === 'people' ? `${bar()}
      ${ctx.mode === 'class' ? '<p class="muted" style="margin:8px 2px">New accounts are reviewed and approved by the SAILS President.</p>' : `<h3 class="sec">Waiting for approval ${pend.length ? `<span class="badge">${pend.length}</span>` : ''}</h3>
      <div class="card pendbox">${pend.map(p => `<div class="row stk"><div class="lead"><span class="ini">${esc(initials(p.full_name))}</span><div class="m"><b>${esc(p.full_name)}</b><small>${esc(p.email)}</small><small>Requested ${ago(p.created_at)}</small></div></div>
          ${canManage ? `<div class="acts"><button class="btn gold sm" data-rv="${p.user_id}">Review</button><button class="btn ghost sm" data-rj="${p.user_id}">Reject</button></div>` : '<span class="tag warn">Pending</span>'}</div>`).join('') || '<p class="empty">No one is waiting. New sign-ups appear here.</p>'}</div>`}
      <h3 class="sec">Officers (${active.length})</h3>
      <div class="card">${active.map(p => `<div class="row stk"><div class="lead"><span class="ini">${esc(initials(p.full_name))}</span><div class="m"><b>${esc(p.full_name)}</b><small>${esc(p.email)}</small>
          <small>Joined ${fmtDate(p.created_at)}${changed(p) ? ` · role changed ${fmtDate(p.updated_at)}` : ''} · <a href="#" data-rh="${p.user_id}">role history</a></small>
          ${p.suspended_at ? `<small><span class="tag bad">Suspended</span> ${esc(suspendedLine(p, fmtDate))}</small>` : ''}
          ${canManage && signinInfo(signins.get(p.user_id)) ? `<small>${esc(signinInfo(signins.get(p.user_id)).text)}${signinInfo(signins.get(p.user_id)).quiet && !p.suspended_at ? ' <span class="tag warn">quiet 60+ days</span>' : ''}</small>` : ''}
          ${canAlert ? `<small>${links.get(p.user_id) ? `Student: ${esc(links.get(p.user_id).member_name)} · ${links.get(p.user_id).has_pin ? 'PIN set' : 'no PIN yet'}` : 'Not linked to a student record'}${canManage ? ` · <a href="#" data-ln="${p.user_id}">${links.get(p.user_id) ? 'change' : 'link'}</a>` : ''}</small>` : ''}</div></div>
        <div class="acts">${canManage && p.user_id !== ctx.profile.user_id && ALLOWED.includes(p.role)
          ? `<select data-u="${p.user_id}" data-prev="${p.role}" aria-label="Role">${ALLOWED.map(r => `<option value="${r}"${p.role === r ? ' selected' : ''}>${ROLE_LABEL[r]}</option>`).join('')}</select>${canManage && p.suspended_at ? `<button class="btn gold sm" data-react="${p.user_id}">Reactivate</button>` : canManage && canSuspend(p, ctx.profile.user_id) ? `<button class="btn ghost sm" data-sus="${p.user_id}">Suspend</button>` : ''}${ctx.mode === 'pres' ? `<button class="btn danger sm" data-del="${p.user_id}">Remove</button>` : ''}`
          : `<span class="tag ok">${ROLE_LABEL[p.role]}${p.user_id === ctx.profile.user_id ? ' (you)' : ''}</span>`}</div></div>`).join('')}</div>`
      : tab === 'roles' ? `<p class="muted" style="margin:0 2px 10px">Who holds each role, so access can be checked at a glance. Only the SAILS President changes a role, from the Accounts tab, and every change is kept in the role history. New sign-ups have no access until they are approved.</p>
        <div class="card">${rolesOverview(active, ROLES.filter(r => ALLOWED.includes(r) || active.some(p => p.role === r)), r => ROLE_LABEL[r] || r, ROLE_INFO).map(o => `<div class="row stk"><div class="m"><b>${esc(o.label)} <span class="tag ${o.count ? 'ok' : ''}">${o.count} ${o.count === 1 ? 'person' : 'people'}</span></b>
          <small>${esc(o.info || 'No description written for this role yet.')}</small><small>${o.holders.length ? esc(o.holders.join(', ')) : 'Nobody holds this role.'}</small></div></div>`).join('')}</div>
        ${pend.length ? `<p class="muted" style="margin:10px 2px 0">${pend.length} account${pend.length === 1 ? ' is' : 's are'} waiting for approval and ${pend.length === 1 ? 'has' : 'have'} no access yet.</p>` : ''}`
      : tab === 'backups' ? `${(() => {
          const stamp = n => { const m = n && n.match(/(\d{4})-(\d{2})-(\d{2})-(\d{2})(\d{2})/); return m ? new Date(`${m[1]}-${m[2]}-${m[3]}T${m[4]}:${m[5]}:00+08:00`) : null; };
          const okLog = logs.find(l => l.ok), lastOk = okLog ? new Date(okLog.at) : stamp(files[0]?.name), days = lastOk ? (Date.now() - lastOk) / 864e5 : Infinity, failed = logs[0] && !logs[0].ok;
          const dl = +store.get('alpha-bk-dl') || 0, offsite = (Date.now() - dl) / 864e5;
          return `<div class="alertbar ${days > 8 || failed ? 'bad' : ''}"><span>${days > 8 || failed ? '⚠️' : '✅'} ${failed ? `The last backup failed (${esc((logs[0].errors && Object.values(logs[0].errors)[0]) || logs[0].note || 'unknown error')}). ` : ''}${lastOk ? `Last good backup: ${fmtDateTime(lastOk)} (${ago(lastOk)}).` : 'No backup yet.'}${days > 8 ? ' It should run every Monday. Tap Back up now, then check the weekly-backup function.' : ''}</span></div>
            ${offsite > 30 ? `<div class="alertbar"><span>💾 ${dl ? `You last saved a copy ${Math.round(offsite)} days ago.` : 'You have not saved a copy outside Supabase yet.'} Download the newest backup and keep it on your own Drive or phone.</span></div>` : ''}`; })()}
        <p class="muted" style="margin:0 0 10px">A full copy of every record is saved automatically each Monday at 3 AM and the newest 12 are kept. Passwords, device keys and inline receipt photos are left out.</p>
        <div class="bar"><button class="btn gold" id="bnow">Back up now</button></div>
        <div class="card">${files.map(f => { const m = f.name.match(/(\d{4})-(\d{2})-(\d{2})-(\d{2})(\d{2})/); const when = m ? new Date(`${m[1]}-${m[2]}-${m[3]}T${m[4]}:${m[5]}:00+08:00`) : null;
          return `<div class="row"><div class="m"><b>${when ? fmtDateTime(when) : esc(f.name)}</b><small>${f.metadata?.size ? Math.max(1, Math.round(f.metadata.size / 1024)) + ' KB · ' : ''}${esc(f.name)}</small></div><div class="acts"><button class="btn ghost sm" data-bp="${esc(f.name)}">Preview</button><button class="btn ghost sm" data-bk="${esc(f.name)}">Download</button></div></div>`; }).join('') || `<p class="empty">${bErr ? esc(bErr) : 'No backups yet. Tap Back up now to make the first one.'}</p>`}</div>
        <p class="muted" style="margin-top:10px;font-size:.85rem">To restore from a file, use <code>scripts/restore-backup.mjs</code> in the project. It shows what would change first and never deletes anything.</p>`
      : `<form class="card pad" id="af" style="display:grid;gap:8px;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));align-items:end">
          <div><label>Who</label><input name="who" value="${esc(af.who)}" placeholder="name"></div>
          <div><label>What</label><select name="table"><option value="">Anything</option>${AUDIT_TABLES.map(t => `<option value="${t}"${af.table === t ? ' selected' : ''}>${esc(t.replace('v2_', ''))}</option>`).join('')}</select></div>
          <div><label>From</label><input name="from" type="date" value="${esc(af.from)}"></div><div><label>To</label><input name="to" type="date" value="${esc(af.to)}"></div>
          <div style="display:flex;gap:6px"><button class="btn gold sm">Filter</button><button type="button" class="btn ghost sm" id="afx">Clear</button></div></form>
        <div class="card">${audit.map(a => `<div class="row"><div class="m"><b>${esc(a.action)} · ${esc(a.table_name.replace('v2_', ''))}</b><small>${esc(a.actor_name || 'system')} · ${fmtDateTime(a.at)}</small>${describe(a) ? `<small>${esc(describe(a))}</small>` : ''}</div></div>`).join('') || '<p class="empty">Nothing matches.</p>'}</div>
        <div class="bar"><button class="btn ghost sm" id="apv" ${af.page ? '' : 'disabled'}>← Newer</button><span class="muted" style="align-self:center">Page ${af.page + 1}</span><button class="btn ghost sm" id="anx" ${hasNext ? '' : 'disabled'}>Older →</button></div>`}`;
    const by = id => people.find(p => p.user_id === id);
    el.querySelectorAll('[data-k]').forEach(b => b.onclick = () => { tab = b.dataset.k; draw(); });
    el.querySelectorAll('[data-ln]').forEach(a => a.onclick = e => { e.preventDefault(); linkModal(by(a.dataset.ln), links.get(a.dataset.ln)); });
    el.querySelectorAll('[data-rh]').forEach(a => a.onclick = e => { e.preventDefault(); roleLog(by(a.dataset.rh)); });
    el.querySelectorAll('[data-rv]').forEach(b => b.onclick = () => review(by(b.dataset.rv)));
    el.querySelectorAll('[data-rj]').forEach(b => b.onclick = () => remove(by(b.dataset.rj), true));
    el.querySelectorAll('[data-del]').forEach(b => b.onclick = () => remove(by(b.dataset.del), false));
    el.querySelectorAll('[data-sus]').forEach(b => b.onclick = () => suspendModal(by(b.dataset.sus)));
    el.querySelectorAll('[data-react]').forEach(b => b.onclick = () => reactivate(by(b.dataset.react)));
    el.querySelectorAll('select[data-u]').forEach(s => s.onchange = async () => {
      const p = by(s.dataset.u), to = s.value;
      if (!await confirmDialog(`${p.full_name} (${p.email}) will change from ${ROLE_LABEL[p.role]} to ${ROLE_LABEL[to]}.\n${ROLE_INFO[to] || ''}`, { ok: 'Change role', title: 'Change role?' })) return draw();
      try { await db(sb.from('v2_profiles').update({ role: to, updated_at: new Date().toISOString() }).eq('user_id', p.user_id)); toast('Role updated'); } catch (e) { toast(e.message, true); draw(); } });
    el.querySelector('#bnow')?.addEventListener('click', async e => { e.target.disabled = true;
      try { await db(sb.rpc('v2_backup_now')); toast('Backup started. It appears here in a few seconds.'); setTimeout(() => draw().catch(() => {}), 7000); }
      catch (x) { toast(/function|schema cache/i.test(x.message) ? 'Backups are not switched on in the database yet.' : x.message, true); e.target.disabled = false; } });
    el.querySelectorAll('[data-bk]').forEach(b => b.onclick = async () => {
      const { data, error } = await sb.storage.from('v2-backups').createSignedUrl(b.dataset.bk, 120, { download: b.dataset.bk });
      if (error) return toast(error.message, true); const a = document.createElement('a'); a.href = data.signedUrl; a.download = b.dataset.bk; a.click(); store.set('alpha-bk-dl', String(Date.now())); setTimeout(() => draw().catch(() => {}), 800); });
    el.querySelectorAll('[data-bp]').forEach(b => b.onclick = async () => {
      try {
        const { data, error } = await sb.storage.from('v2-backups').createSignedUrl(b.dataset.bp, 120); if (error) throw error;
        toast('Reading the backup…'); const j = await (await fetch(data.signedUrl)).json(), c = j.counts || {}, errs = Object.entries(j.errors || {});
        modal(`<h3>What is inside</h3><p class="muted" style="margin:0 0 8px">${esc(b.dataset.bp)}<br>Made ${fmtDateTime(j.created_at)}</p>
          <div class="card" style="max-height:44vh;overflow:auto">${Object.entries(c).map(([k, n]) => `<div class="row"><div class="m"><b>${esc(k)}</b></div><span class="tag ${n ? 'ok' : ''}">${n} row${n === 1 ? '' : 's'}</span></div>`).join('')}</div>
          ${errs.length ? `<div class="err">Some tables could not be copied: ${errs.map(([k, m]) => esc(k + ': ' + m)).join('; ')}</div>` : '<p class="muted" style="margin:8px 0 0">Every table was copied without errors.</p>'}
          <button class="btn ghost" id="x" style="width:100%;margin-top:12px">Close</button>`, (m, close) => { m.querySelector('#x').onclick = close; });
      } catch (e) { toast('Could not read that backup: ' + e.message, true); } });
    const afForm = el.querySelector('#af');
    if (afForm) {
      afForm.onsubmit = e => { e.preventDefault(); const f = new FormData(afForm); af = { who: f.get('who') || '', table: f.get('table') || '', from: f.get('from') || '', to: f.get('to') || '', page: 0 }; draw().catch(x => toast(x.message, true)); };
      el.querySelector('#afx').onclick = () => { af = { who: '', table: '', from: '', to: '', page: 0 }; draw(); };
      el.querySelector('#apv').onclick = () => { af.page = Math.max(0, af.page - 1); draw(); };
      el.querySelector('#anx').onclick = () => { af.page++; draw(); };
    }
    el.querySelector('#pon')?.addEventListener('click', async e => { e.target.disabled = true; try { await enablePush(true); toast('Sign-up alerts are on'); } catch (x) { toast(x.message, true); } pstate = await pushState(); draw(); });
    el.querySelector('#poff')?.addEventListener('click', async () => { try { await disablePush(); } catch { /* ignore */ } pstate = await pushState(); draw(); });
  }
  await draw();
  return watch(['v2_profiles'], () => draw().catch(() => {}));
}
