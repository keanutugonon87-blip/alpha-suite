import { FUNDS, fundLabel, sb, db, esc, peso, fmtDate, fmtDateTime, onSync, skeleton, modal, initials, dayLabel, share, toast, resizeImage, blobToDataUrl } from '../core.js';
import { filterDocs, years as docYears, KIND_LABEL } from '../archivefilter.js';
import { CATEGORIES, LIMITS, catLabel as tkCat, studentStatusLabel, statusTone, handlerNames, studentCounts, checkNew, checkReply, notReady as ticketsNotReady } from '../tickets.js';
import { t, getLang, setLang } from '../i18n.js';
import { answerLine } from '../soa.js';
import { getTheme, setTheme, getTextSize, setTextSize } from '../display.js';
import { showOfficerProfile } from '../profile.js';
import { percentPaid } from '../money.js';
import { calendarHTML, wireCalendar, newCalState, todayYMD, catLabel } from '../coa.js';
import { auth, loadAuth, callAuth, enter, signOutViewer, signOutNow } from '../auth.js';
import { renderWelcome, rulesAccepted, RULES_VERSION } from './welcome.js';
import { renderGateway } from './gateway.js';
import { gateWanted } from '../gatelogic.js';
import { pushState, enablePush, disablePush, linkDevice } from '../push.js';

const ROSE = (() => { let t = ''; for (let i = 0; i < 72; i++) t += `<line x1="0" y1="-${i % 6 ? 90 : 86}" x2="0" y2="-94" transform="rotate(${i * 5})" stroke="#017F20" stroke-opacity="${i % 6 ? .3 : .6}" stroke-width="${i % 6 ? 1 : 1.6}"/>`; return `<svg viewBox="-100 -100 200 200" aria-hidden="true"><circle r="97" fill="none" stroke="#017F20" stroke-opacity=".4" stroke-width="1.5"/><circle r="72" fill="none" stroke="#017F20" stroke-opacity=".25" stroke-dasharray="2 5"/>${t}
  <polygon points="0,-96 11,-11 96,0 11,11 0,96 -11,11 -96,0 -11,-11" fill="#FED902" fill-opacity=".38"/><polygon points="0,-62 7,-7 62,0 7,7 0,62 -7,7 -62,0 -7,-7" transform="rotate(45)" fill="#017F20" fill-opacity=".3"/></svg>`; })();
const TABS = ['archive', 'faq', 'privacy', 'me', 'officers', 'learn', 'docs', 'bulletin'];
const GUEST_HIDE = ['me', 'docs'];
const SCENE_OF = { archive: 'fund', privacy: 'standing' };   // the Harbor and the Lighthouse scenery, kept for the two Article XVI tabs
const reduceMotion = () => matchMedia('(prefers-reduced-motion: reduce)').matches;
function countUp(el, to) {
  if (reduceMotion()) { el.textContent = peso(to); return; }
  const t0 = performance.now(), dur = 1100;
  const step = t => { const k = Math.min(1, (t - t0) / dur), e = 1 - Math.pow(1 - k, 3); el.textContent = peso(to * e); if (k < 1) requestAnimationFrame(step); else el.textContent = peso(to); };
  requestAnimationFrame(step);
}

const ME = 'alpha-me';
const PEND = 'alpha-pending-qr';   // the QR card a student scanned while waiting for approval
const Lx = (en, ceb) => getLang() === 'ceb' ? ceb : en;
const RQ_WORD = { open: ['Waiting', 'Naghulat'], review: ['Being checked', 'Gi-check'], granted: ['Granted', 'Gi-aprobar'], declined: ['Declined', 'Gi-decline'] };
/* "Add to home screen" nudge, shown once after sign-in on a phone that has not installed the app */
let deferredInstall = null;
addEventListener('beforeinstallprompt', e => { e.preventDefault(); deferredInstall = e; });
function installBar(box) {
  if (!box) return;
  try { if (localStorage.getItem('alpha-install-no') || matchMedia('(display-mode: standalone)').matches || navigator.standalone) return; } catch { return; }
  const ios = /iphone|ipad|ipod/i.test(navigator.userAgent) && !navigator.standalone;
  if (!deferredInstall && !ios) return;
  box.innerHTML = `<div class="alertbar"><span>📲 ${deferredInstall ? t('instTitle') : t('instIos')}</span><span style="display:flex;gap:6px">${deferredInstall ? `<button class="btn gold sm" id="ib">${t('instBtn')}</button>` : ''}<button class="btn ghost sm" id="in">${t('instNo')}</button></span></div>`;
  box.querySelector('#ib')?.addEventListener('click', async () => { try { deferredInstall.prompt(); await deferredInstall.userChoice; } catch { /* ignore */ } deferredInstall = null; box.innerHTML = ''; });
  box.querySelector('#in').onclick = () => { try { localStorage.setItem('alpha-install-no', '1'); } catch { /* ignore */ } box.innerHTML = ''; };
}
const sanctionText = (v, ord) => v.excused ? 'excused, no fine' : v.kind ? 'attendance record' : v.fine ? `Fine ₱${Number(v.fine).toLocaleString('en-PH')}` : v.offense === 1 ? '1st offense: verbal warning' : `${ord(v.offense)} offense: ₱25 fine`;
const ordn = n => { const r = n % 100; if (r >= 11 && r <= 13) return n + 'th'; return n + (['th','st','nd','rd'][n % 10] || 'th'); };

/* Balance reminders: a student links their own phone to their QR card, so the SAILS Treasurer can remind only those who still owe. */
async function remBox(rm, token) {
  if (!rm) return;
  const bar = (txt, btn = '') => { rm.innerHTML = `<div class="alertbar" style="margin:10px 0"><span>🔔 ${txt}</span>${btn}</div>`; };
  const ps = await pushState();
  if (ps === 'on') { try { await linkDevice(token); bar(t('remOn')); } catch { rm.innerHTML = ''; } }
  else if (ps === 'off') {
    bar(t('remOff'), `<button class="btn gold sm" id="ron">${t('turnOn')}</button>`);
    rm.querySelector('#ron').onclick = async e => { e.target.disabled = true; try { await enablePush(false, token); toast(t('remOn')); } catch (x) { toast(x.message, true); } remBox(rm, token); };
  } else if (ps === 'ios-install') bar(t('alertIos'));
  else if (ps === 'denied') bar(t('alertDenied'));
}

/* A student's own statement of account (what they paid and what they still owe), read on screen.
   A printed copy is not self-service: the student sends a request and the SAILS Treasurer hands it out and keeps the record (20 Dec 2026). */
async function statement(token) {
  let d;
  try { const { data, error } = await sb.rpc('v2_self_statement', { p_token: token }); if (error) throw error; d = data; }
  catch (e) { return toast(/function|schema cache/i.test(e.message) ? 'Statements are not switched on yet. Ask the Mayor.' : e.message, true); }
  const paid = d.payments.filter(p => p.status === 'approved').reduce((a, p) => a + +p.amount, 0), owe = d.balances.reduce((a, b) => a + +b.owed, 0);
  const rows = d.payments.map(p => `<div class="row"><div class="m"><b>${esc(p.for)}</b><small>${fmtDate(p.at)}${p.receipt_no ? ' · ' + esc(p.receipt_no) : p.status === 'approved' && p.confirmed === false ? ' · ' + t('receiptSoon') : ''}${p.fund ? ' · ' + esc(fundLabel(p.fund)) : ''}${p.status === 'pending' ? ' · awaiting approval' : ''}</small></div><b>${peso(p.amount)}</b></div>`).join('') || `<p class="empty">${t('stmtNone')}</p>`;
  const owing = d.balances.filter(b => +b.owed > 0 && !b.closed).map(b => `<div class="row"><div class="m"><b>${esc(b.charge)}</b><small>${peso(b.paid)} / ${peso(b.due)}</small></div><span class="tag bad">${peso(b.owed)}</span></div>`).join('');
  modal(`<h3>${t('stmtTitle')}</h3><p class="muted" style="margin:0 0 8px">${esc(d.name)}${d.student_no && !/^PENDING/.test(d.student_no) ? ' · ' + esc(d.student_no) : ''}</p>
    <div class="grid"><div class="stat gold"><small>${t('stmtPaid')}</small><b>${peso(paid)}</b></div><div class="stat"><small>${t('stmtOwe')}</small><b>${peso(owe)}</b></div></div>
    <div class="card" style="margin-top:10px;max-height:44vh;overflow:auto">${rows}</div>${owing ? `<div class="card">${owing}</div>` : ''}
    <p class="muted" style="font-size:.85rem;margin:10px 0 0">${Lx('Need a printed copy? Send a request. The SAILS Treasurer prepares it and keeps a record of who asked.', 'Kinahanglan og giimprenta nga kopya? Magpadala og hangyo. Ang SAILS Treasurer maghimo niini ug magtala kung kinsa ang nangayo.')}</p>
    <div style="display:flex;gap:8px;margin-top:12px"><button class="btn gold" id="sp" style="flex:1">${Lx('Request a hard copy', 'Mangayo og giimprenta nga kopya')}</button><button class="btn ghost" id="sc">${t('stmtClose')}</button></div>`,
    (m, close) => {
      m.querySelector('#sc').onclick = close;
      m.querySelector('#sp').onclick = async e => {
        e.target.disabled = true;
        try { await db(sb.rpc('v2_record_request', { p_title: 'Hard copy: statement of account', p_note: null, p_token: token, p_to: 'treasurer' })); close(); toast(Lx('Request sent to the SAILS Treasurer. You will see the answer under My requests.', 'Napadala na ang hangyo sa SAILS Treasurer. Makita nimo ang tubag sa My requests.')); }
        catch (x) { e.target.disabled = false; toast(/open requests/i.test(x.message || '') ? Lx('You already have open requests for the Treasurer. Wait for the answer first.', 'Naa kay bukas pa nga hangyo sa Treasurer. Hulat sa tubag una.') : /function|schema cache|does not exist/i.test(x.message || '') ? t('requestNotReady') : x.message, true); }
      };
    });
}

