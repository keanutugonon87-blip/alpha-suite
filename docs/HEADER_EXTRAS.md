# Header search and school-year chip

Status: built 29 Dec 2026. The search needs no database change and works as soon as it is published. The school year needs `supabase/v122_academic_year.sql` (trial passed and rolled back; **not applied until the owner says "Approve v122"**). Until then the chip stays hidden and saving the year shows "not switched on yet".

## Search (🔍 in the officer header)
- Finds **screens** the person has (by name), **students** (name or Student ID) and **officers** (name or position). Type at least 2 letters.
- Students appear only for officers who already have the Students screen, and the database still decides which rows come back (their own class for a Class Mayor, and so on). Officers appear only with the Officers screen.
- A screen result opens that screen. A student result opens Students with the name already typed in. An officer result opens Officers.
- The typed text is cleaned before it goes into a database filter (no wildcards, commas, brackets or quotes).
- Not covered (owner chose screens, students and officers): archive documents, help tickets, finance records.

## School year chip
- A small line under the title: "A.Y. 2026–2027" (on narrow phones "A.Y. 26–27"). Hidden until the year is set.
- The SAILS President sets it in **System › School year** (format 2026–2027; the second year must follow the first; empty clears it). Changes are written to the audit trail.
- Other officers read it (staff can already read settings). Students and the public pages do not show it.

## Undo
Search: remove the 🔍 button and `search.js`. School year (database): restore `v2_set_setting` from before v122 (same text without the `academic_year` branch and the audit change).
