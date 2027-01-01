# Phase 2b, remaining modules: proposed capabilities (proposal; no rule changed)

Read from the live database on 18–19 Dec 2026, after v105. Nothing has been changed. Module 1 (Marshal and discipline) is applied (v105).
This lists, for the five modules still on hard-coded role lists, the capabilities I propose and who holds each one **exactly as today**.
Same method as module 1: you approve a list, I write one numbered file, run the equivalence and before/after tests in a rolled-back transaction, show you the result, and apply only after you say so.

Counts: 64 tables outside module 1 and the capability tables have role-based policies (114 policies), and 159 functions check a role (141 have a readable "if … then raise exception" gate; the other 18 are helpers or readers).
"President" below means the existing check `v2_is_president()` (the SAILS President, or a deputy while one is named). "SAILS President" means the account role `sails_president` only, which is what `v2_is_real_president()` tests today; where a rule says "real president" I list `sails_president`.
Row scope stays where it is (`v2__unit_ok`, `v2__my_unit`, own-row tests, status conditions). Capabilities answer "may this role do it at all".

## Found while reading (needs your decision; none of it is changed)
1. **The President cannot approve or return a VP proposal.** The row rules say the President decides VP activities, meetings and partners, but the trigger `v2_vp_guard` only recognises the role `mayor` (the Class Mayor, who the row rules keep out). Tested rolled back as the SAILS President on a proposal written by the VP External: approving, returning with a note, and returning without a note were all refused ("Only the Mayor can change this…", "Only the Mayor writes the approval note"). The VP tables are empty, so nobody has hit it yet. This is the same old top-officer meaning of "Mayor" that v102 removed elsewhere. Proposed fix: let `v2_is_president()` take the Mayor's place in that trigger.
2. **`v2_deleg_done` (mark a VP task done) lets the Class Mayor through and leaves the President out.** The gate is `role in ('mayor','vp_internal','vp_external','vice_mayor')`. It runs with the function owner's rights, so row rules do not stop a Class Mayor. Same cause as 1. Proposed fix: President and the two VPs. The delegations table is empty.
3. **43 functions skip their check for an account whose role resolves to nothing** (a student-linked account idle for more than 30 days, or a signed-in account without a role), the same hole v104 and v105 closed in 3 + 7 functions. They are listed per module below. Moving each module onto `v2_can` closes them; nothing else changes for working accounts.
4. **VP tables: the write split looks accidental.** `vp_acts_write`, `vp_council_write`, `vp_partners_write`, `vp_reps_write` list `vp_external` and the retired `vice_mayor`, so only the VP External can write them. `vp_meetings_write` and `vp_res_write` list `vp_internal` and `vice_mayor`, so only the VP Internal can. `vp_tasks_write` lets both. I copy it as it is. Is the split intended?
5. **Module 1 missed one rule:** the trigger `v2_excuse_guard` (accepting or rejecting a violation excuse: Class Mayor and the VPs). It belongs with discipline. I propose `discipline.decide_excuse` (mayor, vp_internal, vp_external) in the same file as module 2.
6. Several error messages name retired roles ("Only the Mayor or Vice Mayor can start a backup", "Only the Mayor or Secretary can delete a document" where the check is Secretary only). I would reword them in passing; behaviour does not change.

