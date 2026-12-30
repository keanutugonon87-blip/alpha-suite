/* Who manages charges, and which class a charge belongs to (no screen code, so it can be tested).
   The Class Treasurer manages charges for the own class. The SAILS Treasurer manages them for any class and must choose the class (v119 makes the database insist on it).
   Everyone else who sees charges only looks. */
export const GLOBAL_ROLES = ['vp_internal', 'vp_external', 'secretary', 'treasurer', 'auditor', 'pio', 'general_marshal'];
export const isGlobalRole = p => !!p && (p.real === 'sails_president' || GLOBAL_ROLES.includes(p.role));
export const canManageCharges = p => p?.role === 'treasurer';   // v125: only the SAILS Treasurer adds, changes and opens charges; the Class Treasurer only collects
/* A charge people can pay into right now: not closed and opened by the SAILS Treasurer. A charge without the `collecting` field (database before v125) counts as open. */
export const isCollecting = c => !!c && !c.closed && c.collecting !== false;
export const collectStatus = c => !c ? '' : c.closed ? 'Closed' : c.collecting === false ? 'Not open yet' : 'Collecting';
/* The class to show: the saved one if it still exists, else 1-Alpha, else the first class. `units` are class sections only. */
export function pickClass(units, saved) {
  const list = Array.isArray(units) ? units : [];
  return (list.find(u => u.id === saved) || list.find(u => u.name === '1-Alpha') || list[0] || {}).id || '';
}
/* The row to save for a new charge. A SAILS officer's row carries the chosen class; a Class Treasurer's does not (the database fills the own class in). */
export function newChargeRow({ id, title, amount, due, fund, category, by, open }, global, unitId) {
  const row = { id, title: String(title || '').trim(), amount: +amount, due_on: due || null, fund: fund || null, category: category || 'Contribution', created_by_name: by };
  if (global) row.unit_id = unitId;
  if (global && open) row.collecting = true;   // the SAILS Treasurer may open it straight away
  return row;
}

/* Who collected how much on one charge: one line per person who recorded payments, biggest total first. Voided and rejected entries do not count. */
export function collectedBy(entries) {
  const m = new Map();
  for (const e of entries || []) {
    if (!e || e.status === 'voided' || e.status === 'rejected') continue;
    const name = String(e.recorded_by_name || '').trim() || 'Not recorded';
    const r = m.get(name) || { name, receipts: 0, total: 0 };
    r.receipts += 1; r.total += +e.amount || 0; m.set(name, r);
  }
  return [...m.values()].map(r => ({ ...r, total: Math.round(r.total * 100) / 100 })).sort((a, b) => b.total - a.total || a.name.localeCompare(b.name));
}
/* The classes a new charge goes to: one class, or every section when the SAILS Treasurer picks "All classes". */
export const ALL_CLASSES = '__all';
export const targetUnits = (chosen, sections) => chosen === ALL_CLASSES ? (sections || []).map(u => u.id) : chosen ? [chosen] : [];
