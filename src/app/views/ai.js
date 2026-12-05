import { sb, esc, toast, SB_URL, SB_KEY } from '../core.js';
import { mdToHtml } from '../md.js';

/* SAILS AI: a role-aware assistant for officers. READ and PREPARE only: it explains, summarises and drafts, and never saves anything.
   The role and the allowed modes come from the server (supabase/functions/sails-ai), never from this page.
   Chats are kept on this device only, per signed-in user, and can be deleted here. */
const MAXCHATS = 30, MAXMSG = 40;
const SUGGEST = {
  executive: ['Prepare a one-page brief for tomorrow’s officers’ meeting', 'Turn these notes into a task list with owners: …', 'Write a neutral summary of the pros and cons of …'],
  treasury: ['Explain the public treasury totals in plain words', 'Which funds spent more than they collected?', 'What should I ask the Treasurer to check before closing the period?'],
  secretary: ['Draft minutes from these notes: …', 'Write a meeting agenda for …', 'List my records that are still drafts'],
  records: ['Which of my records are waiting for approval?', 'Show my resolutions this year in a table', 'Which letters still need a reply?'],
  policy: ['How do students get access to the app?', 'Who approves a fund request?', 'What is official guidance and what is only a suggestion about …?'],
  study: ['Make a 5-question quiz on COLREGs Rule 5', 'Explain dead reckoning simply', 'Give me a one-page reviewer on …'],
};
const SRC = { records: 'your permitted records', public: 'public facts', guide: 'the SAILS guide', model: 'general knowledge' };
const ERR = { signin: 'Please sign in again.', role: 'Your role does not have SAILS AI yet.', mode: 'That mode is not available for your role.', daily: 'You used all your SAILS AI questions for today. Try again tomorrow.', full: 'SAILS AI reached its limit for today for everyone.', busy: 'Too many requests. Wait a moment and retry.', upstream: 'The AI service did not answer. Please retry.', not_configured: 'SAILS AI is not set up yet. The SAILS President must add the AI key.', bad: 'That question could not be read. Try rewording it.' };