## Module 2: Secretariat (archive, records, folders, trash, calendar, access requests, desk receipts, announcements)
| Capability | Holders (as today) | Replaces |
|---|---|---|
| `archive.read_drafts` | secretary, vp_internal, president | archive_read (unpublished), appeals_read, `v2_archive_history` |
| `archive.write` | secretary | `v2_archive_save`, `_submit`, `_delete` |
| `archive.review` | vp_internal | `v2_archive_review` |
| `archive.decide` | president | `v2_archive_decide` |
| `archive.appeal` | class_secretary | `v2_archive_appeal` |
| `archive.answer_appeal` | secretary, vp_internal, president | `v2_archive_appeal_resolve` |
| `records.edit` | secretary, vp_internal, vp_external | `v2_doc_save`, `v2_doc_file_add` |
| `records.manage` | secretary | `v2_doc_review`, `v2_doc_delete`, `v2_doc_file_remove` |
| `records.approve` | vp_internal | `v2_doc_approve` |
| `records.classify` | auditor | `v2_doc_classify` |
| `records.publish` | pio | `v2_doc_publish` |
| `records.read_confidential` | secretary, auditor | office_read (confidential part) |
| `records.delete_approved` | president | `v2_office_del_guard` |
| `records.drive_view` | secretary, sails_president | `v2_docs_list`, `v2_drive_status` |
| `records.requests_view` | secretary, auditor | record_requests_read (secretary part) |
| `records.answer_request` | secretary, sails_president | `v2_record_answer` (secretary part) |
| `folders.manage` | secretary, sails_president | `v2_folder_save`, `_delete` |
| `trash.read` | secretary | trash_read (the President cannot read it today) |
| `trash.manage` | secretary, president | `v2_trash_delete`, `_remove`, `_restore` |
| `calendar.edit` | secretary, president | `v2_coa_save`, `_submit` |
| `calendar.decide` | president | `v2_coa_decide` |
| `calendar.see_pending` | president, vp_internal, vp_external, auditor | coa_read (role part) |
| `calendar.conflicts` | president, vp_internal, vp_external | `v2_coa_conflicts` |
| `access.view` | secretary, vp_internal, president | access_read, `v2_access_list`, `v2_request_log` |
| `access.decide_vp` | vp_internal | `v2_access_decide` (VP Internal step) |
| `access.decide_president` | president | `v2_access_decide` (President step) |
| `desk.file_receipt` | mayor | receipts_add (own row) |
| `desk.view_all` | secretary, vp_internal, president | receipts_read, `v2_receipt_overview` |
| `announcements.manage` | pio, secretary, vp_internal, vp_external, president | announcement write policies |
| `announcements.send` | pio, sails_president | `v2_announce_post` |
| `faq.manage` | secretary, vp_internal, vp_external, president | faq_write |
| `discipline.decide_excuse` | mayor, vp_internal, vp_external | `v2_excuse_guard` (module 1 leftover) |

Null-role hole closed here: `v2_access_decide`, `v2_access_list`, `v2_announce_post`, `v2_archive_appeal`, `_appeal_resolve`, `_delete`, `_review`, `_save`, `_submit`, `v2_coa_conflicts`, `v2_docs_list`, `v2_drive_status`, `v2_receipt_overview`, `v2_record_answer`, `v2_request_log`.
Left alone: reads for "any signed-in staff" (`v2_is_staff()`), own-row rules, `v2_office_can` (kind-by-kind rule table for office records, to be read when drafting).

## Module 3: Events and scans
| Capability | Holders (as today) | Replaces |
|---|---|---|
| `events.manage` | vp_external | events_write (still limited by `v2__unit_ok`), `v2_event_compile`, `v2_event_order`, `v2_event_send_report` |
| `events.notify_students` | mayor, pio, sails_president | coarse gate of `v2_event_notify` (the Mayor-only-for-own-section row rule stays in the function) |
| `scans.record` | mayor, vp_external, marshall, class_secretary | escans_insert (limited by `v2__unit_ok`) |
| `scans.delete_any` | vp_external | escans_delete (first branch) |
| `scans.delete_own` | marshall, class_secretary | escans_delete (own scans) |
| `scans.record_block` | general_marshal, dept_marshal | escans_marshal_ins/read/del, events_marshal_read (role part; the block and scanner rules stay) |
| `scans.resolve_token` | mayor, vp_internal, vp_external, secretary, treasurer, class_treasurer, marshall, dept_marshal, general_marshal | `v2_resolve_token` coarse gate (Class Treasurer still needs a Treasurer grant; inspection and block checks stay) |
| `scans.member_token` | sails_president, vp_internal, vp_external, secretary | `v2_member_token` |

Left alone: events_read and escans_read hide events from the Secretary until the report is sent and from class officers until the scanners are set; that is a row condition, not a role list. (Correction, 22 Dec 2026: the earlier note of a null-role hole in `v2_resolve_token` was wrong. Its gate and the other five functions already refused an account with no role, so module 3 is a like-for-like move.)

