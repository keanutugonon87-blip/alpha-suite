/* Filtering for the President's audit trail. Pure functions so they can be tested.
   Dates are whole days in Philippine time (UTC+8); "from" and "to" are both inclusive. */
const DAY = /^\d{4}-\d{2}-\d{2}$/;
export const startOfDay = d => (DAY.test(d || '') ? Date.parse(d + 'T00:00:00+08:00') : NaN);
export const endOfDay = d => (DAY.test(d || '') ? Date.parse(d + 'T23:59:59.999+08:00') : NaN);

export function filterRows(rows, { group = 'all', q = '', from = '', to = '', by = '' } = {}) {
  const s = String(q).trim().toLowerCase(), a = startOfDay(from), b = endOfDay(to);
  return rows.filter(r => {
    if (group !== 'all' && r.g !== group) return false;
    if (by && (r.by || '') !== by) return false;
    const t = Date.parse(r.at);
    if (!Number.isNaN(a) && !(t >= a)) return false;
    if (!Number.isNaN(b) && !(t <= b)) return false;
    return !s || `${r.what} ${r.detail || ''} ${r.by || ''}`.toLowerCase().includes(s);
  });
}
export const actors = rows => [...new Set(rows.map(r => r.by).filter(Boolean))].sort((x, y) => x.localeCompare(y));

const ACTION = { ACCESS_OK: 'Student access approved', ACCESS_DENIED: 'Student access declined' };
export const actionLabel = (action, table) => ACTION[action] || `${String(action || 'Change').replace(/_/g, ' ').toLowerCase().replace(/^./, c => c.toUpperCase())}${table ? ' · ' + table.replace(/^v2_/, '').replace(/_/g, ' ') : ''}`;
