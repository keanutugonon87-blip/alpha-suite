import { sb, watch, esc, modal, skeleton } from '../core.js';
import { pageHead } from '../pagehead.js';
import { SRC, PHASE, todayManila, toItems, filterItems, agenda, groupByDate, monthGrid, monthLabel, stepMonth, relative, phase, rangeLabel, shortRange } from '../agenda.js';

/* Calendar: one place for what is happening and what is due. It shows approved activities, attendance events,
   directive deadlines and one-off duties, limited to what this officer is allowed to see. Dates are Philippine time.
   List view (Today, Upcoming, Past) or Month view; filter by type and by Today / Upcoming / Past. */
const HASH = { event: '#/staff/attendance', directive: '#/staff/directives', duty: '#/staff/home' };
const SK = 'alpha-calendar-view';
const rd = () => { try { return localStorage.getItem(SK) === 'month' ? 'month' : 'list'; } catch { return 'list'; } };
const wr = v => { try { localStorage.setItem(SK, v); } catch { /* ignore */ } };
const ok = p => Promise.resolve(p).then(r => (r && r.error ? null : r), () => null);   // a source that cannot load must not blank the page

export async function mountCalendar(el, ctx) {
  const me = ctx.profile?.user_id || ctx.user?.id || null;
  let view = rd(), src = 'all', when = 'all', q = '', hideCancelled = false, items = [], failed = 0, showPast = false, picked = null;
  let [y, m] = todayManila().split('-').map(Number);
  el.innerHTML = skeleton(5);

  async function load() {
    const [coa, ev, dir, dut] = await Promise.all([
      ok(sb.from('v2_coa').select('*').order('starts_on')),
      ok(sb.from('v2_events').select('id,title,kind,event_date,status,closed_at,finalized_at,created_by_name').order('event_date', { ascending: false }).limit(200)),
      ok(sb.from('v2_directives').select('id,title,details,assignee_id,assignee_name,issued_by,issued_by_name,due_on,priority,status').not('due_on', 'is', null)),
      ok(sb.rpc('v2_my_duties')),
    ]);
    failed = [coa, ev, dir, dut].filter(x => x === null).length;
    items = toItems({ coa: coa?.data || [], events: ev?.data || [], directives: dir?.data || [], duties: dut?.data || [], me });
  }

  const tagFor = i => i.status === 'cancelled' ? 'bad' : ['waiting', 'sent', 'open'].includes(i.status) ? 'warn' : ['approved', 'done', 'closed'].includes(i.status) ? 'ok' : '';
  const dayHead = (date, today) => {
    const lbl = new Date(date + 'T00:00:00Z').toLocaleDateString('en-PH', { weekday: 'long', month: 'long', day: 'numeric', year: 'numeric', timeZone: 'UTC' });
    return `<h4 class="cal-day${date === today ? ' now' : ''}">${esc(lbl)}${date === today ? ' <span class="tag ok">Today</span>' : ''}</h4>`;
  };
  const row = (i, today) => `<button class="row cal-row${i.status === 'cancelled' ? ' off' : ''}" data-i="${esc(i.id)}" style="width:100%;text-align:left;background:none;border:0;border-bottom:1px solid var(--line);cursor:pointer">
      <div class="m"><b>${esc(i.title)}</b><small>${esc(SRC[i.src])} · ${esc(i.kind)}${i.time ? ' · ' + esc(i.time) : ''}${i.venue ? ' · ' + esc(i.venue) : ''}${i.end && i.end > i.date ? ' · ' + esc(shortRange(i)) : ''}</small></div>
      <div style="text-align:right"><span class="tag ${tagFor(i)}">${esc(i.statusLabel)}</span><br><small class="muted">${esc(relative(i, today))}</small></div></button>`;
  const block = (title, list, today, empty, one = false) => `<h3 class="sec">${esc(title)} <small class="muted">(${list.length})</small></h3>
    ${list.length ? `<div class="card">${(one ? [{ date: today, list }] : groupByDate(list)).map(g => dayHead(g.date, today) + g.list.map(i => row(i, today)).join('')).join('')}</div>` : `<div class="card pad muted">${esc(empty)}</div>`}`;

  function listView(rows, today) {
    const g = agenda(rows, today), past = showPast ? g.past : g.past.slice(0, 5);
    return block('Today', g.today, today, 'Nothing is scheduled for today.', true) +
      block('Upcoming', g.upcoming, today, 'Nothing coming up.') +
      block('Past', past, today, 'Nothing in the past yet.') +
      (g.past.length > 5 ? `<button class="btn ghost sm" id="pastmore" style="margin-top:8px">${showPast ? 'Show fewer past items' : `Show all ${g.past.length} past items`}</button>` : '');
  }
  function monthView(rows, today) {
    const weeks = monthGrid(y, m, rows, today), dow = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    const sel = picked || (today.slice(0, 7) === `${y}-${String(m).padStart(2, '0')}` ? today : null);
    const cell = c => `<button class="cal-cell${c.inMonth ? '' : ' out'}${c.isToday ? ' today' : ''}${c.date === sel ? ' sel' : ''}" data-d="${c.date}" aria-label="${esc(c.date)}: ${c.items.length} item${c.items.length === 1 ? '' : 's'}${c.isToday ? ', today' : ''}"${c.date === sel ? ' aria-pressed="true"' : ''}>
        <span class="n">${Number(c.date.slice(8))}</span>${c.items.length ? `<span class="dots" aria-hidden="true">${c.items.slice(0, 3).map(i => `<i class="s-${i.src}"></i>`).join('')}${c.items.length > 3 ? `<b>+${c.items.length - 3}</b>` : ''}</span>` : ''}</button>`;
    const dayItems = sel ? weeks.flat().find(c => c.date === sel)?.items || [] : [];
    return `<div class="card pad"><div style="display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:8px">
        <button class="btn ghost sm" data-step="-1" aria-label="Previous month">‹</button><b>${esc(monthLabel(y, m))}</b>
        <span style="display:flex;gap:6px"><button class="btn ghost sm" data-step="0">Today</button><button class="btn ghost sm" data-step="1" aria-label="Next month">›</button></span></div>
      <div class="cal-grid" role="grid" aria-label="${esc(monthLabel(y, m))}">${dow.map(d => `<div class="cal-dow" role="columnheader">${d}</div>`).join('')}${weeks.flat().map(cell).join('')}</div>
      <p class="muted" style="margin:10px 0 0;font-size:.8rem"><i class="lg s-activity"></i> Activity <i class="lg s-event"></i> Attendance <i class="lg s-directive"></i> Directive <i class="lg s-duty"></i> Duty</p></div>
      ${sel ? `<h3 class="sec">${esc(new Date(sel + 'T00:00:00Z').toLocaleDateString('en-PH', { weekday: 'long', month: 'long', day: 'numeric', timeZone: 'UTC' }))}</h3>
      ${dayItems.length ? `<div class="card">${dayItems.map(i => row(i, today)).join('')}</div>` : '<div class="card pad muted">Nothing on this day.</div>'}` : '<p class="muted">Tap a day to see what is on it.</p>'}`;
  }

  function detail(i, today) {
    const link = HASH[i.src];
    modal(`<h3>${esc(i.title)}</h3>
      <p style="margin:0 0 8px"><span class="tag ${tagFor(i)}">${esc(i.statusLabel)}</span> <span class="tag">${esc(PHASE[phase(i, today)])}</span> <span class="muted">${esc(relative(i, today))}</span></p>
      <dl class="cal-dl"><dt>Type</dt><dd>${esc(SRC[i.src])} · ${esc(i.kind)}</dd>
        <dt>When</dt><dd>${esc(rangeLabel(i))}${i.time ? ' · ' + esc(i.time) : ''}<br><small class="muted">Philippine time</small></dd>
        ${i.venue ? `<dt>Where</dt><dd>${esc(i.venue)}</dd>` : ''}
        ${i.who ? `<dt>${i.src === 'directive' ? (i.kind === 'Due from you' ? 'Issued by' : 'Assigned to') : 'Set by'}</dt><dd>${esc(i.who)}</dd>` : ''}
        ${i.details ? `<dt>Details</dt><dd style="white-space:pre-wrap">${esc(i.details)}</dd>` : ''}
        ${i.note ? `<dt>Note</dt><dd style="white-space:pre-wrap">${esc(i.note)}</dd>` : ''}</dl>
      <div style="display:flex;gap:8px;margin-top:14px">${link ? `<a class="btn gold" style="flex:1;text-align:center" href="${link}" id="go">Open in the app</a>` : ''}<button class="btn ghost" id="x" style="flex:1">Close</button></div>`,
    (mm, close) => { mm.querySelector('#x').onclick = close; mm.querySelector('#go')?.addEventListener('click', close); });
  }

  function draw() {
    const today = todayManila(), rows = filterItems(items, today, { src, when, q, hideCancelled });
    const typeOpts = [['all', 'All types'], ...Object.entries(SRC)], whenOpts = [['all', 'Any time'], ['today', 'Today'], ['upcoming', 'Upcoming'], ['past', 'Past']];
    el.innerHTML = `${pageHead({ trail: ['Overview', 'Calendar'], title: 'Calendar', desc: 'Activities, events and deadlines you may see. Philippine time.' })}
      <div class="seg" role="tablist" aria-label="Calendar view"><button role="tab" data-v="list" class="${view === 'list' ? 'on' : ''}" aria-selected="${view === 'list'}">List</button><button role="tab" data-v="month" class="${view === 'month' ? 'on' : ''}" aria-selected="${view === 'month'}">Month</button></div>
      <div class="card pad" style="display:grid;gap:8px;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));align-items:end">
        <div><label for="cf-t">Type</label><select id="cf-t">${typeOpts.map(([k, l]) => `<option value="${k}"${k === src ? ' selected' : ''}>${esc(l)}</option>`).join('')}</select></div>
        <div><label for="cf-w">When</label><select id="cf-w"${view === 'month' ? ' disabled' : ''}>${whenOpts.map(([k, l]) => `<option value="${k}"${k === when ? ' selected' : ''}>${l}</option>`).join('')}</select></div>
        <div><label for="cf-q">Search</label><input id="cf-q" type="search" value="${esc(q)}" placeholder="Title, place or person" maxlength="60"></div>
        <label class="chip" style="align-self:center"><input type="checkbox" id="cf-c"${hideCancelled ? ' checked' : ''}> Hide cancelled</label></div>
      ${failed ? `<p class="muted" role="status" style="margin:8px 2px">Some items could not be loaded (${failed} of 4 sources). Pull to refresh or try again in a moment.</p>` : ''}
      <div id="cb">${!items.length && !failed ? '<div class="card pad muted">Nothing on the calendar yet. Approved activities, attendance events and directive deadlines will show here.</div>' : view === 'month' ? monthView(rows, today) : listView(rows, today)}</div>`;
    const byId = id => items.find(x => x.id === id);
    el.querySelectorAll('[data-v]').forEach(b => b.onclick = () => { view = b.dataset.v; wr(view); draw(); });
    el.querySelector('#cf-t').onchange = e => { src = e.target.value; draw(); };
    el.querySelector('#cf-w').onchange = e => { when = e.target.value; draw(); };
    el.querySelector('#cf-c').onchange = e => { hideCancelled = e.target.checked; draw(); };
    const qi = el.querySelector('#cf-q'); let t = null;
    qi.oninput = () => { clearTimeout(t); t = setTimeout(() => { q = qi.value; draw(); const n = el.querySelector('#cf-q'); n.focus(); n.setSelectionRange(n.value.length, n.value.length); }, 250); };
    el.querySelectorAll('[data-i]').forEach(b => b.onclick = () => { const i = byId(b.dataset.i); if (i) detail(i, today); });
    el.querySelector('#pastmore')?.addEventListener('click', () => { showPast = !showPast; draw(); });
    el.querySelectorAll('[data-d]').forEach(b => b.onclick = () => { picked = b.dataset.d; draw(); });
    el.querySelectorAll('[data-step]').forEach(b => b.onclick = () => {
      const n = Number(b.dataset.step); if (n === 0) { [y, m] = todayManila().split('-').map(Number); picked = null; } else { [y, m] = stepMonth(y, m, n); picked = null; } draw(); });
  }

  await load(); draw();
  return watch(['v2_coa', 'v2_events', 'v2_directives'], () => { if (document.activeElement?.id === 'cf-q') return; load().then(draw).catch(() => {}); });
}
