# Phase 2b, module 1: Marshal and discipline (APPLIED 18 Dec 2026 as v105)

**Status:** approved 18 Dec 2026 and applied as `v105_marshal_discipline_capabilities`. `marshal.assign_blocks` also lists the General Marshal (today's gate already allowed it). Rolled-back test before applying: 495 capability comparisons, 0 differ; 1,032 before/after checks identical; the only change is that accounts whose role resolves to nothing (idle student accounts) are now refused by 7 functions that used to let them through. The text below is the original proposal.

Read from the live database on 12 Dec 2026. This lists what the module's rules say today and the capabilities I propose to replace them.
Nothing has been changed. Next step after you approve the list: write the seed and the policy swaps as one numbered file (v105), run the
equivalence test with these rules added, and show you the result before applying.

## Scope of the module
Tables: `v2_violations`, `v2_violation_photos`, `v2_standards`, `v2_marshal_blocks`, `v2_marshal_incidents`, `v2_marshal_requests`, `v2_inspections`.
Functions: `v2__violation_assigner`, `v2_incident_file`, `v2_incident_review`, `v2_incident_president`, `v2_inspection_open`, `v2_inspection_close`, `v2_marshal_ask`, `v2_marshal_block_set`, `v2_marshal_overview`.
Row-scope helpers stay exactly as they are (`v2__unit_ok`, `v2__marshal_sees`, `v2__global_view`, the "own row" tests): capabilities answer "may this role do it at all", the helpers still answer "on which rows".

## Proposed capabilities (11)
| Capability | Who holds it (exactly as today) | Replaces |
|---|---|---|
| `discipline.record` | Class Mayor, VP Internal, VP External, Class Marshal | violations insert, update, delete (still limited by `v2__unit_ok`); first half of the photo-add rule |
| `discipline.record_block` | General Marshal, Dept Marshal | violations marshal insert, update, read (still limited by `v2__marshal_sees`); second half of the photo-add rule; marshal read of standards |
| `discipline.standards_edit` | VP Internal, VP External, President | standards insert, update, delete |
| `discipline.assign_followup` | President, Class Mayor, General Marshal, VP Internal | `v2__violation_assigner` (note: VP External is not in today's list; kept as is) |
| `marshal.review_incident` | General Marshal | `v2_incident_review`; General Marshal clause of the incident-read and request-read policies |
| `marshal.file_incident` | General Marshal, Dept Marshal | `v2_incident_file` |
| `marshal.president_review` | President | `v2_incident_president` |
| `marshal.assign_blocks` | President, SAILS President | `v2_marshal_block_set` |
| `marshal.overview` | President, SAILS President, General Marshal, Dept Marshal | `v2_marshal_overview`; block-list read policy |
| `marshal.inspection_run` | General Marshal | `v2_inspection_open`, `v2_inspection_close` |
| `marshal.ask_request` | Dept Marshal | `v2_marshal_ask` |

"President" here is the existing check `v2_is_president()`. It is true for the SAILS President, and for a deputy while a deputy is in effect.
When the SAILS President is away, the President names a deputy (`v2_deputy_set`): a VP Internal, a VP External or the General Marshal, for up to 14 days, from a start date to an end date.
Only the SAILS President can name or end a deputy. The deputy holds the President's powers only between those dates. Since v102 (14 Dec 2026) a Class Mayor never passes this check: with no SAILS President account the seat is simply vacant.

## Left alone on purpose
- Reads that mean "any signed-in staff" (`v2_is_staff()`): violations read, standards read, inspections read. That helper is used in 17 other policies and gets its own capability later.
- Rules based on who owns the row (reporter, requester, the Mayor a request is addressed to), including `v2_marshal_answer`.
- Row conditions inside the same policies (Secretary sees event violations only after the report is sent, President sees incidents only when referred, and so on).

## Things I noticed
- Four violation and photo policies list the role `sails`, which was removed. It matches nobody, so dropping it changes nothing.
- `discipline.assign_followup` excludes VP External while `discipline.record` includes both VPs. I copy it as it is; whether that is intended is your call.
- The President's absence is handled by the deputy, not by the Class Mayor. Until v102 the Class Mayor also passed the President check when no SAILS President account existed; that fallback is removed. Both paths were tested in a rolled-back transaction on 12 Dec 2026 (see below), and again after v102.
- The General Marshal reads every incident and request; the Dept Marshal only their own. That is row scope and stays in the policies.

## Deputy and vacancy check (done, rolled back)
With the same `v2_can` design and a throwaway capability held by `president`: a VP Internal with no deputy row gets false; named deputy for today to +3 days gets true; the VP External in the same period stays false; the Class Mayor stays false while a SAILS President exists; the VP Internal is false again once the deputy is revoked; with the SAILS President account simulated away, the Class Mayor got true (that was the old fallback; since v102 the same test gives false).
Every answer matched `v2_is_president()`. Afterwards no deputy row, capability row or role change remained.

## How it will be checked
Each row above becomes one line in the equivalence test (old rule written as SQL, compared with `v2_can(...)` for all 13 roles, temporary accounts for roles without one).
Policies that mix a role rule with a row scope are checked for the role part by the test and for the row part by the existing rolled-back access checks and a browser pass of the Marshal and Watch screens.

## What I need from you
Approve the list (or tell me what to rename, merge or leave out), and say whether `discipline.assign_followup` should stay without VP External.