## Module 4: Council and VP desk
| Capability | Holders (as today) | Replaces |
|---|---|---|
| `org.see_all` | president, vp_internal, vp_external, general_marshal | council reads (3 tables), `v2_president_overview`, units_read, seat_holders_read, profiles_read (that clause) |
| `council.run` | president | `v2_council_save`, `_close`, `_delete`, `_attend`, `_action`, `_share` |
| `council.view_shared` | mayor | council_meetings_mayor_read (role part; the "shared" flag stays) |
| `decisions.view` | president, auditor | decisions_read |
| `memos.send` | president | `v2_memo_send`, `v2_memo_status` |
| `approvals.ask` | president | `v2_question_ask` |
| `scorecard.view` | president | `v2_scorecard` |
| `directives.issue` | mayor, sails_president, vp_internal, vp_external, general_marshal, treasurer, secretary, dept_marshal | `v2__directive_make` coarse gate (who-may-direct-whom matrix `v2__directive_may` stays as data) |
| `directives.template` | mayor, sails_president, vp_internal, vp_external, general_marshal | `v2_template_save` coarse gate |
| `vpdesk.view` | president, vp_internal, vp_external | read policies of activities, delegations, meetings, partners |
| `vpdesk.view_vp` | vp_internal, vp_external | read policies of council, reps, resolutions, tasks |
| `vpdesk.write_external` | vp_external | writes on activities, council, partners, reps (see Found 4) |
| `vpdesk.write_internal` | vp_internal | writes on meetings, resolutions |
| `vpdesk.write_tasks` | vp_internal, vp_external | vp_tasks_write |
| `vpdesk.delegate` | president | vp_deleg_write |
| `vpdesk.decide` | president | the three "president decides" update policies |
| `vpdesk.complete_task` | president, vp_internal, vp_external | `v2_deleg_done` (fixes Found 2; the other-VP check stays) |
| `officers.manage_directory` | pio, secretary, vp_internal, vp_external, president | v2_officers write policies |
| `reports.sails_monthly` | president, vp_internal | `v2_sails_monthly` |

Plus the `v2_vp_guard` fix (Found 1): `r = 'mayor'` becomes `v2_is_president()`, messages say "President".
Null-role hole closed: `v2_president_overview`, `v2_sails_monthly`, `v2_deleg_done`, `v2__directive_make`, `v2_template_save`, `v2_vp_guard`.
Left alone: dir_read, memos_read (audience rule), `v2_directive_decide` (issuer or President).
This module contains the broken workflow in Found 1 and 2, so I suggest doing it before Secretariat.

