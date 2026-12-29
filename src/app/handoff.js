/* A search result can open a screen with a search already typed in (for example Students with a name). The value is read once. */
const KEY = 'sails-handoff';
export function putHandoff(tab, q) { try { sessionStorage.setItem(KEY, JSON.stringify({ tab, q })); } catch { /* ignore */ } }
export function takeHandoff(tab) {
  try { const v = JSON.parse(sessionStorage.getItem(KEY) || 'null'); if (v && v.tab === tab) { sessionStorage.removeItem(KEY); return String(v.q || ''); } } catch { /* ignore */ }
  return '';
}
