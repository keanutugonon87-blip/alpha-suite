# Inspection checklist (v120)

Status: built 29 Dec 2026. The database update `supabase/v120_inspection_checklist.sql` has passed its rolled-back trial (`supabase/tests/inspection_checklist.sql`) and **is not applied until the owner says "Approve v120"**. Until then the app works as before (no list, no check marks).

## What it does
- **Opening.** The SAILS General Marshal ticks the requirements when opening an inspection (all ticked by default; the list is the same 13 grooming and uniform standards Scan already uses). The list is saved with that inspection.
- **Scan.** Scan asks about the inspection's requirements only. Every scanned student is saved as *checked*: "Passed" saves a check with nothing failed, "Submit report" saves a check with what failed (and the violations as before). Undo removes the check as well.
- **Inspect (the bulk list)** is unchanged: failures only. Only Scan records a pass.
- **Reports.** Open an inspection report to see: students checked of active students, how many passed every requirement, the pass rate for each requirement, and coverage per class. Excel adds "Checklist by requirement", "Checklist by class" and, for those allowed, "Who was checked".

## Who sees what
| | Totals (per class, per requirement) | List of names |
|---|---|---|
| SAILS President | all classes | yes |
| Class Mayor | own class | own class |
| VP Internal, VP External, General Marshal | all classes | no |
| Everyone else | no | no (a person sees only the checks they made) |

## Rules in the database
- Only people who may scan can save a check, for students in their own scope (Class Marshal and Class Mayor: own class; VPs: all; General Marshal: all).
- A student is checked once per inspection. A failed requirement must belong to that inspection's list. The class is taken from the student, not from the phone.
- Checks are accepted while the inspection is open, and for 2 days after it closed if the check was made inside it (a scan sent late). Undo follows the same window and only for your own check; it is written to the audit log.
- Older inspections have no list and no checks; their reports are unchanged.

## Undo (database)
`drop function public.v2_inspection_check_totals(uuid); drop table public.v2_inspection_checks; alter table public.v2_inspections drop column requirements;` and restore the one-argument `v2_inspection_open` from `supabase/v58_inspection_open_close.sql`.
