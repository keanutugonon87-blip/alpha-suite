/* Header search logic (no screen code, so it can be tested).
   The search finds screens (the ones this person has), students and officers. Students and officers come from the database, which only returns what this person may read. */
export const MIN = 2;
/* what is safe to put inside a database filter: no wildcards, commas, brackets or quotes */
export const cleanTerm = s => String(s ?? '').replace(/[%,()*\\"'_]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 60);
export const searchable = s => cleanTerm(s).length >= MIN;

/* screens whose name matches: starts-with first, then a word that starts with it, then contains */
export function matchScreens(tabs, term, max = 6) {
  const q = cleanTerm(term).toLowerCase(); if (q.length < MIN) return [];
  const seen = new Set(), out = [];
  for (const t of tabs || []) {
    const label = String(t.label || ''), l = label.toLowerCase(); if (!label || seen.has(t.id)) continue;
    const rank = l.startsWith(q) ? 0 : l.split(/[\s/·-]+/).some(w => w.startsWith(q)) ? 1 : l.includes(q) ? 2 : -1;
    if (rank >= 0) { seen.add(t.id); out.push({ id: t.id, label, rank }); }
  }
  return out.sort((a, b) => a.rank - b.rank || a.label.localeCompare(b.label)).slice(0, max);
}
export const shapeStudents = (rows, unitName = {}) => (rows || []).map(r => ({ id: r.id, name: r.full_name, sub: [r.student_no, unitName[r.unit_id], r.status && r.status !== 'active' ? r.status : ''].filter(Boolean).join(' · ') }));
export const shapeOfficers = rows => (rows || []).map(r => ({ id: r.id, name: r.full_name, sub: r.position || '' }));
/* the chip in the header: the school year, or nothing until it is set */
export const yearChip = v => { const s = String(v ?? '').trim(); return /^\d{4}–\d{4}$/.test(s) ? `A.Y. ${s}` : ''; };
/* a short form for narrow phones: 2026–2027 becomes 26–27 */
export const yearShort = v => { const s = String(v ?? '').trim(); return /^\d{4}–\d{4}$/.test(s) ? `A.Y. ${s.slice(2, 4)}–${s.slice(7)}` : ''; };
