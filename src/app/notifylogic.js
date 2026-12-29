/* Notification centre logic (no screen code, so it can be tested).
   A notification is { id, title, body, created_at, read_at }. Times are shown in Philippine time. Needs v121 for the history itself. */
const TZ = 'Asia/Manila';
export const unreadCount = list => (list || []).filter(n => !n.read_at).length;
/* the small number on the bell: nothing for 0, "9+" above 9 */
export const badgeText = n => (!n || n < 1 ? '' : n > 9 ? '9+' : String(n));
const dayKey = t => { const d = new Date(t); return Number.isFinite(d.getTime()) ? d.toLocaleDateString('en-CA', { timeZone: TZ }) : ''; };
export function dayLabel(t, now = Date.now()) {
  const k = dayKey(t); if (!k) return 'Earlier';
  if (k === dayKey(now)) return 'Today';
  if (k === dayKey(new Date(now).getTime() - 864e5)) return 'Yesterday';
  return new Date(t).toLocaleDateString('en-PH', { weekday: 'short', month: 'short', day: 'numeric', timeZone: TZ });
}
export const timeText = t => { const d = new Date(t); return Number.isFinite(d.getTime()) ? d.toLocaleTimeString('en-PH', { hour: 'numeric', minute: '2-digit', timeZone: TZ }) : ''; };
/* newest first, grouped by Philippine day */
export function groupByDay(list, now = Date.now()) {
  const out = [];
  for (const n of [...(list || [])].sort((a, b) => String(b.created_at).localeCompare(String(a.created_at)))) {
    const label = dayLabel(n.created_at, now), last = out[out.length - 1];
    if (last && last.label === label) last.items.push(n); else out.push({ label, items: [n] });
  }
  return out;
}
/* mark some (ids) or all (null) as read on screen, the same way the database will */
export const markRead = (list, ids = null, at = new Date().toISOString()) => (list || []).map(n => (!n.read_at && (!ids || ids.includes(n.id)) ? { ...n, read_at: at } : n));
/* the database says "missing" for the table or function before v121 is applied: the bell then keeps opening alert settings */
export const needsV121 = e => /v2_notifications|v2_notifications_mark_read|schema cache|Could not find the function|PGRST20[24]|42P01/i.test((e && (e.message || e.code || String(e))) || '');