export async function mountAI(el, ctx) {
  const { data: ses } = await sb.auth.getSession();
  const uid = ses?.session?.user?.id || 'anon', SK = 'sails-ai-v1:' + uid;
  const load = () => { try { const v = JSON.parse(localStorage.getItem(SK) || '[]'); return Array.isArray(v) ? v : []; } catch { return []; } };
  const save = () => { try { localStorage.setItem(SK, JSON.stringify(chats.slice(0, MAXCHATS))); } catch { /* storage full or blocked: chats just stay in this tab */ } };
  let chats = load(), cur = null, mode = null, modes = [], left = null, busy = false;

  const call = async body => {
    const { data } = await sb.auth.getSession();
    const r = await fetch(`${SB_URL}/functions/v1/sails-ai`, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: SB_KEY, Authorization: `Bearer ${data.session?.access_token || ''}` }, body: JSON.stringify(body) });
    const d = await r.json().catch(() => ({}));
    if (!r.ok) { const e = new Error(ERR[d.error] || 'Something went wrong. Please retry.'); e.code = d.error; throw e; }
    return d;
  };

  el.innerHTML = `<div class="ai">
    <div class="ai-top"><div><h2 style="margin:0">SAILS AI</h2><small class="muted">Explains, summarises and drafts. It never saves or changes anything.</small></div>
      <div class="ai-act"><button class="btn ghost sm" id="hist" aria-expanded="false" aria-controls="aihist">History</button><button class="btn gold sm" id="new">New chat</button></div></div>
    <div id="aihist" class="ai-hist" hidden></div>
    <div class="ai-modes" role="tablist" aria-label="Assistant mode" id="modes"></div>
    <p class="ai-active muted" id="act" aria-live="polite"></p>
    <div class="ai-log" id="log" role="log" aria-live="polite" aria-label="Conversation"></div>
    <form class="ai-f" id="f"><label class="sr" for="q">Ask SAILS AI</label><textarea id="q" rows="2" maxlength="2000" placeholder="Ask or paste your notes…"></textarea><button class="btn gold" id="go" type="submit">Ask</button></form>
    <p class="muted ai-note" id="note">Chats stay on this device. Do not type PINs or Student IDs. Check every answer before you use it.</p></div>`;
  const $ = s => el.querySelector(s), log = $('#log'), q = $('#q');

  const title = c => c.title || 'New chat';
  const cur$ = () => chats.find(c => c.id === cur);
  function renderModes() {
    $('#modes').innerHTML = modes.map(m => `<button type="button" role="tab" class="btn ${m.id === mode ? 'gold' : 'ghost'} sm" aria-selected="${m.id === mode}" data-m="${m.id}">${esc(m.label)}</button>`).join('');
    $('#modes').querySelectorAll('[data-m]').forEach(b => b.onclick = () => { mode = b.dataset.m; const c = cur$(); if (c && !c.msgs.length) c.mode = mode; renderModes(); renderLog(); });
    const m = modes.find(x => x.id === mode); $('#act').textContent = m ? `Active mode: ${m.label}${left != null ? ` · ${left} questions left today` : ''}` : '';
  }
  function msgHtml(m, i, c) {
    if (m.r === 'm') return `<div class="ai-m me"><div class="ai-b">${esc(m.t).replace(/\n/g, '<br>')}</div></div>`;
    const src = (m.src || []).map(s => `<span class="ai-chip">${esc(s.k === 'records' && s.n ? `${SRC.records} (${s.n})` : SRC[s.k] || s.k)}</span>`).join('');
    return `<div class="ai-m bot"><div class="ai-b">${mdToHtml(m.t)}</div><div class="ai-meta"><span class="muted">${esc(m.modeLabel || '')} · based on:</span> ${src}<button type="button" class="ai-link" data-copy="${i}">Copy</button>${m.err ? '' : ''}</div></div>`;
  }
  function renderLog() {
    const c = cur$();
    if (!c || !c.msgs.length) {
      log.innerHTML = `<div class="ai-empty"><b>What would you like help with?</b><p class="muted">Pick a mode above, then try one of these:</p>${(SUGGEST[mode] || []).map(s => `<button type="button" class="ai-sug" data-s="${esc(s)}">${esc(s)}</button>`).join('')}</div>`;
      log.querySelectorAll('[data-s]').forEach(b => b.onclick = () => { q.value = b.dataset.s; q.focus(); });
      return;
    }
    log.innerHTML = c.msgs.map((m, i) => msgHtml(m, i, c)).join('') + (busy ? '<div class="ai-m bot"><div class="ai-b muted" aria-label="Thinking">Thinking…</div></div>' : '') + (c.error ? `<div class="ai-err" role="alert">${esc(c.error)} <button type="button" class="btn ghost sm" id="retry">Retry</button></div>` : '');
    log.querySelectorAll('[data-copy]').forEach(b => b.onclick = () => { const m = c.msgs[+b.dataset.copy]; try { navigator.clipboard.writeText(m.t).then(() => { b.textContent = 'Copied'; }, () => { b.textContent = 'Select and copy'; }); } catch { b.textContent = 'Select and copy'; } });
    $('#retry')?.addEventListener('click', () => ask(c.msgs[c.msgs.length - 1]?.r === 'm' ? c.msgs[c.msgs.length - 1].t : '', true));
    log.scrollTop = log.scrollHeight;
  }
  function renderHist() {
    const h = $('#aihist');
    h.innerHTML = chats.length ? `<ul>${chats.map(c => `<li><button type="button" class="ai-hi${c.id === cur ? ' on' : ''}" data-o="${c.id}">${esc(title(c))}<small>${esc((modes.find(m => m.id === c.mode) || {}).label || '')}</small></button><button type="button" class="ai-del" data-d="${c.id}" aria-label="Delete chat ${esc(title(c))}">✕</button></li>`).join('')}</ul><button type="button" class="btn ghost sm" id="clr">Delete all chats on this device</button>` : '<p class="muted">No saved chats yet.</p>';
    h.querySelectorAll('[data-o]').forEach(b => b.onclick = () => { open(b.dataset.o); h.hidden = true; $('#hist').setAttribute('aria-expanded', 'false'); });
    h.querySelectorAll('[data-d]').forEach(b => b.onclick = () => { chats = chats.filter(c => c.id !== b.dataset.d); save(); if (cur === b.dataset.d) fresh(); renderHist(); });
    h.querySelector('#clr')?.addEventListener('click', () => { chats = []; save(); fresh(); renderHist(); toast('Chats deleted'); });
  }
  function open(id) { const c = chats.find(x => x.id === id); if (!c) return; cur = id; if (modes.some(m => m.id === c.mode)) mode = c.mode; renderModes(); renderLog(); }
  function fresh() { cur = null; renderModes(); renderLog(); q.focus(); }

  async function ask(text, retry = false) {
    text = String(text || '').trim(); if (!text || busy || !mode) return;
    let c = cur$();
    if (!c) { c = { id: 'c' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6), title: '', mode, msgs: [], at: Date.now() }; chats.unshift(c); cur = c.id; }
    c.mode = mode; c.error = '';
    if (!retry) { c.msgs.push({ r: 'm', t: text }); if (!c.title) c.title = text.slice(0, 48); q.value = ''; }
    busy = true; $('#go').disabled = true; renderLog();
    try {
      const guide = ['policy', 'executive'].includes(mode) ? (await import('../helpdesk.js')).guideFor('officer') : undefined;
      const hist = c.msgs.slice(0, -1).slice(-8).map(m => ({ r: m.r, t: m.t.slice(0, 800) }));
      const d = await call({ q: text, mode, hist, guide });
      left = d.left ?? left;
      c.msgs.push({ r: 'b', t: d.text, src: d.sources || [], modeLabel: (modes.find(m => m.id === mode) || {}).label });
      if (c.msgs.length > MAXMSG) c.msgs = c.msgs.slice(-MAXMSG);
    } catch (e) { c.error = e.message || 'Something went wrong. Please retry.'; if (e.code === 'daily' || e.code === 'full') left = 0; }
    busy = false; $('#go').disabled = false; c.at = Date.now(); chats = [c, ...chats.filter(x => x.id !== c.id)]; save(); renderModes(); renderLog(); renderHist();
  }

  $('#f').addEventListener('submit', e => { e.preventDefault(); ask(q.value); });
  q.addEventListener('keydown', e => { if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); ask(q.value); } });
  $('#new').onclick = fresh;
  $('#hist').onclick = e => { const h = $('#aihist'); h.hidden = !h.hidden; e.currentTarget.setAttribute('aria-expanded', String(!h.hidden)); if (!h.hidden) renderHist(); };

  try {
    const d = await call({ action: 'modes' }); modes = d.modes || []; left = d.left ?? null;
    mode = modes[0]?.id || null;
    if (!modes.length) throw new Error(ERR.role);
    renderModes(); renderLog();
  } catch (e) { $('#f').hidden = true; $('#modes').hidden = true; log.innerHTML = `<div class="ai-err" role="alert">${esc(e.message || 'SAILS AI is not available right now.')} <button type="button" class="btn ghost sm" id="again">Try again</button></div>`; $('#again').onclick = () => mountAI(el, ctx); }
  return () => { /* nothing to clean up */ };
}