## Module 5: Finance (largest; copy exactly, do not tidy)
The Class Mayor does not record money (v61): the Class Treasurer does. Rules below keep that.
| Capability | Holders (as today) | Replaces |
|---|---|---|
| `budget.manage` | treasurer, sails_president | budgets_all |
| `budget_request.prepare` | treasurer | fbr insert/update/delete (status limits stay), `v2_fbr_submit` |
| `budget_request.decide` | president | `v2_fbr_decide` (the "prepared by you" check stays) |
| `budget_request.file` | secretary | `v2_fbr_file` |
| `budget_request.release_cash` | treasurer | `v2_fbr_release` |
| `budget_request.delete` | sails_president | `v2_fbr_delete` |
| `liquidation.prepare` | treasurer | `v2_liq_submit` (Class Treasurer refused, as today) |
| `liquidation.decide` | president | `v2_liq_decide` |
| `liquidation.file` | secretary | `v2_liq_file` |
| `liquidation.audit` | auditor | `v2_liq_audit` |
| `liquidation.delete` | sails_president | `v2_liq_delete` |
| `funds_request.view` | treasurer, auditor, secretary, vp_internal, sails_president | fund_requests_read |
| `funds_request.answer` | treasurer | `v2_fund_answer` |
| `funds_request.verify` | auditor | `v2_fund_verify` |
| `funds_request.witness` | secretary, vp_internal | `v2_fund_witness` |
| `funds.overview` | president, vp_internal, vp_external | `v2_funds_overview` |
| `receipts.issue` | treasurer | `v2_entry_ack` |
| `receipts.view_requests` | treasurer, auditor | record_requests_read (treasurer part) |
| `receipts.answer_request` | treasurer | `v2_record_answer` (treasurer part) |
| `classask.send` | mayor | `v2_class_ask` |
| `classask.decide_funds` | treasurer, president | `v2_class_ask_decide` (funds kind) |
| `classask.decide_other` | vp_internal, president | `v2_class_ask_decide` (other kinds) |
| `classask.release` | treasurer, president | `v2_class_ask_release` |
| `classask.view_all` | vp_internal, president | casks_read, caphotos_read, caphotos_ins (role parts; own-row and funds-kind rules stay) |
| `classask.view_funds` | treasurer | casks_read, caphotos_read (funds kind) |
| `classreport.write` | mayor | `v2_class_report_build` |
| `classreport.review` | vp_internal, president | `v2_class_report_review`, creport_read (role part) |
| `treq.ask` | class_treasurer | `v2_treq_ask` |
| `treq.decide` | treasurer | `v2_treq_decide`, `v2_treq_revoke` |
| `treq.view_all` | president, treasurer, auditor, vp_internal | treq_read (the class officer's own-section part stays) |
| `batch.submit` | class_treasurer | `v2_batch_create` |
| `batch.verify` | treasurer | `v2_batch_verify` |
| `batch.countersign` | vp_internal | `v2_batch_sign` |
| `batch.return` | treasurer, vp_internal | `v2_batch_return` |
| `batch.view_all` | president, vp_internal, treasurer, auditor | batches_read (class officer part stays) |
| `charges.record` | treasurer, class_treasurer | charges insert/update (limited by `v2__unit_ok`) |
| `charges.delete` | mayor, treasurer, class_treasurer | charges_write_del |
| `charges.waive` | mayor, vp_internal, vp_external | `v2_waive_charge` |
| `charges.unwaive` | mayor | `v2_unwaive_charge` |
| `promises.manage` | mayor, treasurer, class_treasurer | promises_all |
| `entries.record` | class_treasurer | entries_insert |
| `entries.update` | mayor, treasurer, class_treasurer | entries_update |
| `entries.approve` | mayor | `v2_approve_entry` (second gate), `v2_entries_before` |
| `collections.confirm` | treasurer | `v2_confirm_collections` |
| `collections.handover` | class_treasurer | `v2_handover` |
| `collections.view_unconfirmed` | mayor, class_treasurer, treasurer, auditor, president | `v2_unconfirmed` |
| `finance.progress` | mayor, class_treasurer, treasurer, vp_internal, president | `v2_progress_figures` |
| `finance.budget_vs_actual` | president, vp_internal, vp_external, treasurer, auditor, mayor, class_treasurer | `v2_budget_vs_actual` |
| `month.close` | mayor | `v2_close_month`, `v2_close_period`, `v2_reopen_month` |
| `month.verify` | auditor, vp_internal, vp_external, treasurer, class_treasurer, mayor | `v2_verify_month` |
| `reminders.send` | mayor, vp_internal, vp_external, treasurer, class_treasurer, auditor | `v2_send_reminder`, `v2_reminder_roster`, `v2_reminder_status`, v2_reminders_read (role part) |
| `procurement.view` | president, vp_internal, vp_external, secretary, treasurer | proc_read, procphotos_read, `v2_proc_figures` |
| `procurement.post` | vp_internal | `v2_proc_post`, procphotos insert/delete |
| `procurement.remove` | vp_internal, president | `v2_proc_delete` |
| `settings.finance` | treasurer, sails_president | `v2_set_setting` (pay_note, expense_second_approval, auto_nudge) |

Null-role hole closed: `v2_class_ask`, `_ask_release`, `v2_class_report_build`, `_review`, `v2_confirm_collections`, `v2_entry_ack`, `v2_handover`, `v2_liq_submit`, `v2_batch_return`, `v2_budget_vs_actual`, `v2_funds_overview`, `v2_progress_figures`, `v2_unconfirmed`, `v2_proc_delete`, `v2_proc_figures`, `v2_proc_post`, `v2_approve_entry`, `v2_statement`.
Left alone: `v2_statement`'s "global or own section" logic, month-close arithmetic, the "a different officer must verify" rule, every row scope by section. Finance is last but one on purpose: each file will be tested with the same before/after money screens as the Treasurer and Class Treasurer see them.
The month and charge rules give the Class Mayor class-level powers inside their own section (`v2__unit_ok`, `v2__act_unit`). I copy them; whether a Class Mayor should still close months is a question for the Class Treasurer / Auditor review you already have open.

## Module 6: Profiles and roles (last)
| Capability | Holders (as today) | Replaces |
|---|---|---|
| `accounts.manage` | sails_president | `v2_profile_role_guard`, `v2_delete_account`, profiles_mayor_upd/del |
| `officers.link_any` | sails_president (v128, 1 Jan 2027: the VP Internal and the Class Mayor branch were removed) | `v2_link_officer`, `v2_unlink_officer` |
| `deputy.manage` | sails_president | `v2_deputy_set`, `v2_deputy_revoke`, deputy_read |
| `units.add_section` | sails_president, vp_internal | `v2_unit_add_section` |
| `members.manage` | mayor, vp_internal, vp_external, secretary | members write policies (limited by `v2__unit_ok`) |
| `members.pin_view` | mayor, vp_internal, vp_external, treasurer, class_treasurer, secretary, auditor, president | `v2_pin_members` |
| `members.pin_reset` | mayor, treasurer, class_treasurer, sails_president | `v2_reset_member_pin` |
| `signups.view` | mayor, vp_internal, vp_external, secretary, treasurer, class_treasurer, president | `v2_signup_status` |
| `settings.write` | sails_president | settings write policies, `v2_set_setting` (require_login) |
| `settings.duty` | vp_internal, vp_external, sails_president | `v2_set_setting` (duty keys) |
| `settings.public_names` | secretary, pio, sails_president | `v2_set_setting` (public_names) |
| `system.monitor` | vp_internal, vp_external, president | `v2_health`, `v2_login_stats`, `v2_security_overview`, `v2_watchdog_check`, `v2_backup_now`, `v2_guest_list`, `v2_officer_links`, `v2_review_officer_edit`, `v2_push_subscribe_staff` |
| `system.secrets` | sails_president | `v2_rotate_hook_secret` |
| `guest.manage` | sails_president | `v2_guest_create`, `v2_guest_revoke` |
| `audit.view` | auditor, vp_internal, vp_external | audit_read |
| `backup.view` | vp_internal, vp_external | backup log read |
| `roles.log_view` | president | adminlog_read, rlog_read |
| `help.log_view` | secretary, vp_internal, president | `v2_help_log_summary` |

Left alone: who may read whose profile (profiles_read mixes role and own-section rules and was just reworked in v103; the SAILS-wide clause moves to `org.see_all`), tickets (their roles come from `v2_ticket_roles(category)`, a data table), staff-only helpers (`v2_org_overview`, `v2_log_export`, `v2_sql_audit`, `v2_push_test`), and the rule inside the role guard that a SAILS President role can be given only when none exists.
Null-role hole closed: `v2_set_setting`, `v2_unit_add_section`.

## What I need from you
1. Approve each module's list, or tell me what to rename, merge or leave out. I'd go in this order: **Council and VP desk** (it has the broken approval), Secretariat, Events and scans, Finance, Profiles and roles.
2. Found 1 and 2: may I fix `v2_vp_guard` (President takes the "Mayor" place) and `v2_deleg_done` (President and the two VPs, no Class Mayor) as part of the Council and VP desk file? Both change what a role can do, so each needs your yes.
3. Found 4: is the VP External / VP Internal write split on the VP tables intended?

## Status (updated 21 Dec 2026)
- v106 (Council and VP desk capabilities, `v2_vp_guard` and `v2_deleg_done` fixes): APPLIED 20 Dec 2026. Live check: 30 capabilities, 71 role rows, 30 policies and 15 functions on `v2_can`; `v2_vp_guard` is the new version. Per-account check matches the rolled-back test.
- v106c (any officer can register a phone for alerts and send a test): APPLIED 20 Dec 2026.
- v106b (Class Mayor / VP review of officer profile changes): APPLIED 21 Dec 2026. Live check: 31 capabilities, 4 role rows, new function and read policy in place.
- Next, in the approved order: v107 Secretariat, v108 Events and scans, v109 Finance, v110 Profiles and roles.

## Draft status, 21 Dec 2026 (rolled-back tests run, nothing applied)
- v106d (finish the WITH CHECK clauses that v106 left on the old role lists): 90 comparisons (15 accounts x 6 checks), 0 differences.
- v107 (Secretariat on capabilities, 32 capabilities, 64 role rows, 13 policies, 35 functions): equivalence 1,440 comparisons (32 capabilities x 15 accounts, plain and with a VP Internal or the General Marshal as deputy), 0 differences from the old rules. Before/after 2,205 comparisons, 90 differences: all are the account with no role and the stale PIO account on 15 probes (14 functions; v2_record_answer is probed for both a Secretary and a Treasurer request), x 3 phases, now blocked. Reads on 10 tables and 5 write probes: 0 differences.

## Status (updated 21 Dec 2026, later)
- v106d and v107 APPLIED 21 Dec 2026. Live check after v107: 63 capabilities, 139 role rows, 35 functions and 13 policies on `v2_can`, 0 temporary test accounts left.
- Next in the approved order: v108 Events and scans, v109 Finance (the SAILS Treasurer clauses of `record_requests_read` and `v2_record_answer` move here), v110 Profiles and roles.
- Still open for the owner: should the President be able to read the trash (today only the Secretary can, though the President can restore and remove)?

## Draft status, 22 Dec 2026 (v108 Events and scans; rolled-back test run, nothing applied)
- v108 (8 capabilities, 26 role rows, 7 policies, 6 functions, plus the President reading the trash, approved by the owner on 21 Dec): equivalence 405 comparisons (9 capabilities x 15 accounts, plain and with a VP Internal or the General Marshal as deputy), 0 differences from the old rules (trash.read is compared with the new rule). Before/after 810 comparisons (18 probes x 15 accounts x 3 phases), 5 differences, all the intended one: the SAILS President, and an active deputy, now see the trash rows (0 -> 1). Functions, event and scan reads and writes: 0 differences. No account with no role gained or lost anything here (nothing to close in this module).
- Test: `supabase/tests/events_scans_matrix.sql`. Left after the run: 0 temporary accounts, live data untouched.

## Status (updated 22 Dec 2026)
- v108 APPLIED 22 Dec 2026. Live check: 71 capabilities, 166 role rows (8 new capabilities, 26 new role rows, plus President on trash.read), 7 policies and 6 functions on `v2_can`, 0 temporary test accounts left.
- Next in the approved order: v109 Finance (the SAILS Treasurer clauses of `record_requests_read` and `v2_record_answer` move here), v110 Profiles and roles, then the final cleanup of the retired `vice_mayor` and `sails` literals.


## Draft status, 22 Dec 2026 (v109 Finance; drafted, nothing applied)
- v109: 58 capabilities, 127 role rows, 23 policies, about 47 functions patched in place (`pg_temp.patchfn` reads each live definition, asserts the old permission line occurs the expected number of times, replaces only that line). Files: `supabase/v109_finance_capabilities.sql`, `supabase/tests/finance_matrix.sql`.
- Three capabilities are NOT in the owner-approved plan table, added because the old code had a gate the table did not name: `entries.second_approve` (first gate of `v2_approve_entry`: mayor, vp_internal, vp_external, secretary, treasurer), `finance.statement_all` (president, vp_internal, vp_external, treasurer, auditor), `finance.statement_section` (class_treasurer, mayor). Same people as today in every case.
- Rolled-back test, first full run: equivalence 2610 comparisons (58 capabilities x 15 accounts x plain / VP Internal deputy / General Marshal deputy), 0 differences from the old rules. Before/after 3825 comparisons, 138 differences, all "passed -> blocked" for exactly two accounts, an account with no role and the stale PIO account (idle over 30 days), 23 probes each x 3 phases. These are the null-role holes now closed (including `v2_fund_witness` and `v2_statement` SAILS-wide). No other account changed on any function, read or write probe.
- Known gap in that run: the two class-request seeds failed (`v2_class_asks.from_id` is NOT NULL and defaults to `auth.uid()`, which is empty inside the test), so the `v2_class_ask_decide` gate was not probed. The seed now supplies `from_id`; re-run pending. Capability equivalence for `classask.decide_funds` and `classask.decide_other` already shows 0 differences.

## Status (updated 22 Dec 2026, later)
- v109 APPLIED 22 Dec 2026 (owner approved "Approve v109" after the first full rolled-back test; the re-run with the fixed class-request seed had not completed because the connector prompt went unanswered, so the `v2_class_ask_decide` gate was verified only by capability equivalence and by checking the live definition). Live check: 129 capabilities, 293 role rows (58 new capabilities, 127 new role rows), 23 policies and 49 functions on `v2_can`, 0 temporary test accounts left. `v2_set_setting` still holds its other settings branches (President / VP / Secretary-PIO) on purpose.
- Next in the approved order: v110 Profiles and roles, then the final cleanup of the retired `vice_mayor` and `sails` literals.

## Status, 23 Dec 2026 (v110 Profiles and roles; APPLIED)
- v110: 19 capabilities (the 18 in the approved plan table plus `duty.manage`), 51 role rows, 13 policies, 29 functions patched in place (33 patches). Files: `supabase/v110_profiles_roles_capabilities.sql`, `supabase/tests/profiles_roles_matrix_a.sql` and `_b.sql`.
- The live gates match the plan table for all 18. Two items in the plan's list are NOT moved: `v2_push_subscribe_staff` (it lets any approved officer subscribe to alerts, so putting it under `system.monitor` would have taken that away from the other officers) and `v2_review_officer_edit` (already on `v2_can('officers.review_profile')`).
- `duty.manage` is new: `v2_duty_delete`, `v2_duty_save`, `v2_duty_remind_now` allow only the real President today. The three duty read functions use `settings.duty` (a VP or the real President, same people).
- Null-role holes closed: `v2_set_setting` (public_names), `v2_unit_add_section`, `v2_link_officer`, `v2_unlink_officer` (the last two also let a no-role account link or unlink any officer). Not probed live (rolled-back test still pending): `v2_backup_now` and `v2_rotate_hook_secret`.
- Rolled-back test, run 23 Dec 2026 in two halves (one script took over 2 minutes and the gateway cuts at about 2 minutes; the audit-trail read costs about 2 s per probe). Nothing saved; live check afterwards: 129 capabilities, 293 role rows, 0 temp accounts.
  - Half A (functions and equivalence): 855 capability comparisons (19 capabilities x 15 accounts x plain, VP Internal deputy, General Marshal deputy), 0 differ. Function before/after 1395 comparisons, 24 differ, all passed -> blocked, for exactly the no-role account and the idle PIO, on add section, link officer, unlink officer and set setting (public_names), in all three phases. Those are the intended null-role holes.
  - Half B (policy writes and reads): 726 comparisons, 14 differ. All 14 are row counts on `v2_deputy` and `v2_admin_log` that grew because the test itself names and ends deputies between phases (the counts differ by exactly the rows the test added). No write outcome differs; no other table read differs.
- v110 APPLIED 23 Dec 2026 (owner approved "Approve V110" after the two-half rolled-back test). Live check: 148 capabilities, 344 role rows (19 new capabilities, 51 new role rows), all 13 policies and all 29 functions now call `v2_can`, 0 temporary test accounts. Backup start and secret rotation were checked only by capability equivalence and the patch check, not probed live.
- Next: the final cleanup of the retired `vice_mayor` and `sails` literals (including `sails` in `v2_event_order`'s scanner list, the duty list role names, `v2_event_scan_del_guard`, `v2_my_scan_ok`, and error messages that name retired roles).

## Status, 23 Dec 2026 (v111 final cleanup of the retired role names; APPLIED)
- Files: `supabase/v111_retire_retired_roles.sql`, `supabase/tests/retire_literals_matrix.sql`.
- Owner answers: both VPs are SAILS officers and join the duty roster; the undone-duties alert goes to both VPs only; the two old duty rows on retired roles are switched off (kept).
- Rolled-back test: 315 comparisons, 9 differ, all the intended duty roster change (VPs added) for the President and both VPs. Storage gates and rows, profile rows and event rows identical for everyone. `v2__duty_notify` is checked by its patch only (running it would send real alerts).
- Still in the app code (not the database): `sails` and `vice_mayor` in some role lists in `src/app` (the `sails` fund key in `core.js` and `desk.js` is NOT a role and stays).
- v111 APPLIED 23 Dec 2026 (owner approved "Approve V111"). Live check: 148 capabilities, 344 role rows (unchanged, v111 adds none), 0 temp accounts, 0 active duty rows on retired roles (the 2 old rows kept, switched off), the word `vice_mayor` remains only in `v2_schema_marks` on purpose, 0 policies with a retired name, `v2_has_role` no longer has the Vice Mayor alias.
- Phase 2b (database side) is complete: v106 to v111. Next: the app code in `src/app` (role lists that still name `sails` or `vice_mayor`), then push when the owner says "push".
- App code 24 Dec 2026: the retired `sails` role was removed from 22 role lists in `src/app` (staff tabs, roles matrix, watch, attendance, follow-up). No account holds it, so nothing changes on screen. The `sails` fund key is not a role and stays. Build and 108 tests pass. Not yet on the live site (needs the owner's "push").

## Status, 25 Dec 2026 (v112 Class Mayor limits and profile visibility; APPLIED)
- Owner answers 24 Dec: deputy may be VP Internal, VP External or General Marshal (already true, no change); the Class Mayor must not read SAILS backups and documents; the Class Mayor and the Auditor see the VP and President profiles.
- Files: `supabase/v112_class_mayor_limits.sql`, `supabase/tests/class_mayor_limits_matrix.sql`. One new capability `records.read_files` (3 role rows); 4 storage rules and `profiles_read` changed.
- Rolled-back test: 480 comparisons, 68 differ, all intended, only the two Class Mayor accounts and the Auditor. Class Mayor loses backups (13 files), documents (1 file), uploads; gains 3 profile rows. Auditor gains 3 profile rows.
- v112 APPLIED 25 Dec 2026 (owner approved "Approve V112"). Live check: 149 capabilities, 347 role rows (1 new capability `records.read_files`, 3 role rows), the four storage rules now on capabilities with no Class Mayor, `profiles_read` lists both VPs and the President for the Class Mayor and the Auditor, 0 temp accounts, 0 test files.
- v113 APPLIED 25 Dec 2026 (owner: the SAILS President opens document and backup files; "Approve V113"). 2 role rows (`sails_president` on `records.read_files` and `backup.view`), no policy change. Live check (rolled-back read): President sees 12 backup files and 11 backup log rows like both VPs; Class Mayor, Auditor, PIO, Secretary and Treasurer see 0. Live now: 149 capabilities, 349 role rows. The rolled-back test for v113 did not complete (connector prompt unanswered); the owner approved without it. The app needs no change: the President Desk already has Documents (More) and the Backups tab.
- Pushed to origin/main 25 Dec 2026 (f366ea0): v106 to v112, the app role-list cleanup and these notes.


## Status, 27 Dec 2026 (v114 scan guard and v115 Treasurer closes months; APPLIED)
- Owner request 25 Dec: the database refuses scans when inspection is closed; the Class Mayor can no longer close months or waive charges; that is the SAILS Treasurer's work.
- Owner answers 26 Dec: the SAILS Treasurer alone opens, closes, reopens and waives; the Class Treasurer follows; VPs keep excusing students; only Scan and Inspect are refused when closed (Report a violation keeps working); a late sync is accepted if dated within that inspection (up to 2 days after closing).
- Files: `supabase/v114_scan_guard.sql`, `supabase/v115_treasurer_closes_months.sql`, `supabase/tests/scan_guard_treasurer_matrix.sql`.
- Rolled-back test (two runs, nothing saved). Scan guard: 303 comparisons, 99 differ. Open state: 0 differ. Closed state: every account that could scan before (marshal, General Marshal, both VPs, the Class Mayor account that can scan) is now refused with the inspection message; accounts that RLS already refused are still refused (the trigger runs first, so they see the inspection message). Grace state (closed yesterday): scan dated yesterday still accepted, dated today or 10 days ago refused. Report-source and no-user (server) inserts: 0 differ.
- v115: both Class Mayor accounts lose `month.close`, `charges.waive`, `charges.unwaive` and the five functions (close month, close period, reopen month, waive, undo excuse) go passed -> blocked; the SAILS Treasurer gains all three and the five functions go blocked -> passed. No other account differs. Deputies not tested in this run.
- App edits (built, 108 tests pass, not pushed): `watch.js` sends `source: 'report'` on the Report form; `treasury.js` shows Close period, Close month and Reopen only to the SAILS Treasurer; `balances.js` shows Excuse to the SAILS Treasurer and both VPs, Undo to the SAILS Treasurer.
- Rollout order: push the app first, then apply v114 (otherwise an old cached app's Report form would be refused while inspection is closed). v115 can go any time (the old app only shows buttons that the database then refuses).

## Status, 27 Dec 2026 (v116 PIN reset and v117 SAILS officers list; APPLIED)
- Owner 27 Dec: the Class Mayor must not reset PINs (Timon told students to ask him, and the database allowed it); and the student "Class" tab should become "SAILS" and list the SAILS officers with photos.
- v116 (`supabase/v116_pin_reset_sails_officers.sql`): `members.pin_reset` = sails_president, treasurer, vp_internal, vp_external. Class Mayor and Class Treasurer removed. Error text updated.
- v117 (`supabase/v117_public_sails_officers.sql`): new `v2_public_sails_officers()`; positions President, VP Internal, VP External, Secretary, Treasurer, Auditor, PIO, General Marshal (only real accounts; `.test` demo emails left out). Photos come from the officer's card in the Officers directory.
- Rolled-back test (`supabase/tests/pin_reset_sails_officers.sql`): both Class Mayor accounts and the Class Treasurer lose the capability; Class Mayor reset of a 1-Alpha student goes passed -> blocked; both VPs gain it (blocked -> passed); Treasurer and President unchanged. Cross-class not probed (only 1-Alpha has students); global roles pass any class by `v2__unit_ok`. List shows President, both VPs, Secretary, Treasurer, PIO (no real Auditor or General Marshal account yet); a linked card gives the photo.
- App (built, 108 tests pass): Students shows Reset PIN to the President, both VPs and the SAILS Treasurer (a row button for the Treasurer, who cannot edit students); Timon's student and officer PIN answers; Roles page rows (close month/period, waive, undo waiver, reset PIN) now match v115/v116; Supervise matrix row; public tab "Class" -> "SAILS" with the new list (falls back to the old list until v117 is applied).
- Rollout: apply v117 before or together with the push (the app falls back if not).
