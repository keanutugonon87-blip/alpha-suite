/* Notification centre: what was sent to you, newest first, with read and unread. The bell in the header opens it.
   Every push to an officer is also kept here (v121), so a message the phone missed is still on the list. Alert settings stay one tap away. */
import { sb, db, esc, modal, toast } from './core.js';
import { openAlerts } from './alerts.js';
import { groupByDay, markRead, unreadCount, timeText, needsV121 } from './notifylogic.js';

/* how many are unread, or null when the history is not available yet (before v121, or offline) */
export async function unreadTotal() {
  try { const r = await sb.from('v2_notifications').select('id', { count: 'exact', head: true }).is('read_at', null); return r.error ? null : (r.count || 0); } catch { return null; }
}

const PAGE = 40;
export async function openNotifications({ onChange = () => {} } = {}) {
  let list = [], limit = PAGE, more = false, failed = '';
  const load = async () => {
    try {
      const rows = await db(sb.from('v2_notifications').select('id,title,body,created_at,read_at').order('created_at', { ascending: false }).limit(limit + 1));
      more = rows.length > limit; list = rows.slice(0, limit); failed = '';
    } catch (e) { failed = needsV121(e) ? 'The notification list is not switched on yet.' : (e.message || 'Could not load'); }
  };
  await load();
  const row = n => `<button type="button" class="nt-row${n.read_at ? '' : ' unread'}" data-id="${n.id}" aria-label="${esc(n.title)}${n.read_at ? '' : ', unread'}">
      <i class="nt-dot" aria-hidden="true"></i><span class="nt-m"><b>${esc(n.title)}</b>${n.body ? `<small>${esc(n.body)}</small>` : ''}</span><time class="muted">${esc(timeText(n.created_at))}</time></button>`;
  const body = () => failed ? `<p class="muted" style="margin:10px 0">${esc(failed)}</p>`
    : !list.length ? '<p class="empty" style="margin:14px 0">Nothing yet. Directives, reports, requests and decisions that reach you will be listed here.</p>'
    : groupByDay(list).map(g => `<h4 class="nt-day">${esc(g.label)}</h4><div class="card">${g.items.map(row).join('')}</div>`).join('') + (more ? '<button type="button" class="btn ghost" id="nt-more" style="width:100%;margin-top:10px">Show older</button>' : '');
  modal(`<style>.nt-row{display:flex;gap:10px;align-items:flex-start;width:100%;text-align:left;background:none;border:0;border-bottom:1px solid var(--line,#0001);padding:11px 12px;cursor:pointer;color:inherit;font:inherit}.nt-row:last-child{border-bottom:0}
      .nt-row .nt-dot{flex:none;width:9px;height:9px;margin-top:6px;border-radius:50%;background:transparent}.nt-row.unread .nt-dot{background:var(--flag,#d0453c)}.nt-row.unread b{font-weight:700}.nt-row:not(.unread) b{font-weight:500}
      .nt-m{flex:1;min-width:0}.nt-m b{display:block}.nt-m small{display:block;color:var(--muted,#667);overflow-wrap:anywhere;margin-top:2px}.nt-row time{flex:none;font-size:.78rem;margin-top:3px}.nt-day{margin:14px 2px 6px}</style>
    <div style="display:flex;align-items:center;gap:8px"><h3 style="margin:0;flex:1">🔔 Notifications</h3><button type="button" class="btn ghost sm" id="nt-all">Mark all read</button></div>
    <div id="nt-body">${body()}</div>
    <div style="display:flex;gap:8px;margin-top:14px"><button type="button" class="btn ghost" id="nt-set" style="flex:1">Alert settings</button><button type="button" class="btn ghost" id="nt-x" style="flex:1">Close</button></div>`, (m, close) => {
    const paint = () => {
      m.querySelector('#nt-body').innerHTML = body(); m.querySelector('#nt-all').hidden = !unreadCount(list); wire();
    };
    const wire = () => {
      m.querySelectorAll('.nt-row.unread').forEach(b => b.onclick = async () => {
        const id = b.dataset.id; list = markRead(list, [id]); paint(); onChange();
        try { await db(sb.rpc('v2_notifications_mark_read', { p_ids: [id] })); } catch (e) { toast(e.message || 'Could not mark it read', true); }
        onChange();
      });
      m.querySelector('#nt-more')?.addEventListener('click', async () => { limit += PAGE; await load(); paint(); });
    };
    m.querySelector('#nt-all').onclick = async () => { list = markRead(list); paint(); try { await db(sb.rpc('v2_notifications_mark_read')); } catch (e) { toast(e.message || 'Could not mark them read', true); } onChange(); };
    m.querySelector('#nt-x').onclick = close;
    m.querySelector('#nt-set').onclick = () => { close(); openAlerts(); };
    paint();
  });
}
