/* Inspection checklist (no screen code, so it can be tested).
   The SAILS General Marshal picks the requirements when opening an inspection (all ticked by default). The list is saved with that inspection.
   Scan records each student who was checked, with what failed. A passed requirement is "checked and not failed".
   Needs v120. Before it is applied every function here still works on an inspection that has no list. */
export const ATT = /flag|log\s*in|log\s*out|event log/i;   // attendance and event standards, kept apart from grooming and uniform standards (same rule as Watch and the database)
export const isRequirement = s => !!s && !s.kind && s.active !== false && !ATT.test(s.title || '');
export const checkable = standards => (standards || []).filter(isRequirement);
export const hasChecklist = insp => !!insp && Array.isArray(insp.requirements) && insp.requirements.length > 0;
const pct = (n, d) => (d ? Math.round((n / d) * 100) : null);

/* The standards an inspection checks: its saved list (in the saved order), or every requirement for an inspection with no list. */
export function requirementsFor(insp, standards) {
  if (!hasChecklist(insp)) return checkable(standards);
  const by = Object.fromEntries((standards || []).map(s => [s.id, s]));
  return insp.requirements.map(id => by[id]).filter(Boolean);
}

/* The list to send when opening: only ids that are real requirements, no repeats. null means "all of them" (the database picks). */
export function pickedRequirements(ticked, standards) {
  const ok = new Set(checkable(standards).map(s => s.id));
  return [...new Set(ticked)].filter(id => ok.has(id));
}

/* The row Scan saves for one checked student. failed is a list of standard ids. */
export const checkRow = ({ id, inspectionId, memberId, failed = [], at }) =>
  ({ id, inspection_id: inspectionId, member_id: memberId, failed: [...new Set(failed)], ...(at ? { checked_at: at } : {}) });

/* Totals from v2_inspection_check_totals (no names) into what the report shows. */
export function describeTotals(totals, standards) {
  const by = Object.fromEntries((standards || []).map(s => [s.id, s]));
  const ids = Array.isArray(totals?.requirements) ? totals.requirements : [];
  const classes = (totals?.classes || []).map(c => ({
    unit: c.unit, unitId: c.unit_id, students: +c.students || 0, checked: +c.checked || 0, passed: +c.passed || 0,
    failedStudents: (+c.checked || 0) - (+c.passed || 0), failedBy: c.failed_by || {},
    coveragePct: pct(+c.checked || 0, +c.students || 0), passPct: pct(+c.passed || 0, +c.checked || 0),
  }));
  const sum = k => classes.reduce((t, c) => t + c[k], 0);
  const all = { students: sum('students'), checked: sum('checked'), passed: sum('passed') };
  all.coveragePct = pct(all.checked, all.students); all.passPct = pct(all.passed, all.checked);
  const byRequirement = ids.map(id => {
    const failed = classes.reduce((t, c) => t + (+c.failedBy[id] || 0), 0);
    return { id, title: by[id]?.title || 'Requirement no longer listed', checked: all.checked, failed, passed: all.checked - failed, passPct: pct(all.checked - failed, all.checked) };
  });
  return { hasList: ids.length > 0, byRequirement, classes, all };
}

/* The list of who was checked, for the President and the Class Mayor: failed students first, then by name. */
export function namesByClass(checks, members, standards) {
  const mem = Object.fromEntries((members || []).map(m => [m.id, m])), std = Object.fromEntries((standards || []).map(s => [s.id, s]));
  const out = {};
  for (const c of checks || []) {
    const failed = (c.failed || []).map(id => std[id]?.title || 'Requirement no longer listed');
    (out[c.unit_id] ||= []).push({ id: c.member_id, name: mem[c.member_id]?.full_name || '?', no: mem[c.member_id]?.student_no || '', failed, ok: failed.length === 0, by: c.checked_by_name || '' });
  }
  for (const k of Object.keys(out)) out[k].sort((a, b) => (a.ok - b.ok) || a.name.localeCompare(b.name));
  return out;
}

/* Rows for the Excel sheets. */
export const classRows = d => d.classes.map(c => ({ unit: c.unit, students: c.students, checked: c.checked, cov: c.coveragePct == null ? '' : c.coveragePct + '%', passed: c.passed, failed: c.failedStudents, pass: c.passPct == null ? '' : c.passPct + '%' }));
export const requirementRows = d => d.byRequirement.map(r => ({ title: r.title, checked: r.checked, passed: r.passed, failed: r.failed, pass: r.passPct == null ? '' : r.passPct + '%' }));

/* A database message about a missing v120 piece (the function, the table or the column): the app carries on without the checklist. */
export const needsV120 = e => /v2_inspection_checks|v2_inspection_check_totals|p_requirements|column \S*requirements|schema cache|Could not find the function|PGRST20[24]|42P01|42703/i.test((e && (e.message || e.code || String(e))) || '');
