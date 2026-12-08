/* Filtering for the President's audit trail. Pure functions so they can be tested.
   Dates are whole days in Philippine time (UTC+8); "from" and "to" are both inclusive. */
const DAY = /^\d{4}-\d{2}-\d{2}$/;
export const startOfDay = d => (DAY.test(d || '') ? Date.parse(d + 'T00:00:00+08:00') : NaN);
export const endOfDay = d => (DAY.test(d || '') ? Date.parse(d + 'T23:59:59.999+08:00') : NaN);

export function filterRows(rows, { group = 'all', q = '', from = '', to = '', by = '', module = '', type = 'all' } = {}) {
  const s = String(q).trim().toLowerCase(), a = startOfDay(from), b = endOfDay(to);
  return rows.filter(r => {
    if (group !== 'all' && r.g !== group) return false;
    if (by && (r.by || '') !== by) return false;
    if (module && (r.mod || '') !== module) return false;
    if (type !== 'all' && (r.type || 'other') !== type) return false;
    const t = Date.parse(r.at);
    if (!Number.isNaN(a) && !(t >= a)) return false;
    if (!Number.isNaN(b) && !(t <= b)) return false;
    return !s || `${r.what} ${r.detail || ''} ${r.by || ''} ${r.mod || ''}`.toLowerCase().includes(s);
  });
}
export const actors = rows => [...new Set(rows.map(r => r.by).filter(Boolean))].sort((x, y) => x.localeCompare(y));

const ACTION = { ACCESS_OK: 'Student access approved', ACCESS_DENIED: 'Student access declined' };
export const actionLabel = (action, table) => ACTION[action] || `${String(action || 'Change').replace(/_/g, ' ').toLowerCase().replace(/^./, c => c.toUpperCase())}${table ? ' · ' + table.replace(/^v2_/, '').replace(/_/g, ' ') : ''}`;

/* Module: which part of the website a record belongs to. Tables that are not listed get a readable name of their own. */
const MODULE = { v2_entries: 'Money entries', v2_periods: 'Collection periods', v2_charges: 'Charges', v2_members: 'Students', v2_profiles: 'Accounts', v2_violations: 'Violations', v2_violation_photos: 'Violations', v2_standards: 'Violation standards', v2_officers: 'Officers',
  v2_announcements: 'Announcements', v2_settings: 'Settings', v2_month_close: 'Month close', v2_secrets: 'Secrets', v2_budget_requests: 'Fund requests', v2_liquidations: 'Liquidations', v2_archive: 'Archives', v2_tickets: 'Help desk', v2_ticket_messages: 'Help desk',
  v2_inspections: 'Inspections', v2_events: 'Events and attendance', v2_event_scans: 'Events and attendance', v2_access: 'Student access' };
export const moduleLabel = table => MODULE[table] || String(table || 'Other').replace(/^v2_/, '').replace(/_/g, ' ').replace(/^./, c => c.toUpperCase());
/* Action type: created, changed, deleted, an access decision, or other. */
export const ACTION_TYPES = [['all', 'Any action'], ['created', 'Created'], ['changed', 'Changed'], ['deleted', 'Deleted'], ['access', 'Access decisions'], ['other', 'Other']];
export const actionType = action => { const a = String(action || '').toUpperCase(); return a === 'INSERT' ? 'created' : a === 'UPDATE' ? 'changed' : a === 'DELETE' ? 'deleted' : /^ACCESS_/.test(a) ? 'access' : 'other'; };
export const modules = rows => [...new Set(rows.map(r => r.mod).filter(Boolean))].sort((x, y) => x.localeCompare(y));
/* Rows for the Excel file, newest first, in plain words. */
export const exportRows = (rows, fmt = x => x) => rows.map(r => ({ when: fmt(r.at), by: r.by || 'the database', module: r.mod || '', what: r.what, detail: r.detail || '' }));