function renderMe(host, opts = {}) {
  const get = () => { try { return localStorage.getItem(ME) || ''; } catch { return ''; } };
  const put = v => { try { v ? localStorage.setItem(ME, v) : localStorage.removeItem(ME); } catch { /* ignore */ } };
  const CK = 'alpha-me-cache';
  const cget = tk => { try { const c = JSON.parse(localStorage.getItem(CK) || 'null'); return c && c.token === tk ? c : null; } catch { return null; } };
  const cput = (token, data, note) => { try { localStorage.setItem(CK, JSON.stringify({ token, at: Date.now(), data, note })); } catch { /* ignore */ } };
  const netErr = e => !navigator.onLine || /failed to fetch|networkerror|load failed|network request/i.test(e?.message || '');
  const myRequests = data => {
    const rows = [...(data.fundq || []).map(r => ({ ...r, k: Lx('Fund records', 'Rekord sa pondo') })), ...(data.recq || []).map(r => ({ ...r, rec: true, k: Lx('Record request', 'Hangyo sa rekord') }))].sort((a, b) => new Date(b.created_at) - new Date(a.created_at)).slice(0, 8);
    return rows.length ? `<h3 class="sec">${Lx('My requests', 'Akong mga hangyo')}</h3><div class="card">${rows.map(r => `<div class="row"><div class="m"><b>${esc(r.title)}</b><small>${esc(r.k)} · ${fmtDate(r.created_at)}</small></div><span class="tag ${r.status === 'granted' ? 'ok' : r.status === 'declined' ? 'bad' : 'warn'}">${Lx(...(RQ_WORD[r.status] || [r.status, r.status]))}</span></div>${r.rec && answerLine(r) ? `<p style="margin:2px 0 8px;white-space:pre-wrap">${esc(answerLine(r))}</p>` : ''}`).join('')}</div>` : '';
  };
  async function show(token) {
    host.innerHTML = skeleton(3);
    try {
      let data, note = '', stale = 0;
      try {
        const { data: d, error } = await sb.rpc('v2_self_check', { p_token: token }); if (error) throw error; data = d;
        note = await sb.rpc('v2_public_pay_note').then(r => r.data || '', () => '');   // empty until the v4 SQL is run
        data.pay = await sb.rpc('v2_self_statement', { p_token: token }).then(r => (r.data?.payments || []).slice(0, 6), () => []);
        data.fundq = await sb.rpc('v2_my_fund_requests', { p_token: token }).then(r => r.data || [], () => []);
        data.recq = await sb.rpc('v2_my_record_requests', { p_token: token }).then(r => r.data || [], () => []);
        cput(token, data, note);
      } catch (e) { const c = cget(token); if (c && netErr(e)) { data = c.data; note = c.note || ''; stale = c.at; } else throw e; }
      put(token);
      const owed = data.balances.reduce((a, b) => a + +b.owed, 0), open = data.violations.filter(v => v.status !== 'resolved');
      host.innerHTML = `<div id="inst"></div>${stale ? `<div class="alertbar"><span>📴 ${t('offlineAsOf')} ${fmtDate(stale)}</span></div>` : ''}<div class="card pad"><small>${t('hello')}</small><h2 style="margin:2px 0 8px">${esc(data.name)}</h2>
        <div style="font-size:1.15rem;font-weight:700;color:var(${owed ? '--bad' : '--ok'})">${owed ? `${t('owed')} ${peso(owed)}` : '✓ ' + t('clear')}</div></div>
        ${owed && note ? `<div class="card pad"><b>${t('howPay')}</b><p style="margin:4px 0 8px;white-space:pre-line">${esc(note)}</p><button class="btn ghost sm" id="cpn">${t('copy')}</button></div>` : ''}
        <div class="card">${data.balances.map(b => `<div class="row"><div class="m"><b>${esc(b.charge)}</b><small>${b.waived ? t('excusedNote') : `${peso(b.paid)} / ${peso(b.due)}`}</small>${+b.paid > 0 && +b.owed > 0 ? `<div class="prog mini" role="img" aria-label="${percentPaid(b.paid, b.due)}%"><i style="width:${percentPaid(b.paid, b.due)}%"></i></div>` : ''}</div><span class="tag ${+b.owed ? 'bad' : 'ok'}">${+b.owed ? peso(b.owed) : b.waived ? t('excused') : t('paid')}</span></div>`).join('') || '<p class="empty">—</p>'}</div>
        ${(data.pay || []).length ? `<h3 class="sec">${t('myPays')}</h3><div class="card">${data.pay.map(p => `<div class="row"><div class="m"><b>${esc(p.for || '—')}</b><small>${fmtDate(p.at)}${p.receipt_no ? ' · ' + esc(p.receipt_no) : p.confirmed === false ? ' · ' + t('receiptSoon') : ''}${p.status === 'pending' ? ' · ' + t('pendingTag') : ''}</small></div><span class="tag ok">${peso(p.amount)}</span></div>`).join('')}</div>` : ''}
        <div class="card">${data.violations.map(v => `<div class="row"><div class="m"><b>${esc(v.standard)}</b><small>${fmtDate(v.date)} · ${sanctionText(v, ordn)}</small></div><span class="tag ${v.status === 'resolved' ? 'ok' : 'bad'}">${v.status === 'resolved' ? t('resolved') : t('outstanding')}</span></div>`).join('') || `<div class="empty"><b>${t('noviol')}</b></div>`}</div>
        ${myRequests(data)}
        <div id="rm"></div>
        <p style="text-align:center;display:flex;gap:8px;justify-content:center;flex-wrap:wrap"><button class="btn gold sm" id="st" ${stale ? 'disabled' : ''}>${t('stmt')}</button><button class="btn ghost sm" id="fg">${t('forget')}</button></p>`;
      installBar(host.querySelector('#inst'));
      host.querySelector('#cpn')?.addEventListener('click', async () => { try { await navigator.clipboard.writeText(note); toast(t('copied')); } catch { toast(note); } });
      host.querySelector('#fg').onclick = async () => { put(''); try { localStorage.removeItem(CK); } catch { /* ignore */ } await signOutViewer().catch(() => {}); await loadAuth().catch(() => {}); if (auth.require) location.reload(); else start(); };
      host.querySelector('#st').onclick = () => statement(token);
      if (!stale) remBox(host.querySelector('#rm'), token);
    } catch (e) { put(''); start(e.message); }
  }
  /* Sign in: Student ID + PIN, or the QR card. First time, the QR card proves who you are while you choose a PIN. */
  const SID = 'alpha-sid', lastId = () => { try { return localStorage.getItem(SID) || ''; } catch { return ''; } };
  const rememberId = v => { try { localStorage.setItem(SID, v); } catch { /* ignore */ } };
  const missing = e => /function|schema cache|does not exist/i.test(e?.message || '');
  const pinErr = d => d.error === 'locked' ? t('pinLocked').replace('{n}', d.wait_minutes).replace('{t}', new Date(Date.now() + d.wait_minutes * 60000).toLocaleTimeString('en-PH', { hour: 'numeric', minute: '2-digit', timeZone: 'Asia/Manila' })) : d.error === 'pending' ? Lx('Your access is still waiting for approval from the SAILS officers.', 'Naghulat pa ang imong access sa aprobal sa mga SAILS officer.') : d.error === 'revoked' ? t('pinRevoked') : d.error === 'mismatch' ? t('pinMismatchId') : d.error === 'weak' ? t('pinWeak') : d.error === 'format' ? t('pinFormat') : t('pinBad');
  const done = async tk => { await loadAuth().catch(() => {}); return opts.lock ? opts.onSignedIn() : show(tk); };
  const pin = (id, ac, ph = '••••••') => `<div class="pw"><input id="${id}" type="password" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" autocomplete="${ac}" placeholder="${ph}" required><button type="button" class="eye" data-eye="${id}" aria-label="${t('showPin')}" aria-pressed="false">👁</button></div>`;
  const eyes = () => host.querySelectorAll('[data-eye]').forEach(b => b.onclick = () => { const i = host.querySelector('#' + b.dataset.eye), show = i.type === 'password'; i.type = show ? 'text' : 'password'; b.setAttribute('aria-pressed', show); b.setAttribute('aria-label', t(show ? 'hidePin' : 'showPin')); b.textContent = show ? '🙈' : '👁'; });
  const grab = (box, fn, done) => async () => { try { const tk = await fn(); if (tk) done(tk); } catch (e) { box.textContent = e.message; } };
  const qrButtons = () => `<button type="button" class="btn ghost" id="sc">${t('scan')}</button><label class="btn ghost" style="cursor:pointer">${t('photo')}<input id="ph" type="file" accept="image/*" hidden></label><button type="button" class="btn ghost" id="pa">${t('paste')}</button>`;
  function qrWire(box, done) {
    host.querySelector('#sc').onclick = grab(box, () => import('../qr.js').then(q => q.scanRaw()), done);
    host.querySelector('#ph').onchange = e => e.target.files[0] && grab(box, () => import('../qr.js').then(q => q.readQRFromFile(e.target.files[0])), done)();
    host.querySelector('#pa').onclick = grab(box, () => { const v = prompt(t('pasteAsk')); return v && v.trim(); }, done);
  }
  const getPend = () => { try { return localStorage.getItem(PEND) || ''; } catch { return ''; } };
  const putPend = v => { try { v ? localStorage.setItem(PEND, v) : localStorage.removeItem(PEND); } catch { /* ignore */ } };
  /* Scan the card, ask for access, wait for the VP Internal and the President, then choose a PIN. */
  async function verify(tk, id = lastId(), next = () => setup('', tk, id)) {
    if (opts.lock && !rulesAccepted() && opts.onNeedRules) return opts.onNeedRules();
    host.innerHTML = skeleton(2);
    try {
      const { data: d, error } = await sb.rpc('v2_access_request', { p_token: tk, p_rules: rulesAccepted() ? RULES_VERSION : '' }); if (error) throw error;
      if (!d.ok) return setup(d.error === 'noid' ? Lx('Your Student ID is not on the system yet. Ask your Class Mayor to send it to the SAILS officers.', 'Wala pa sa sistema ang imong Student ID. Pangutana sa imong Class Mayor aron ipadala sa mga SAILS officer.') : Lx('This card is not active. Ask the SAILS Secretary or VP Internal.', 'Dili aktibo kini nga card. Pangutana sa SAILS Secretary o VP Internal.'));
      putPend(tk);
      if (d.status === 'approved') return next();
      waiting(tk, d, next);
    } catch (e) { setup(netErr(e) ? t('noNet') : e.message); }
  }
  function waiting(tk, d, next = () => setup('', tk, lastId())) {
    const denied = d.status === 'denied', step = (label, name, at, wait) => `<div class="row"><div class="m"><b>${label}</b><small>${at ? esc(name) + ' · ' + fmtDate(at) : wait}</small></div><span class="tag ${at ? 'ok' : 'warn'}">${at ? '✓' : '…'}</span></div>`;
    host.innerHTML = `<div id="wt"><div class="card pad" style="text-align:center"><small>${t('hello')}</small><h2 style="margin:2px 0">${esc(d.name)}</h2><small class="muted">${esc(d.student_no)}</small>
      <p style="margin:12px 0 0">${denied ? `<b>${Lx('Not approved yet', 'Wala pa maaprobahan')}</b><br>${esc(d.deny_note || '')}<br><small class="muted">${esc(d.denied_by || '')}</small>` : Lx('Your QR card is verified. The SAILS officers now approve your access. This can take a day or two. You can close this page and come back.', 'Napamatud-an ang imong QR card. Gi-aprobahan na sa mga SAILS officer ang imong access. Mahimong molungtad og usa o duha ka adlaw. Pwede nimo isira ang panid ug balikan.')}</p></div>
      <div class="card"><div class="row"><div class="m"><b>${Lx('QR card verified', 'Napamatud-an ang QR card')}</b></div><span class="tag ok">✓</span></div>${step(Lx('SAILS VP Internal approves', 'Mo-aprobar ang SAILS VP Internal'), d.vpi_name, d.vpi_at, Lx('waiting', 'naghulat'))}${step(Lx('SAILS President approves', 'Mo-aprobar ang SAILS President'), d.pres_name, d.pres_at, Lx('waiting', 'naghulat'))}
        <div class="row"><div class="m"><b>${Lx('Choose your PIN', 'Pili og PIN')}</b><small>${Lx('opens after approval', 'mo-abli human sa aprobal')}</small></div><span class="tag">🔒</span></div></div>
      <p style="text-align:center;display:flex;gap:8px;justify-content:center;flex-wrap:wrap">${denied ? `<button class="btn gold sm" id="ag">${Lx('Ask again', 'Mangayo pag-usab')}</button>` : `<button class="btn gold sm" id="ck">${Lx('Check again', 'Susiha pag-usab')}</button>`}<button class="btn ghost sm" id="bk">${t('back')}</button></p></div>`;
    const check = async quiet => { try { const { data: x } = await sb.rpc('v2_access_status', { p_token: tk }); if (!x || !x.ok) return;
      if (x.status === 'approved') { toast(Lx('Approved!', 'Naaprobahan!')); return next(); }
      if (x.status !== d.status || x.vpi_at !== d.vpi_at || x.pres_at !== d.pres_at) return waiting(tk, x, next);
      if (!quiet) toast(Lx('Still waiting for the officers', 'Naghulat pa sa mga officer')); } catch (e) { if (!quiet) toast(netErr(e) ? t('noNet') : e.message, true); } };
    host.querySelector('#ck')?.addEventListener('click', () => check(false));
    host.querySelector('#ag')?.addEventListener('click', () => verify(tk, lastId(), next));
    host.querySelector('#bk').onclick = () => { putPend(''); start(); };
    const iv = setInterval(() => { if (!host.isConnected || !host.querySelector('#wt')) return clearInterval(iv); check(true); }, 15000);
  }
  async function resume(tk) {
    try { const { data: d, error } = await sb.rpc('v2_access_status', { p_token: tk }); if (error || !d || !d.ok || d.status === 'none') throw new Error('stale');
      if (d.status === 'approved') return setup('', tk, lastId()); waiting(tk, d); } catch { putPend(''); opts.first ? setup() : start(); }
  }
  function start(err = '') {
    host.innerHTML = `<div class="card pad" style="text-align:center"><h3>${opts.lock ? t('lockTitle') : t('mytitle')}</h3><p class="muted">${opts.lock ? t('lockDesc') : t('mydesc')}</p>
      <form id="pf" style="display:grid;gap:6px;max-width:320px;margin:14px auto 0;text-align:left">
        <label for="sid">${t('studentId')}</label><input id="sid" autocomplete="username" autocapitalize="characters" spellcheck="false" placeholder="26-0000-000" required value="${esc(lastId())}">
        <label for="spin">${t('pin')}</label>${pin('spin', 'current-password')}
        <button class="btn gold" style="margin-top:6px">${t('signin2')}</button></form>
      <p style="margin:12px 0 0"><a href="#" id="np">${t('firstTime')}</a></p>
      ${opts.lock ? `<form id="gf" style="display:grid;gap:6px;max-width:320px;margin:14px auto 0;text-align:left"><label for="gc">${t('guestCode')}</label><div style="display:flex;gap:8px"><input id="gc" autocapitalize="characters" spellcheck="false" placeholder="XXXXX-XXXXX" style="flex:1"><button class="btn ghost">${t('guestGo')}</button></div><small class="muted">${t('guestHint')}</small></form>
        <p style="margin:14px 0 0;font-size:.9rem"><a href="#/staff">${t('officerEmail')}</a></p>` : ''}
      ${opts.lock ? '' : `<details style="max-width:320px;margin:14px auto 0;text-align:left"><summary>${t('useQr')}</summary><div style="display:grid;gap:8px;margin-top:8px">${qrButtons()}</div></details>`}
      <div class="err" id="er" role="alert" style="margin-top:10px">${esc(err)}</div></div>`;
    const er = host.querySelector('#er'); eyes();
    if (!opts.lock) qrWire(er, tk => verify(tk, lastId(), () => done(tk)));
    host.querySelector('#np').onclick = e => { e.preventDefault(); setup(); };
    const gf = host.querySelector('#gf');
    if (gf) gf.onsubmit = async e => { e.preventDefault(); const b = gf.querySelector('button'); b.disabled = true; er.textContent = '';
      try { const d = await callAuth({ action: 'guest', code: host.querySelector('#gc').value }); if (!d.ok) er.textContent = d.error === 'server' ? t('noNet') : t('guestBad'); else { await enter(d); return done(''); } }
      catch (x) { er.textContent = netErr(x) ? t('noNet') : x.message; } b.disabled = false; };
    host.querySelector('#pf').onsubmit = async e => { e.preventDefault(); const btn = e.target.querySelector('button'), id = host.querySelector('#sid').value.trim(); btn.disabled = true; er.textContent = '';
      try { const data = await callAuth({ action: 'login', student_no: id, pin: host.querySelector('#spin').value });
        if (data.ok) { await enter(data); rememberId(id); return done(data.token); } er.textContent = pinErr(data); host.querySelector('#spin').value = ''; }
      catch (x) { er.textContent = missing(x) ? t('pinNotReady') : netErr(x) ? t('noNet') : x.message; } btn.disabled = false; };
  }
  function setup(err = '', token = '', id = lastId()) {
    host.innerHTML = `<div class="card pad" style="text-align:center"><h3>${token ? Lx('Choose your PIN', 'Pili og PIN') : Lx('Scan your QR card', 'I-scan ang imong QR card')}</h3><p class="muted">${token ? Lx('You are approved. Choose a 6-digit PIN. After that you only need your Student ID and PIN.', 'Naaprobahan ka na. Pili og 6-ka-numero nga PIN. Human niana Student ID ug PIN na lang.') : Lx('Scan the QR card the SAILS officers gave you. That shows you are on the class list. Then the VP Internal and the President approve you, and you can choose a PIN. Lost PIN? Scan again to choose a new one.', 'I-scan ang QR card nga gihatag sa mga SAILS officer. Mao kini ang pamatuod nga naa ka sa listahan sa klase. Unya mo-aprobar ang VP Internal ug President, ug makapili ka na og PIN. Nalimtan ang PIN? I-scan pag-usab aron mopili og bag-o.')}</p>
      <div style="display:grid;gap:8px;max-width:320px;margin:12px auto 0;text-align:left">
        <div style="display:grid;gap:8px" id="qrs">${token ? `<div class="tag ok" style="justify-self:start">✓ ${t('qrRead')}</div>` : qrButtons()}</div>
        ${token ? `<form id="sf" style="display:grid;gap:6px"><label for="sid">${t('studentId')}</label><input id="sid" autocomplete="username" autocapitalize="characters" spellcheck="false" placeholder="26-0000-000" required value="${esc(id)}">
          <label for="n1">${t('pinNew')}</label>${pin('n1', 'new-password')}
          <label for="n2">${t('pinConfirm')}</label>${pin('n2', 'new-password')}
          <button class="btn gold" style="margin-top:6px">${t('pinSave')}</button></form>` : ''}</div>
      <p style="margin:12px 0 0"><a href="#" id="bk">${t('back')}</a></p><div class="err" id="er" role="alert" style="margin-top:10px">${esc(err)}</div></div>`;
    const er = host.querySelector('#er'), keep = () => host.querySelector('#sid')?.value || id; eyes();
    if (!token) qrWire(er, tk => verify(tk, keep()));
    host.querySelector('#bk').onclick = e => { e.preventDefault(); start(); };
    if (token) host.querySelector('#sf').onsubmit = async e => { e.preventDefault(); const btn = e.target.querySelector('button'), n1 = host.querySelector('#n1').value; er.textContent = '';
      if (!token) return void (er.textContent = t('qrNeeded'));
      if (n1 !== host.querySelector('#n2').value) return void (er.textContent = t('pinNoMatch'));
      btn.disabled = true;
      try { const data = await callAuth({ action: 'setup', student_no: keep().trim(), token, pin: n1 });
        if (data.ok) { await enter(data); rememberId(keep().trim()); toast(t('pinSaved')); putPend(''); return done(data.token); } er.textContent = pinErr(data); }
      catch (x) { er.textContent = missing(x) ? t('pinNotReady') : netErr(x) ? t('noNet') : x.message; } btn.disabled = false; };
  }
  const saved = get();
  if (opts.lock) { const pend = getPend(); if (pend) resume(pend); else if (opts.first) setup(); else start(); }
  else if (saved) show(saved);
  else if (auth.member_id) sb.rpc('v2_my_token').then(r => r.data ? show(r.data) : start(), () => start());   // signed in already: no scanning needed
  else start();
}

