/* Shared small pieces used by many screens, so they look and behave the same.
   Pure string builders: no document access, so they can be tested in Node. Everything is escaped. */
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

export const TONES = ['', 'ok', 'warn', 'bad'];
const tone = t => (TONES.includes(t) ? t : '');

/* A status label: <span class="tag ok">Approved</span>. An unknown tone is shown as the plain tag. */
export function tag(label, t = '') {
  const c = tone(t);
  return `<span class="tag${c ? ' ' + c : ''}">${esc(label)}</span>`;
}

/* A status taken from a screen's own table: map = { key: [label, tone] }.
   A key the table does not know shows the key itself as a plain tag, never a crash. */
export function statusTag(map, key, override) {
  const hit = (map && Object.prototype.hasOwnProperty.call(map, key)) ? map[key] : null;
  const [label, t] = hit || [key, ''];
  return tag(override ?? label, hit ? t : '');
}

/* An empty list: says what is missing and, when useful, what to do next. */
export function emptyState(title, hint = '') {
  return `<div class="empty"><b>${esc(title)}</b>${hint ? esc(hint) : ''}</div>`;
}