/* Placeholder shaped like the Home tab (brand card, standing card, four tiles), so the page does not jump when the data arrives. */
const homeSkeleton = () => `<div class="hm"><div class="skel" style="height:150px;border-radius:20px;margin:0"></div><div class="skel" style="height:190px;border-radius:20px;margin:0"></div><div class="hm-g">${'<div class="skel" style="height:78px;margin:0"></div>'.repeat(4)}</div></div>`;
export async function renderPublic(root) {
  await loadAuth();
  if (!['student', 'officer', 'guest'].includes(auth.kind)) return lockScreen(root);   // the class page opens only after the welcome, the rules and a sign-in (the server reports 'open' to everyone while Require sign-in is off, so go by who the visitor really is)
  if (auth.kind === 'student' && !rulesAccepted()) return renderWelcome(root, () => renderPublic(root), { signedIn: true });   // students who signed in before the rules existed read and agree once
  root.innerHTML = `<div class="top"><span class="crest-ring"><img src="assets/wolf-crest.png" alt=""></span><div class="t"><b>SAILS ’28</b><small>PIT-COMED · Batch 28</small></div>
    <span class="chip" id="sync"><i></i><span>Live</span></span><button class="btn ghost sm" id="txt" aria-label="Display: text size and dark mode" title="Text size, dark mode, scenery">Aa</button><button class="btn ghost sm" id="lang" aria-label="Language">${getLang() === 'ceb' ? 'EN' : 'CEB'}</button>${auth.kind === 'guest' ? `<button class="btn ghost sm" id="so">${t('signOut')}</button>` : ''}<a class="btn gold sm" href="#/staff" style="text-decoration:none;display:inline-grid;align-items:center">${t('signin')}</a></div>
    <main id="m" style="padding-bottom:40px">${homeSkeleton()}</main>`;
  const off = onSync((s, d) => { const c = root.querySelector('#sync'); if (!c) return; c.className = 'chip ' + s;
    c.querySelector('span').textContent = { live: 'Live', syncing: 'Syncing…', offline: 'Offline', error: 'Sync error' }[s]; c.title = d || ''; });
  let ang = 0, lastTab = '', lastTop = '', pstate = 'unsupported', tab = 'home', cal = newCalState(), data = null, animated = false, pdOpen = null, dq = '', dkind = 'all', dyear = 'all';
  const ord = n => { const r = n % 100; if (r >= 11 && r <= 13) return n + 'th'; return n + (['th','st','nd','rd'][n % 10] || 'th'); };
  const isOpen = v => v.status !== 'resolved';
  const m = root.querySelector('#m');
  root.querySelector('#lang').onclick = () => { setLang(getLang() === 'ceb' ? 'en' : 'ceb'); renderPublic(root); };
  root.querySelector('#so')?.addEventListener('click', async () => { await signOutViewer().catch(() => {}); location.reload(); });
  // An officer who is already signed in on this phone goes straight into that account. This row lets them switch to another officer's login (sign out, then the sign-in form).
  if (auth.kind === 'officer' && !root.querySelector('#swrow')) {
    root.querySelector('.top')?.insertAdjacentHTML('afterend', `<p id="swrow" class="muted" style="margin:6px 14px 0;font-size:.85rem">${getLang() === 'ceb' ? 'Naka-sign in isip opisyal' : 'Signed in as an officer'}${auth.name ? ` (${esc(auth.name)})` : ''} · <a href="#" id="sw">${getLang() === 'ceb' ? 'Ilisan ang opisyal' : 'Switch officer'}</a></p>`);
    root.querySelector('#sw').onclick = async e => { e.preventDefault(); await signOutNow(); location.hash = '#/staff'; location.reload(); };
  }
  root.querySelector('#txt').onclick = () => {
    let sceneChanged = false; const th = getTheme(), sz = getTextSize(), on = (c, v) => c === v ? ' on' : '';
    modal(`<h3>${t('display')}</h3><label>${t('textSize')}</label><div class="dispgrid" data-g="sz">${[[100, 'Aa'], [115, 'Aa+'], [130, 'Aa++']].map(([v, l]) => `<button class="btn ghost${on(sz, v)}" data-v="${v}" aria-pressed="${sz === v}">${l}</button>`).join('')}</div>
      <label>${t('theme')}</label><div class="dispgrid" data-g="th">${[['auto', t('themeAuto')], ['light', t('themeLight')], ['dark', t('themeDark')]].map(([v, l]) => `<button class="btn ghost${on(th, v)}" data-v="${v}" aria-pressed="${th === v}">${l}</button>`).join('')}</div>
      <div id="musbox"></div><button class="btn ghost" id="dx" style="width:100%">${t('done')}</button>`, (m, close) => {
      import('../music.js').then(mu => mu.fillPanel(m.querySelector('#musbox'))).catch(() => {});
      m.querySelector('#dx').onclick = () => { close(); if (sceneChanged) renderPublic(root); };
      m.querySelectorAll('[data-g] .btn').forEach(b => b.onclick = () => { const g = b.parentElement.dataset.g; if (g === 'sz') setTextSize(+b.dataset.v); else setTheme(b.dataset.v);
        b.parentElement.querySelectorAll('.btn').forEach(x => { x.classList.toggle('on', x === b); x.setAttribute('aria-pressed', x === b); }); });
    });
  };

  const byDay = list => { const g = new Map(); list.forEach(e => { const k = dayLabel(e.at); g.set(k, [...(g.get(k) || []), e]); }); return g; };
  const entryRow = e => `<div class="row"><div class="lead"><span class="ini ${e.kind === 'expense' ? 'out' : ''}">${esc(initials(e.payer))}</span>
    <div class="m"><b>${esc(e.payer || '—')}</b><small>${esc(e.purpose || e.category)}${e.fund ? ' · ' + esc(fundLabel(e.fund)) : ''}</small></div></div><span class="amt ${e.kind === 'expense' ? 'out' : 'in'}">${e.kind === 'expense' ? '−' : '+'}${peso(e.amount)}</span></div>`;
  const grouped = list => list.length ? [...byDay(list)].map(([d, es]) => `<div class="dayhead">${esc(d)}</div>${es.map(entryRow).join('')}`).join('') : `<div class="empty"><b>${t('noentries')}</b>${t('noentriesd')}</div>`;

  /* CBL Article XVI: the official archive (Sections 1 and 2) and the data-protection notice (Sections 3 to 5) */
  const CATS = [['CBL and amendments', 'cbl'], ['Membership records', 'membership'], ['Election documents', 'election'], ['Minutes', 'minutes'], ['Resolutions', 'resolution'], ['Annual plans', 'plan'], ['Accomplishment reports', 'accomplishment'], ['Financial reports', 'financial'], ['Inventory and turnover documents', 'inventory']];
  const tok = () => { try { return localStorage.getItem(ME) || null; } catch { return null; } };   // the QR-card token My Status already keeps on this phone
  const canAsk = () => ['student', 'officer'].includes(auth.kind) || !!tok();
  const age = d => Math.floor((Date.now() - new Date(d)) / 864e5);
  function askRecord(title = '', hint = '', to = 'secretary') {
    modal(`<h3>${t(to === 'treasurer' ? 'askReceipt' : 'askRecord')}</h3><p class="muted" style="margin:0 0 8px">${t(to === 'treasurer' ? 'askReceiptNote' : 'askRecordNote')}</p>
      <label>${t('whichRecord')}</label><input id="rq-t" maxlength="120" value="${esc(title)}" placeholder="${esc(hint || t('whichEg'))}">
      <label>${t('whyNeeded')}</label><textarea id="rq-n" rows="3" maxlength="500"></textarea>
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" id="rq-go" style="flex:1">${t('sendRequest')}</button><button class="btn ghost" id="rq-x">${t('cancel')}</button></div>`, (el, close) => {
      el.querySelector('#rq-x').onclick = close;
      el.querySelector('#rq-go').onclick = async e => {
        const ttl = el.querySelector('#rq-t').value.trim(); if (ttl.length < 3) return toast(t('whichRecord'), true);
        e.target.disabled = true;
        try { await db(sb.rpc('v2_record_request', { p_title: ttl, p_note: el.querySelector('#rq-n').value.trim() || null, p_token: tok(), ...(to === 'treasurer' ? { p_to: 'treasurer' } : {}) })); close(); toast(t('requestSent')); await load(); }
        catch (x) { e.target.disabled = false; toast(/function|schema cache|does not exist/i.test(x.message || '') ? t('requestNotReady') : x.message, true); }
      };
    });
  }
  function askFund() {
    modal(`<h3>${LL('Fund transparency request', 'Hangyo sa pagkabutang sa pondo')}</h3><p class="muted" style="margin:0 0 8px">${LL('The SAILS Treasurer answers and the SAILS Auditor verifies it before you see it. The Secretary and VP Internal sign as witnesses.', 'Motubag ang SAILS Treasurer ug i-verify sa SAILS Auditor una nimo makita. Mopirma ang Secretary ug VP Internal isip saksi.')}</p>
      <label>${LL('What do you want to see?', 'Unsay gusto nimong makita?')}</label><input id="fq-t" maxlength="120" placeholder="${esc(LL('e.g. Where the Foundation Week fund went', 'pananglitan: Asa gigamit ang pondo sa Foundation Week'))}">
      <label>${t('whyNeeded')}</label><textarea id="fq-n" rows="3" maxlength="500"></textarea>
      <div style="display:flex;gap:8px;margin-top:14px"><button class="btn gold" id="fq-go" style="flex:1">${t('sendRequest')}</button><button class="btn ghost" id="fq-x">${t('cancel')}</button></div>`, (el, close) => {
      el.querySelector('#fq-x').onclick = close;
      el.querySelector('#fq-go').onclick = async e => {
        const ttl = el.querySelector('#fq-t').value.trim(); if (ttl.length < 3) return toast(LL('Say what you want to see', 'Isulti unsay gusto nimong makita'), true);
        e.target.disabled = true;
        try { await db(sb.rpc('v2_fund_request', { p_title: ttl, p_note: el.querySelector('#fq-n').value.trim() || null, p_token: tok() })); close(); toast(t('requestSent')); await load(); }
        catch (x) { e.target.disabled = false; toast(/function|schema cache|does not exist/i.test(x.message || '') ? t('requestNotReady') : x.message, true); }
      };
    });
  }
  /* Help tickets: ask the officers for help and follow the answer. Needs the v98 SQL (the button still shows; it explains if it is not ready). */
  const lang = () => (getLang() === 'ceb' ? 'ceb' : 'en');
  const pic = (src, alt) => (src ? `<img class="tk-pic" src="${src}" alt="${esc(alt)}">` : '');
  function askHelp() {
    modal(`<h3>${LL('Ask for help', 'Mangayo og tabang')}</h3><p class="muted" style="margin:0 0 8px">${LL('Tell the officers what is wrong. Only you and the officers who handle it can read your ticket.', 'Isulti sa mga officer unsay problema. Ikaw ra ug ang mga officer nga mo-atiman niini ang makabasa sa imong ticket.')}</p>
      <label for="tk-c">${LL('What is it about?', 'Mahitungod sa unsa?')}</label><select id="tk-c">${CATEGORIES.map(c => `<option value="${c.id}">${esc(lang() === 'ceb' ? c.ceb : c.en)}</option>`).join('')}</select>
      <small id="tk-h" class="muted"></small>
      <label for="tk-s">${LL('Subject', 'Ulohan')}</label><input id="tk-s" maxlength="${LIMITS.subject[1]}" placeholder="${esc(LL('e.g. My payment is not showing', 'pananglitan: Wala makita ang akong bayad'))}">
      <label for="tk-b">${LL('Describe the problem', 'Ihulagway ang problema')}</label><textarea id="tk-b" rows="4" maxlength="${LIMITS.body[1]}"></textarea>
      <input type="file" id="tk-f" accept="image/*" hidden><div style="display:flex;gap:8px;align-items:center;margin-top:6px"><button class="btn ghost sm" id="tk-p" type="button">${LL('+ Add a photo', '+ Dugangi og litrato')}</button><small id="tk-pn" class="muted"></small></div>
      <p id="tk-er" class="err" role="alert" style="margin:6px 0 0"></p>
      <div style="display:flex;gap:8px;margin-top:12px"><button class="btn gold" id="tk-go" style="flex:1">${LL('Send ticket', 'Ipadala ang ticket')}</button><button class="btn ghost" id="tk-x">${t('cancel')}</button></div>`, (el, close) => {
      let photo = null; const er = el.querySelector('#tk-er'), sel = el.querySelector('#tk-c');
      const hint = () => { const c = CATEGORIES.find(k => k.id === sel.value); el.querySelector('#tk-h').textContent = `${lang() === 'ceb' ? c.hintCeb : c.hintEn} · ${LL('Answered by', 'Motubag')}: ${handlerNames(c.id, lang())}`; };
      sel.onchange = hint; hint();
      el.querySelector('#tk-x').onclick = close;
      el.querySelector('#tk-p').onclick = () => el.querySelector('#tk-f').click();
      el.querySelector('#tk-f').onchange = async e => { const f = e.target.files[0]; if (!f) return; try { photo = await blobToDataUrl(await resizeImage(f, 1000, 0.6)); el.querySelector('#tk-pn').textContent = LL('Photo ready', 'Andam na ang litrato'); er.textContent = ''; } catch { photo = null; er.textContent = LL('That picture could not be read.', 'Dili mabasa kana nga litrato.'); } };
      el.querySelector('#tk-go').onclick = async e => {
        const v = { category: sel.value, subject: el.querySelector('#tk-s').value, body: el.querySelector('#tk-b').value }, bad = checkNew(v); if (bad) { er.textContent = bad; return; }
        e.target.disabled = true; er.textContent = '';
        try { const { error } = await sb.rpc('v2_ticket_open', { p_category: v.category, p_subject: v.subject.trim(), p_body: v.body.trim(), p_image: photo, p_token: tok() }); if (error) throw error; close(); toast(LL('Ticket sent. The officers will answer here.', 'Napadala na ang ticket. Motubag ang mga officer dinhi.')); await load(); }
        catch (x) { e.target.disabled = false; er.textContent = ticketsNotReady(x) ? LL('Help tickets are not switched on yet. Ask the Mayor.', 'Wala pa ma-on ang help tickets. Pangayo sa Mayor.') : x.message; }
      };
    });
  }
  async function ticketThread(id) {
    let d; try { const r = await sb.rpc('v2_ticket_thread', { p_id: id, p_token: tok() }); if (r.error) throw r.error; d = r.data; } catch (x) { return toast(x.message, true); }
    const tk = d.ticket, msgs = d.messages || [];
    modal(`<h3 style="margin:0 0 2px">${esc(tk.subject)}</h3><p class="muted" style="margin:0 0 8px">${esc(tk.ticket_no || '')} · ${esc(tkCat(tk.category, lang()))} · ${esc(fmtDateTime(tk.created_at))}</p>
      <div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:8px"><span class="tag ${statusTone(tk.status)}">${esc(studentStatusLabel(tk.status, lang()))}</span>${tk.assigned_name ? `<span class="tag">${LL('With', 'Kang')} ${esc(tk.assigned_name)}</span>` : ''}</div>
      ${tk.status === 'waiting' ? `<div class="alertbar" style="margin-bottom:8px"><span>${LL('The officers asked you something. Please reply below.', 'Naay gipangutana ang mga officer. Palihog tubaga sa ubos.')}</span></div>` : ''}
      <div class="tk-thread" id="th"><div class="tk-msg"><b>${LL('You', 'Ikaw')}</b><span>${esc(tk.body)}</span>${pic(tk.photo, LL('Your photo', 'Imong litrato'))}</div>
        ${msgs.map(m => `<div class="tk-msg ${m.author === 'staff' ? 'staff' : ''}"><b>${m.author === 'staff' ? esc(m.author_name || LL('Officer', 'Officer')) : LL('You', 'Ikaw')} <small>${esc(fmtDateTime(m.created_at))}</small></b>${m.body ? `<span>${esc(m.body)}</span>` : ''}${pic(m.photo, LL('Photo', 'Litrato'))}</div>`).join('')}</div>
      <label for="tr-b" style="margin-top:10px">${tk.status === 'resolved' ? LL('Not solved? Reply to reopen it', 'Wala pa nasulbad? Tubaga aron maablihan pag-usab') : LL('Your reply', 'Imong tubag')}</label><textarea id="tr-b" rows="3" maxlength="${LIMITS.reply}"></textarea>
      <input type="file" id="tr-f" accept="image/*" hidden><small id="tr-pn" class="muted"></small><p id="tr-er" class="err" role="alert" style="margin:6px 0 0"></p>
      <div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:8px"><button class="btn gold" id="tr-go" style="flex:1">${LL('Send reply', 'Ipadala ang tubag')}</button><button class="btn ghost sm" id="tr-p" type="button">${LL('+ Photo', '+ Litrato')}</button><button class="btn ghost" id="tr-x">${LL('Close', 'Sirado')}</button></div>`, (el, close) => {
      let photo = null; const er = el.querySelector('#tr-er'), th = el.querySelector('#th'); th.scrollTop = th.scrollHeight;
      el.querySelector('#tr-x').onclick = close; el.querySelector('#tr-p').onclick = () => el.querySelector('#tr-f').click();
      el.querySelector('#tr-f').onchange = async e => { const f = e.target.files[0]; if (!f) return; try { photo = await blobToDataUrl(await resizeImage(f, 1000, 0.6)); el.querySelector('#tr-pn').textContent = LL('Photo ready', 'Andam na ang litrato'); } catch { photo = null; er.textContent = LL('That picture could not be read.', 'Dili mabasa kana nga litrato.'); } };
      el.querySelector('#tr-go').onclick = async e => {
        const body = el.querySelector('#tr-b').value, bad = checkReply(body, !!photo); if (bad) { er.textContent = bad; return; }
        e.target.disabled = true; er.textContent = '';
        try { const { error } = await sb.rpc('v2_ticket_reply', { p_id: id, p_body: body.trim(), p_image: photo, p_token: tok() }); if (error) throw error; close(); toast(LL('Reply sent', 'Napadala na ang tubag')); await load(); }
        catch (x) { e.target.disabled = false; er.textContent = x.message; }
      };
    });
  }
  const ticketList = () => {
    const list = data.tix || [], c = studentCounts(list);
    return `<h3 style="margin:16px 2px 8px">${LL('My help tickets', 'Akong mga help ticket')}${c.needsYou ? ` <span class="tag warn">${c.needsYou} ${LL('need your reply', 'kinahanglan imong tubag')}</span>` : ''}</h3>
      <div class="card">${list.length ? list.map(r => `<button class="row" data-tk="${esc(r.id)}" style="width:100%;text-align:left;background:none;border:0;border-bottom:1px solid var(--line);cursor:pointer;display:flex;justify-content:space-between;gap:8px;align-items:center;font:inherit;color:inherit"><div class="m"><b>${esc(r.subject)}</b><small>${esc(r.ticket_no || '')} · ${esc(tkCat(r.category, lang()))} · ${fmtDate(r.updated_at || r.created_at)}</small></div><span class="tag ${statusTone(r.status)}">${esc(studentStatusLabel(r.status, lang()))}</span></button>`).join('') : `<p class="empty">${LL('No tickets yet. Use “Ask for help” if something is wrong.', 'Wala pay ticket. Gamita ang “Ask for help” kung naay problema.')}</p>`}</div>`;
  };
  /* FAQ: questions the SAILS Secretary keeps up to date; tap one to open its answer */
  function faqView() {
    const items = data.faq || [];
    if (!items.length) return `<div class="card"><p class="empty">${t('faqEmpty')}</p></div>`;
    const topics = [...new Set(items.map(x => x.topic || ''))];
    return `<p class="muted" style="margin:0 2px 8px">${t('faqNote')}</p>${topics.map(tp => `${tp ? `<p class="muted" style="margin:10px 4px 4px;font-weight:600">${esc(tp)}</p>` : ''}<div class="card">${items.filter(x => (x.topic || '') === tp).map(x => `<details class="faqi" style="padding:12px 14px;border-bottom:1px solid var(--line)"><summary style="cursor:pointer;font-weight:600">${esc(x.question)}</summary><p style="margin:8px 0 0;white-space:pre-wrap">${esc(x.answer)}</p></details>`).join('')}</div>`).join('')}`;
  }
  function archiveView() {
    const dl = data.docs || [], cnt = k => dl.filter(x => x.kind === k).length, mine = data.mine || [], ask = canAsk();
    const row = ([name, kind], i) => { const n = kind ? cnt(kind) : 0;
      return `<div class="row"><div class="m"><b>${t('cat' + i)}</b><small>${n ? `${n} ${t('posted')}` : t('askSecretary')}</small></div>
        <div style="display:flex;gap:6px">${n ? `<button class="btn ghost sm" data-t="docs">${t('read')}</button>` : ''}${ask ? `<button class="btn ghost sm" data-rq="${esc(name)}">${t('request')}</button>` : ''}</div></div>`; };
    const st = { open: ['warn', t('reqOpen')], granted: ['ok', t('reqGranted')], declined: ['bad', t('reqDeclined')] };
    return `<p class="muted" style="margin:0 2px 8px">${t('archiveNote')}</p>
      <div class="card">${CATS.map(row).join('')}</div>
      ${ask ? `<button class="btn gold" id="rq-new" style="width:100%;margin:10px 0 6px">${t('askRecord')}</button><button class="btn ghost" id="rq-fund" style="width:100%;margin:0 0 6px">${LL('Request fund transparency', 'Mangayo og pondo transparency')}</button><button class="btn ghost" id="rq-rcpt" style="width:100%;margin:0 0 6px">${t('askReceipt')}</button><button class="btn ghost" id="tk-new" style="width:100%;margin:0 0 10px">🎫 ${LL('Ask for help', 'Mangayo og tabang')}</button>` : `<p class="muted" style="margin:10px 2px">${t('signInToAsk')}</p>`}
      ${ask ? ticketList() : ''}
      ${(data.fund || []).length ? `<h3 style="margin:16px 2px 8px">${LL('My fund transparency requests', 'Akong mga hangyo sa pondo')}</h3><div class="card">${data.fund.map(r => { const done = ['granted', 'declined'].includes(r.status), tg = done ? [r.status === 'granted' ? 'ok' : 'bad', r.status === 'granted' ? t('reqGranted') : t('reqDeclined')] : ['warn', r.status === 'review' ? LL('with the Auditor', 'gi-verify sa Auditor') : t('reqOpen')];
        return `<div class="row" style="display:block"><div style="display:flex;justify-content:space-between;gap:8px"><div class="m"><b>${esc(r.title)}</b><small>${fmtDate(r.created_at)}</small></div><span class="tag ${tg[0]}">${tg[1]}</span></div>${done && r.answer_note ? `<p style="margin:6px 0 0;white-space:pre-wrap">${esc(r.answer_note)}</p><small class="muted">${LL('Answered by', 'Gitubag ni')} ${esc(r.answered_by_name || '')} · ${LL('verified by', 'gi-verify ni')} ${esc(r.audited_by_name || '')}<br>${LL('Witnessed by', 'Mga saksi')}: ${[r.sec_witness_name && `${esc(r.sec_witness_name)} (Secretary)`, r.vpi_witness_name && `${esc(r.vpi_witness_name)} (VP Internal)`].filter(Boolean).join(', ') || LL('waiting for witnesses', 'naghulat og saksi')}</small>` : ''}</div>`; }).join('')}</div>` : ''}
      ${mine.length ? `<h3 style="margin:16px 2px 8px">${t('myRequests')}</h3><div class="card">${mine.map(r => `<div class="row" style="display:block"><div style="display:flex;justify-content:space-between;gap:8px"><div class="m"><b>${esc(r.title)}</b><small>${fmtDate(r.created_at)}${r.status === 'open' ? ` · ${age(r.created_at)} ${t('daysAgo')}` : ''}</small></div><span class="tag ${st[r.status][0]}">${st[r.status][1]}</span></div>${r.answer_note ? `<p style="margin:6px 0 0">${esc(r.answer_note)}</p>` : ''}</div>`).join('')}</div>` : ''}`;
  }
  function privacyView() {
    const blk = (h, p) => `<div class="card pad" style="margin-bottom:10px"><h3 style="margin:0 0 6px">${t(h)}</h3><p style="margin:0">${t(p)}</p></div>`;
    return `${blk('prvUseH', 'prvUse')}${blk('prvSeeH', 'prvSee')}${blk('prvKeepH', 'prvKeep')}${blk('prvNoH', 'prvNo')}${blk('prvOfficialH', 'prvOfficial')}
      ${canAsk() ? `<button class="btn ghost" id="rq-fix" style="width:100%">${t('prvFix')}</button>` : ''}`;
  }

  const alertBar = () => {
    const box = (txt, btn) => `<div class="alertbar"><span>🔔 ${txt}</span>${btn}</div>`;
    if (pstate === 'off') return box(t('alertOff'), `<button class="btn gold sm" id="pon">${t('turnOn')}</button>`);
    if (pstate === 'on') return box(t('alertOn'), `<button class="btn ghost sm" id="poff">${t('turnOff')}</button>`);
    if (pstate === 'ios-install') return box(t('alertIos'), '');
    if (pstate === 'denied') return box(t('alertDenied'), '');
    return '';
  };
  const seenKey = 'alpha-seen-ann';
  function announceNew(list) {
    try {
      const seen = JSON.parse(localStorage.getItem(seenKey) || 'null'), ids = list.map(a => a.id);
      if (seen) list.filter(a => !seen.includes(a.id)).forEach(a => toast('📣 ' + a.title));
      localStorage.setItem(seenKey, JSON.stringify(ids));
    } catch { /* storage unavailable */ }
  }
  const fundCards = () => {
    const rows = data.tre?.funds || [], by = Object.fromEntries(rows.map(r => [r.fund, r]));
    const list = [...FUNDS.map(f => ({ k: f.k, label: f.label })), ...(by.none && (+by.none.collected || +by.none.spent) ? [{ k: 'none', label: 'Unassigned' }] : [])];
    return `<div class="funds">${list.map(f => { const r = by[f.k] || {}, c = +r.collected || 0, s = +r.spent || 0; return `<div class="fund f-${f.k}"><b>${esc(f.label)}</b><div class="rem">${peso(c - s)}</div><small>${peso(c)} collected · ${peso(s)} spent</small></div>`; }).join('')}</div>`;
  };
  const fundChips = () => {
    const rows = data.tre?.funds || [], by = Object.fromEntries(rows.map(r => [r.fund, r]));
    const list = [...FUNDS, ...(by.none && (+by.none.collected || +by.none.spent) ? [{ k: 'none', label: 'Unassigned' }] : [])];
    return `<div class="fchips">${list.map(f => { const r = by[f.k] || {}; return `<span class="fchip f-${f.k}"><i></i>${esc(f.label)} <b>${peso((+r.collected || 0) - (+r.spent || 0))}</b></span>`; }).join('')}</div>`;
  };

  /* ---- Home: slim brand card, my standing, next activity, quick tiles (replaces the balance hero) ---- */
  const LL = (en, ceb) => getLang() === 'ceb' ? ceb : en;
  const cachedMe = () => { try { const c = JSON.parse(localStorage.getItem('alpha-me-cache') || 'null'); return c && c.token === tok() ? c.data : null; } catch { return null; } };
  const greet = () => { const h = +new Date().toLocaleString('en-GB', { hour: 'numeric', hour12: false, timeZone: 'Asia/Manila' }) % 24; return h < 12 ? LL('Good morning', 'Maayong buntag') : h < 18 ? LL('Good afternoon', 'Maayong hapon') : LL('Good evening', 'Maayong gabii'); };
  function standingHTML(d) {
    if (!d) return `<div class="hm-card hm-guest"><b>${LL('Sign in to see your standing', 'Mag-sign in aron makita ang imong kahimtang')}</b><span>${LL('Use your Student ID to view dues, QR and statements.', 'Gamita ang imong Student ID aron makita ang utang, QR ug statement.')}</span><button class="btn gold sm" data-go="me">${LL('Sign in', 'Mag-sign in')}</button></div>`;
    const live = (d.balances || []).filter(b => !b.waived), due = live.reduce((x, b) => x + +b.due, 0), paid = live.reduce((x, b) => x + +b.paid, 0), owed = live.reduce((x, b) => x + +b.owed, 0);
    const pct = due ? Math.min(100, Math.round(paid / due * 100)) : 100, tag = owed <= 0 ? LL('All clear', 'Tarong na') : pct >= 70 ? LL('Almost done', 'Hapit na') : LL('Payment due', 'Naay utang');
    return `<div class="hm-card"><small>${LL('My standing', 'Akong kahimtang')}</small><div class="hm-st"><div class="hm-big">${owed > 0 ? peso(owed) : '✓'} <span>${owed > 0 ? LL('still due', 'nahabilin') : LL('nothing due', 'walay utang')}</span></div><span class="hm-pill ${owed > 0 ? '' : 'ok'}">${tag}</span></div>
      <div class="hm-bar" role="img" aria-label="${pct}%"><i style="width:${pct}%"></i></div><div class="hm-meta"><span>${LL('Paid', 'Bayad')} ${peso(paid)} ${LL('of', 'sa')} ${peso(due)}</span><span>${pct}%</span></div>
      <button class="btn gold" id="hm-stmt" style="width:100%;margin-top:12px">${LL('My statement', 'Akong statement')}</button></div>`;
  }
  function nextHTML() {
    const today = todayYMD(), nx = (data.coa || []).filter(i => i.status === 'approved' && (i.ends_on || i.starts_on) >= today).sort((x, y) => x.starts_on < y.starts_on ? -1 : 1)[0];
    if (!nx) return '';
    const [y, mo, dd] = nx.starts_on.split('-').map(Number), diff = Math.round((Date.UTC(y, mo - 1, dd) - Date.parse(today + 'T00:00:00Z')) / 864e5);
    const when = nx.starts_on <= today ? LL('Today', 'Karon') : diff === 1 ? LL('Tomorrow', 'Ugma') : LL(`in ${diff} days`, `sa ${diff} ka adlaw`), mon = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'][mo - 1];
    return `<button type="button" class="hm-next" data-go="bulletin"><span class="hm-dt"><b>${nx.starts_on <= today ? new Date().getDate() : dd}</b><small>${mon}</small></span><span class="hm-nt"><b>${esc(nx.title)}</b><small>${esc([nx.time_note, nx.venue].filter(Boolean).join(' · ') || catLabel(nx.category))}</small></span><em>${when}</em></button>`;
  }
  function homeHTML() {
    const me = cachedMe(), first = me?.name ? String(me.name).trim().split(/\s+/)[0] : '';
    return `<div class="hm"><div class="hm-hd" style="background-image:linear-gradient(180deg,rgba(8,48,28,.55),rgba(8,48,28,.9)),url(assets/ship-bg.png)"><div class="hm-row"><span class="hm-cr"><img src="assets/wolf-crest.png" alt="SAILS crest"></span><div><b>SAILS ’28</b><small>PIT-COMED · BATCH 28</small></div></div>
      <div class="hm-gr">${first ? `${greet()}, ${esc(first)}` : LL('Welcome to SAILS ’28', 'Maayong pag-abot sa SAILS ’28')}</div><div class="hm-mo">${LL('Unity and strength towards a common goal', 'Panag-uban ug kusog padulong sa komon nga tumong')}</div></div>
      <div id="hm-standing">${standingHTML(me)}</div>${nextHTML()}
      <div class="hm-g"><button type="button" class="hm-q hl" id="hm-req"><i>📄</i><span>${LL('Request fund records', 'Pangayo og rekord sa pondo')}<small>${LL('Fund transparency', 'Transparency sa pondo')}</small></span></button>
        <button type="button" class="hm-q" data-go="me"><i>🪪</i><span>${LL('My status', 'Akong status')}</span></button>
        <button type="button" class="hm-q" data-go="docs"><i>🗂️</i><span>${t('pubDocs')}</span></button>
        <button type="button" class="hm-q" data-go="bulletin"><i>📅</i><span>${t('bulletin')}</span></button></div></div>`;
  }
  async function refreshStanding() {
    const tk = tok(); if (!tk) return;
    try { const { data: d, error } = await sb.rpc('v2_self_check', { p_token: tk }); if (error || !d) return; const box = m.querySelector('#hm-standing'); if (box && tab === shownTab) { box.innerHTML = standingHTML(d); wireHome(); } } catch { /* offline: the cached card stays */ }
  }
  let shownTab = '';
  function wireHome() {
    m.querySelectorAll('.hm [data-go]').forEach(b => b.onclick = () => { tab = b.dataset.go; lastIn[groupOf(tab)[0]] = tab; paint(); window.scrollTo({ top: 0 }); });
    m.querySelector('#hm-req')?.addEventListener('click', () => { if (!canAsk()) { tab = 'me'; paint(); return; } askFund(); });
    m.querySelector('#hm-stmt')?.addEventListener('click', () => { const tk = tok(); if (tk) statement(tk); });
  }

  /* ---- Navigation: five bottom buttons; Records, Class and More open a small switcher for their pages ---- */
  const GROUPS = [['home', LL('Home', 'Panid'), ['home'], '<path d="M3 11.5 12 4l9 7.5M5.5 10v9.5h13V10M10 19.5v-5h4v5"/>'],
    ['records', LL('Records', 'Rekord'), ['archive', 'docs'], '<path d="M7 3h8l4 4v14H7zM15 3v4h4M10 12h6M10 16h6"/>'],
    ['class', LL('SAILS', 'SAILS'), ['officers', 'learn', 'bulletin'], '<circle cx="9" cy="8" r="3"/><path d="M3 20c0-3.3 2.7-6 6-6s6 2.7 6 6M16 5.2a3 3 0 0 1 0 5.6M18 14.3c1.8.7 3 2.4 3 4.7"/>'],
    ['me', t('me'), ['me'], '<rect x="3" y="5" width="18" height="14" rx="2.5"/><circle cx="9" cy="11" r="2"/><path d="M6 16c.5-1.6 1.7-2.4 3-2.4s2.5.8 3 2.4M15 10h3M15 14h3"/>'],
    ['more', LL('More', 'Dugang'), ['faq', 'privacy'], '<circle cx="5.5" cy="12" r="1.4"/><circle cx="12" cy="12" r="1.4"/><circle cx="18.5" cy="12" r="1.4"/>']];
  const TABLABEL = { archive: t('archive'), docs: t('pubDocs'), officers: t('officers'), learn: t('learn'), bulletin: t('bulletin'), faq: t('faq'), privacy: t('privacy'), me: t('me') };
  const shown = g => g[2].filter(k => !(auth.kind === 'guest' && GUEST_HIDE.includes(k)));
  const groupOf = k => GROUPS.find(g => g[2].includes(k)) || GROUPS[0];
  const lastIn = {};
  function subNav() {
    const g = groupOf(tab), ks = shown(g); if (ks.length < 2) return '';
    return `<div class="seg" role="tablist">${ks.map(k => `<button role="tab" data-t="${k}" class="${tab === k ? 'on' : ''}" aria-selected="${tab === k}">${TABLABEL[k]}</button>`).join('')}</div>`;
  }
  function bottomNav() {
    const cur = groupOf(tab)[0];
    return `<nav class="bnav" aria-label="Main">${GROUPS.filter(g => shown(g).length).map(g => `<button type="button" data-g="${g[0]}" class="${cur === g[0] ? 'on' : ''}"${cur === g[0] ? ' aria-current="page"' : ''}><svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${g[3]}</svg><span>${g[1]}</span></button>`).join('')}</nav>`;
  }
  function paint() {
    const { off: officers, tre } = data;
    const cur = tre.open ? (tre.entries || []).filter(e => e.period_id === tre.open.id) : [];
    const views = {
      home: () => '',
      archive: () => archiveView(),
      faq: () => faqView(),
      privacy: () => privacyView(),
      officers: () => `<div class="officers">${officers.map((o, i) => `<button class="ocard" data-o="${i}" aria-label="View ${esc(o.name)}’s profile"><div class="ph">${o.photo ? `<img src="${o.photo}" alt="${esc(o.name)}" style="object-position:${o.x}% ${o.y}%">` : esc(initials(o.name))}</div><div class="tx"><b>${esc(o.name)}</b><small>${esc(o.position)}</small></div></button>`).join('')}</div><p class="muted" style="text-align:center;font-size:.85rem">Tap an officer to see their leadership profile.</p>`,
      me: () => '',
      learn: () => '',
      docs: () => { const all = data.docs || [], dl = filterDocs(all, { q: dq, kind: dkind, year: dyear }), open = pdOpen, kinds = [...new Set(all.map(x => x.kind))].filter(k => KIND_LABEL[k]);
        return `<p class="muted" style="margin:0 2px 8px">${t('pubDocsNote')}</p>${all.length > 4 ? `<div class="card pad ar-filters"><label for="dq-q" class="sr-only">${LL('Search', 'Pangita')}</label><input id="dq-q" type="search" value="${esc(dq)}" placeholder="${esc(LL('Search title, reference or text', 'Pangita sa titulo, reference o sulod'))}" autocomplete="off"><div class="ar-row"><select id="dq-k" aria-label="${esc(LL('Kind', 'Matang'))}"><option value="all">${LL('All kinds', 'Tanang matang')}</option>${kinds.map(k => `<option value="${k}"${dkind === k ? ' selected' : ''}>${esc(KIND_LABEL[k])}</option>`).join('')}</select><select id="dq-y" aria-label="${esc(LL('Year', 'Tuig'))}"><option value="all">${LL('Any year', 'Bisan unsang tuig')}</option>${docYears(all).map(y => `<option value="${y}"${dyear === y ? ' selected' : ''}>${y}</option>`).join('')}</select></div></div>` : ''}<div class="card">${dl.map(x => `<div class="row" data-dc="${x.id}" style="cursor:pointer;display:block"><div style="display:flex;justify-content:space-between;gap:8px"><div class="m"><b>${esc(x.title)}</b><small>${esc([x.ref_no, fmtDate(x.on_date)].filter(Boolean).join(' · '))}</small></div><span class="muted">${open === x.id ? '▾' : '›'}</span></div>
          ${open === x.id ? `<div style="margin-top:8px;white-space:pre-wrap">${esc(x.body || '')}</div>${x.link ? `<p style="margin:8px 0 0"><a href="${esc(x.link)}" target="_blank" rel="noopener noreferrer">${t('pubDocsOpen')}</a></p>` : ''}` : ''}</div>`).join('') || `<div class="empty"><b>${all.length ? LL('No document matches your search.', 'Walay dokumento nga motakdo sa imong gipangita.') : t('pubDocsNone')}</b></div>`}</div>`; },
      bulletin: () => `${calendarHTML(data.coa || [], cal)}<p style="margin:10px 2px"><a href="https://www.facebook.com/profile.php?id=61593577524416" target="_blank" rel="noopener">${t('fbLink')}</a></p>`,
    };
    m.innerHTML = `${tab === 'home' && (data.ann || []).length ? `<div class="notices">${data.ann.map(a => `<div class="notice ${a.pinned ? 'pin' : ''}"><b>${a.pinned ? '📌 ' : '📣 '}${esc(a.title)}</b>${a.body ? `<p>${esc(a.body)}</p>` : ''}</div>`).join('')}</div>` : ''}${tab === 'home' ? alertBar() + homeHTML() : ''}
      ${subNav()}<section id="sec">${tab === 'learn' || tab === 'me' || tab === 'home' ? '' : views[tab]()}</section>${bottomNav()}`;
    wireHome(); shownTab = tab; if (tok()) refreshStanding();
    if (tab === 'learn') import('./learn.js').then(l => { if (tab === 'learn' && m.querySelector('#sec')) l.renderLearn(m.querySelector('#sec')); });
    if (tab === 'me') renderMe(m.querySelector('#sec'));
    m.querySelector('#pon')?.addEventListener('click', async e => { e.target.disabled = true; try { await enablePush(); toast('Alerts are on'); } catch (x) { toast(x.message, true); } pstate = await pushState(); paint(); });
    m.querySelector('#poff')?.addEventListener('click', async () => { try { await disablePush(); } catch { /* ignore */ } pstate = await pushState(); paint(); });
    if (tab === 'bulletin') wireCalendar(m.querySelector('#sec'), cal, paint);
    m.querySelectorAll('[data-t]').forEach(b => b.onclick = () => { tab = b.dataset.t; lastIn[groupOf(tab)[0]] = tab; paint(); window.scrollTo({ top: 0 }); });
    m.querySelectorAll('.bnav [data-g]').forEach(b => b.onclick = () => { const g = GROUPS.find(x => x[0] === b.dataset.g); tab = lastIn[g[0]] && shown(g).includes(lastIn[g[0]]) ? lastIn[g[0]] : shown(g)[0]; paint(); window.scrollTo({ top: 0 }); });
    const dqi = m.querySelector('#dq-q'); if (dqi) dqi.oninput = () => { dq = dqi.value; const pos = dqi.selectionStart; paint(); const n = document.querySelector('#dq-q'); if (n) { n.focus(); n.setSelectionRange(pos, pos); } };
    m.querySelector('#dq-k')?.addEventListener('change', e => { dkind = e.target.value; paint(); });
    m.querySelector('#dq-y')?.addEventListener('change', e => { dyear = e.target.value; paint(); });
    m.querySelectorAll('[data-dc]').forEach(b => b.onclick = e => { if (e.target.closest('a')) return; pdOpen = pdOpen === b.dataset.dc ? null : b.dataset.dc; paint(); });
    m.querySelectorAll('[data-rq]').forEach(b => b.onclick = () => askRecord(b.dataset.rq));
    m.querySelector('#rq-new')?.addEventListener('click', () => askRecord());
    m.querySelector('#rq-fund')?.addEventListener('click', () => askFund());
    m.querySelector('#rq-rcpt')?.addEventListener('click', () => askRecord('', 'Receipt for the ₱… I paid on …', 'treasurer'));
    m.querySelector('#rq-fix')?.addEventListener('click', () => askRecord(t('prvFixTitle')));
    m.querySelector('#tk-new')?.addEventListener('click', () => askHelp());
    m.querySelectorAll('[data-tk]').forEach(b => b.onclick = () => ticketThread(b.dataset.tk));
    m.querySelectorAll('[data-o]').forEach(b => b.onclick = () => showOfficerProfile(officers[+b.dataset.o]));
  }
  async function load() {
    try {
      const opt = p => db(p).catch(() => []);
      const [o, tr, ann, docs0, mine, faq, coa, fund, arch, tix] = await Promise.all([db(sb.rpc('v2_public_sails_officers')).catch(() => db(sb.rpc('v2_public_officers'))), db(sb.rpc('v2_public_treasury')), opt(sb.rpc('v2_public_announcements')), opt(sb.rpc('v2_public_documents')), opt(sb.rpc('v2_my_record_requests', { p_token: tok() })), opt(sb.rpc('v2_public_faq')), opt(sb.rpc('v2_public_coa')), opt(sb.rpc('v2_my_fund_requests', { p_token: tok() })), opt(sb.rpc('v2_public_archive')), opt(sb.rpc('v2_my_tickets', { p_token: tok() }))]);
      const docs = [...(Array.isArray(arch) ? arch : []), ...(Array.isArray(docs0) ? docs0 : [])].sort((a, b) => String(b.published_at || '').localeCompare(String(a.published_at || '')));   // docs stay empty until the v30 SQL is run
      const first = !data; data = { off: o, tre: tr, ann, docs, mine: Array.isArray(mine) ? mine : [], faq: Array.isArray(faq) ? faq : [], coa: Array.isArray(coa) ? coa : [], fund: Array.isArray(fund) ? fund : [], tix: Array.isArray(tix) ? tix : [] }; announceNew(ann); if (first) pstate = await pushState(); if (first || (tab !== 'learn' && tab !== 'me')) paint();
    } catch (e) {
      if (!data) {   // no connection: still show the student's own saved status, if this phone has one
        m.innerHTML = `<div class="card pad"><b>Couldn't load the class page.</b><p class="muted">${esc(e.message)}</p><button class="btn" onclick="location.reload()">Try again</button></div><div id="offme"></div>`;
        let saved = ''; try { saved = localStorage.getItem(ME) || ''; } catch { /* ignore */ }
        if (saved) renderMe(m.querySelector('#offme'));
      }
    }
  }
  await load();
  const iv = setInterval(load, 60000);
  return () => { off(); clearInterval(iv); };
}

/* The lock: shown instead of the class page when "Require sign-in" is on and the visitor is not signed in. */
function lockScreen(root, mode) {
  let known = ''; try { known = localStorage.getItem('alpha-sid') || ''; } catch { /* ignore */ }
  const again = m => lockScreen(root, m);
  if (!mode && gateWanted()) return renderGateway(root, () => lockScreen(root));   // the gateway comes first, before the welcome slides and the sign-in
  if (!mode && !rulesAccepted() && !known) return renderWelcome(root, again, { guest: true });   // first visit: welcome and rules before sign-in
  root.innerHTML = `<div class="top"><span class="crest-ring"><img src="assets/wolf-crest.png" alt=""></span><div class="t"><b>SAILS ’28</b><small>${t('lockSub')}</small></div>
    <button class="btn ghost sm" id="txt" aria-label="Display" title="Display">Aa</button><button class="btn ghost sm" id="lang" aria-label="Language">${getLang() === 'ceb' ? 'EN' : 'CEB'}</button></div>
    <main id="m" style="padding-bottom:40px;max-width:480px;margin:0 auto"></main>`;
  root.querySelector('#lang').onclick = () => { setLang(getLang() === 'ceb' ? 'en' : 'ceb'); lockScreen(root, mode); };
  root.querySelector('#txt').onclick = () => { const n = getTheme() === 'dark' ? 'light' : 'dark'; setTheme(n); };
  root.querySelector('#m').insertAdjacentHTML('afterend', `<p class="muted" style="text-align:center;margin:0 0 24px"><a href="#/about">${getLang() === 'ceb' ? 'Bahin sa SAILS ’28' : 'About SAILS ’28'}</a></p>`);
    renderMe(root.querySelector('#m'), { lock: true, first: mode === 'first', onNeedRules: () => renderWelcome(root, again, { guest: true }), onSignedIn: () => renderPublic(root) });
  return () => {};
}
