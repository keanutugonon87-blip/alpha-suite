# Gap audit: "SAILS '28 Complete Website Upgrade Blueprint" vs the live app (5 Dec 2026)

Read-only audit. No code or database changes were made. "Verified" means I read the code or queried the database; "not verified" means I did not open it.

## Already in place (verified)
- Grouped, collapsible side menu with icons, collapse state remembered, phone bottom bar with "More" (staff.js). Active item uses `aria-current`.
- Menu shows only tabs the role may use; access is also enforced server-side: 94 tables with RLS, role checks inside the SECURITY DEFINER functions.
- Student access: Request, then VP Internal, then President, then PIN setup (v80). "Needs me" filter, empty state "Nothing waiting for you", decision actor and time shown, revoke by the President.
- PINs: `v2_pin_login` and `v2_pin_setup` hash and throttle on the server. No plaintext PIN columns found.
- Audit logs: 8 log tables (audit_log, v2_admin_log, v2_audit, v2_role_log, v2_login_log, v2_help_log, v2_duty_log, v2_backup_log). No UPDATE or DELETE policy on the five audit tables I checked.
- Modules the blueprint lists: Today, Approvals, People/Officers/Students, Finance and fund requests, Help Desk, Archives and Documents, Inspection, Request log, System, Accounts, announcements, events, push alerts, monthly pack and statements.
- Reduced-motion rule, offline queue, English/Cebuano toggle, SAILS AI.

## Gaps (ranked)
1. **Tests for the blueprint's critical rules.** Only 4 test files (money, draft, markdown, AI modes). Nothing tests the approval order, the PIN-after-approval rule, or role vs forbidden action. Blueprint section 11 asks for exactly these.
2. **No staging copy.** One Supabase project and one GitHub Pages site. The blueprint requires rehearsal on a non-production copy before schema or security changes.
3. **Shared components.** Views build their own tables, badges and empty states. No common DataTable (sort, pagination), StatusBadge, PageHeader or ConfirmDialog. Long lists are cut with `slice` (audit view: 200 rows).
4. **Breadcrumbs and page headers.** Only Documents has breadcrumbs. Modules do not share a title + one-line purpose + primary action header.
5. **Global header.** No global search; no academic-year indicator. Bell alerts exist; the notification centre with read/unread is built (v121, 29 Dec 2026, see `docs/NOTIFICATION_CENTRE.md`). Global search (screens, students, officers) and the academic-year chip are built (29 Dec 2026, see `docs/HEADER_EXTRAS.md`; the year needs v122).
6. **Audit view.** Filters are 4 categories plus text. No date range, no user or module filter, no export log. Finance, document download and export events were not confirmed as logged (not verified).
7. **Visual system.** The app already has a dark navy-and-gold theme (it follows the device setting, `html[data-theme=dark]`) and a light one; the blueprint's navy-and-gold direction matches the dark look. Tokens are not named like the blueprint's (`--navy #0c1f5c`, `--sea`, `--brass`), and the blueprint asks for a light workspace with a dark shell, Inter, and 8-12 px radius. A token remap is cheap but touches every screen, so it needs the owner's palette approval.
8. **Dashboards.** Today and the President Desk have an action queue (`inbox.js`). KPI row per role, recent activity and calendar/agenda on Today were not verified.
9. **Accessibility.** Nav has labels and focus states; no automated check; dialog focus return not verified; table overflow on phones not verified.
10. **Account lifecycle.** Blueprint wants suspend/reactivate instead of delete, and an access review at officer turnover. Not verified; no turnover review screen found.
11. **Roles the blueprint names that the app lacks:** a "committee officer" role. Auditor exists.

## Blueprint section 13 decisions the owner must confirm
Official logo, motto and brand assets; exact permission boundaries; QR and PIN policy; approval matrix per request type; finance categories and retention; which modules are active vs legacy; data privacy and retention; target browsers; deployment owner.

## Suggested order (small, reversible, one at a time)
A. Tests for approval order, PIN gating and role matrix (no UI change). DONE for student access and PINs: `supabase/tests/access_rules.sql` (20 checks, rolled back, all passing 5 Dec). Still open: a role-by-role matrix for finance and records.
B. Shared components + PageHeader/breadcrumbs, applied first to Student access, Request log and Archives.
C. Audit view upgrade (date, user, module filters; export is logged).
D. DONE (6 Dec 2026), owner chose option 2: blueprint navy #101D35, gold #D6AD48, neutral workspace #F3F5F8, border #D9E0E8, text #1C2736/#536174, info #356EAA; kept Cinzel headings, Atkinson Hyperlegible body, round corners and the faint sea grid. Success/danger text darkened (#1E6F4D, #A63B3B) so status tags pass 4.5:1; dark theme retuned to match. Colours only: no layout, data or permission changes.
E. DONE as a release and rollback guide (`docs/RELEASE_AND_ROLLBACK.md`), no staging project: owner chose no new cost on 6 Dec 2026.

## Palette update (6 Dec 2026)
The owner asked for the SAILS crest colours instead of navy. Sampled from `assets/wolf-crest.png` and `sails-wordmark.jpg`: green `#017F20` (wordmark `#007918`), gold `#FED902`, black and white. Applied: deep green `#0A3D1B` for headings and the dark shell, brand green `#017F20` for links and selected items, gold `#FED902` for primary action buttons, warm off-white `#F6F8F2` workspace, green-tinted borders. Dark theme is a dark green. All text pairs checked at 4.5:1 or better. The Timon whale illustration is still blue.

## Design roles (6 Dec 2026)
Tokens now carry a job: `--brand` (structure, links), `--accent` (the one primary action, gold), `--shell` (deep green top bar and wide-screen side menu, gold hairline, crest on a white ring), `--success` (teal green, cooler than the brand), `--warning` (orange amber, apart from gold), `--danger`. Old names `--ok/--warn/--bad` are aliases. Status tags carry a word and a mark, not colour alone. Not yet done: Timon whale recolour, chart palette, per-screen pass on Treasury and Today.

Update: the Timon whale is now mint-teal (`#2DB48F`) with a deep green captain cap, in the helper, the button and the inline avatar icons. The 8-week collected/spent chart uses the brand green (`var(--brand)`, so it stays visible in dark) and a deeper gold; the emblem on the public pages, the receipt cards, the browser theme colour and the Excel export header were moved off blue. Still open: a per-screen check of Treasury and Today with real data.

## Section 6 progress
- 6.1 Student Access: student waiting screen already showed the steps (public.js). Reviewer cards now show a four-step timeline (Submitted, VP Internal, President, Approved), how long the request has waited, a flag after 3 days, and who acts next (`src/app/accessflow.js`, 5 tests). PIN set and first sign-in are not shown because the access list does not carry them; adding them needs a small SQL change (owner approval). No QR verification result beyond 'card scanned'; approval notes are not captured (only decline reasons).
- 6.2 to 6.10: not started.

## Security finding (6 Dec 2026), found while checking 6.3 and 6.10
Signed-in users can call internal helper functions directly. Proven with a rolled-back test: a random signed-in user got a valid QR token for a real student id from `v2__token_for`; `v2__admin_log` lets any signed-in user add audit lines. 70 `v2__*` helpers are executable by the `authenticated` role. Proposed fix: `supabase/v94_lock_internal_helpers.sql` locks 10 of them (none used by the site, by RLS policies or by column defaults; all their callers are SECURITY DEFINER). APPLIED on 6 Dec 2026 after owner approval; verified with a rolled-back test (guest PIN setup and login still work, audit triggers still fire, the attack calls are refused). The other ~60 helpers need a separate review because several are used inside RLS policies.
Also noted for 6.10: Accounts offers a permanent delete (`v2_delete_account`); the blueprint asks for suspend and reactivate. That needs a database change and an owner decision.
6.2 and 6.3: the President's Approvals pane already lists VP and Secretary items with waiting days; People has search and an Excel export. Exports are not written to the audit trail yet.

## Follow-up: remaining internal helpers (v95, APPLIED)

After v94, 42 more `v2__*` SECURITY DEFINER helpers were still callable by any signed-in account.
Review result:
- Kept executable (row-level security policies call them as the signed-in user): `v2__unit_ok`, `v2__marshal_sees`, `v2__my_unit`, `v2__memo_for`.
- Trigger functions and pure helpers left alone.
- Nothing in the website calls any of the 42 directly. The `student-auth` edge function uses the service role (`v2__account_for`, `v2__link_account`, `v2__touch_login`, `v2__guest_check`, `v2__guest_set_user`), and every other caller is a SECURITY DEFINER function or a pg_cron job, which run as the owner.
- `supabase/v95_lock_more_helpers.sql` revokes them (undo block included).
- Rolled-back trial: six officer roles and anonymous visitors still run their RPCs and read their tables; direct calls to `v2__setting` and `v2__who` are denied.
- Status: APPLIED live 6 Dec 2026. Afterwards only the 4 policy helpers, 7 trigger functions and 3 pure helpers remain executable by signed-in users; none by anon. Service-role calls (guest check, account lookup, PIN login) still work.

## Section 6.4 Today & Calendar: DONE (frontend only, no database change)

New **Calendar** tab for every officer role (Overview group, after Today): `src/app/views/calendar.js`, logic in `src/app/agenda.js`, tests in `tests/agenda.test.mjs` (15).
- Sources, each already limited by row-level security: approved / waiting / cancelled activities (`v2_coa`), attendance events (`v2_events`), your open directive deadlines, one-off duties with a deadline.
- List view (Today, Upcoming, Past) and Month view (Sunday first, multi-day items fill every day, tap a day for its items). Last view is remembered per device.
- Filters: type, when (today / upcoming / past), search, hide cancelled.
- Detail pop-up: type, date range, time, venue, set by / issued by, details, note, status, "Open in the app" for directives, events and duties.
- Dates are always Philippine time, whatever the phone's time zone is.
- If one source cannot load, the others still show with a notice.
- Not covered: committee filter and participation instructions (no such fields exist in the database), and recurring duties (those stay on the Today tab).

## Section 6.5 Finance & Fund Requests: frontend DONE, database step v96 APPLIED 6 Dec 2026

What already met the blueprint (checked, not changed): purpose, category, fund, activity date and itemised amount on the form; signatures at every step; only the President approves and never the one who prepared it; approved requests cannot be edited (database rule); every change is written to the audit trail; liquidation report with audit checks.

Built now (`src/app/fundtrail.js`, 12 tests; `src/app/views/requests.js`):
- **Four amounts kept apart**: Requested, Approved, Released, Liquidated (plus cash returned and "released but not accounted for"). A strip at the top of every approved or filed request, the full list in the print copy. Released shows "not tracked yet" (never 0) until v96 is applied. Liquidated counts only after the President approves the liquidation report.
- **Review queue**: each row now shows who prepared it, who it is waiting for and for how many days (Philippine calendar days). Mine first, then longest waiting; finished requests last.
- **Required fields before sending**: purpose, activity date, at least one item with quantity and cost. Drafts can still be partial.
- **Export CSV** for the SAILS Treasurer, Auditor, Secretary and the President: one row per request with all four amounts, stage, days waiting and Philippine dates. Untracked amounts stay empty. Each export is logged once v96 is applied.

`supabase/v96_fund_release_and_export_log.sql` (rolled-back trial passed, then APPLIED live; no releases or requests exist yet):
- `v2_fbr_releases`: append-only list of cash hand-overs. Only the SAILS Treasurer records one, only on an approved or filed request, never more than the approved total in all. Rows cannot be edited or deleted. Staff can read; visitors cannot. A request with released cash can no longer be deleted.
- `v2_log_export(what, rows)`: writes an "export" line to the admin log; staff only.

Supporting documents (done in the screen, database step v97 APPLIED 7 Dec 2026): up to 5 photos per request, stored small inside the request like receipts. `supabase/v97_request_attachments.sql` adds `attachments` and `attachment_count`, accepts only JPEG, PNG or WebP photos under a size limit, and the shared audit trigger now keeps only the number of attachments, never the pictures (rolled-back trial passed). Photos can only be changed while a request is a draft or returned. The list screen never loads the photos; they load when a request is opened. Until v97 is applied the screen simply hides the photo button.

## Section 6.6 Help Desk tickets: frontend DONE, database step v98 APPLIED 7 Dec 2026

The existing Help Desk (Timon, the built-in Q&A) and its question log stay as they are. What was missing was a way for a student to open a real request and follow the answer.

Built now (`src/app/tickets.js`, 12 tests; `src/app/views/tickets.js`; student screens in `src/app/views/public.js`):
- **Student**: Records tab → "Ask for help" (category, subject, description, optional photo; English and Bisaya) and "My help tickets" with status, the thread, reply and reopen. A ticket waiting for the student shows "need your reply".
- **Officers**: new **Tickets** tab (Admin group; Secretary, VP Internal, Treasurer, President). Queue sorted by who must act (mine first, oldest wait first, waiting next, resolved last), overdue flag after 3 days, filters by status, kind and search. Ticket pop-up: thread, reply with "mark it In progress / Waiting for student", photo, take it myself, hand to another officer who handles that kind, resolve with a note the student sees.
- Who handles what: Access or PIN → VP Internal, Secretary; Payments and receipts → Treasurer; Records and documents → Secretary; Attendance or discipline → VP Internal; Website problem and Something else → Secretary, VP Internal. The President sees all. The same list is in `v2_ticket_roles` (SQL) and `tickets.js`; change both together.
- The officers' inbox "Needs you" counts tickets waiting for an answer.
- The queue never loads photos; a photo loads only when a ticket is opened.
- Until v98 is run: the student button still shows and explains that tickets are not switched on; the officers' tab says to run v98; the inbox shows nothing.

`supabase/v98_help_desk_tickets.sql` (rolled-back trial passed on the live database, nothing applied): tickets and messages tables; officers read only their own categories through row-level security; students and officers write only through checked functions; messages cannot be edited or deleted; a student has at most 5 unresolved tickets and 3 new tickets a day; photos are JPEG/PNG/WebP up to about 450 KB and are left out of the audit trail; a ticket resolved more than 14 days ago cannot be reopened by reply. Undo block at the bottom of the file.
Trial result: treasurer saw 1 ticket, secretary 2, VP Internal 1, President 3; an anonymous visitor and another student could not read or answer someone else's ticket; direct inserts, updates and message deletes were refused; reopening after resolve worked; deleting a ticket removed its messages.
Status: APPLIED live 7 Dec 2026. Checked afterwards: both tables have row-level security on and are empty; only SELECT is granted to signed-in officers (nothing to anonymous visitors); the student functions run for students and anonymous token holders, the officer functions only for signed-in accounts, and the internal helper `v2__ticket_staff` for nobody.

v97 (fund request supporting documents): APPLIED live 7 Dec 2026. Checked afterwards: the `attachments` and `attachment_count` columns and the guard trigger exist, the audit function swaps a photo list for its count, and no fund request exists yet.

## Section 6.7 Archives and Documents: frontend DONE, database step v99 APPLIED 7 Dec 2026

What the blueprint asks and where it stands:
- **Categories**: already there (minutes, resolution, CBL, membership, election, plan, accomplishment, financial, inventory, other). "Memoranda" and "forms" are not categories yet; adding them is a one-line database change plus the list in `archivefilter.js` and `archives.js`, to do once the organization's real list is confirmed.
- **Search** (done, `src/app/archivefilter.js`, 7 tests): officers search title, reference number, kind, owner and text, and filter by kind, year and owner; every word typed must match. The students' Documents tab has search, kind and year too. Tags: there is no tag field, so none were added.
- **Upload metadata** (done): each open document shows a Details panel: reference, kind, date, format (text and/or link, showing only the site name), status, who added it and when, last changed, who reviewed it and when, who approved it and when (or who returned it).
- **Version history** (done in the screen, needs v99): "History of changes" lists who created, edited (which parts), sent, reviewed, approved, returned or took down the document, and when. It reads the existing audit trail through `v2_archive_history(p_id)`, which only the Secretary, VP Internal and President can run and which never returns the text itself. Rolled-back trial on the live database: 7 audit rows gave 7 history events in the right order, a Treasurer, an anonymous visitor and an unknown id were refused, and the output contained no document text. Without v99 the button says it needs the SQL.
- **File preview and download permissions**: documents are text or an https link (no uploaded files), so there is nothing to preview or download here. Who can read what is unchanged: students and officers read published documents; drafts stay with the Secretary, VP Internal and President.
- **Retention and deletion**: no new delete or retention action was added, as the blueprint requires approval first. The existing rule stays: only the Secretary can delete, and only a draft or returned document.

`supabase/v99_archive_history.sql`: one read-only function, with an undo line at the bottom.
Status: v99 APPLIED live 7 Dec 2026. Checked afterwards: the function exists, runs as its owner, signed-in accounts can call it (the function itself refuses anyone but the Secretary, VP Internal and President) and anonymous visitors cannot.

## Section 6.8 Inspection and Compliance: reports and finding follow-up DONE (v100 APPLIED); checklist per inspection DONE (v120 APPLIED)

What "Inspection" is in this app: the SAILS General Marshal opens an inspection, Class and SAILS Marshals scan students' QR cards and record violations against the 17 standards (uniform, grooming and so on), then each finding goes through approval, a resolve request, VP approval and resolved. Open and close, current violators, history and fines were already built.

**Reports** (no database change; `src/app/inspreport.js`, 9 tests; **Reports** tab in the Inspection monitor, shown to the President, Class Mayor and the Watch screen's Inspection tab):
- One report per inspection: when it ran and for how long, who opened and closed it, findings, students, how many are resolved, and how it compares with the previous inspection (not shown while it is still open).
- Tap a report for findings by requirement, by classroom, and by corrective-action stage (Open, Resolve requested, Waiting for the VP, Resolved), plus violations still waiting for approval or rejected (not counted as findings), accepted excuses and findings past their due date.
- Excel per inspection (Summary, By classroom, Findings sheets; the Findings sheet now also has the note, the person who must clear it and the date), and each export is written to the request log through `v2_log_export` (v96).
- A violation counts toward the inspection that was open when it was recorded. Live data note: the only inspection so far (the sample, 8 to 30 Nov) covers 10 of the 87 violations, because inspections were only tracked from v58. The other 77 show as "Not tied to an inspection". Inspections from now on are tied automatically, because Marshals can scan only while one is open.

**Follow-up on a finding** (v100, `supabase/v100_violation_followup.sql`, `src/app/followup.js` with 9 tests, `src/app/views/followup.js`):
- v100 did not exist as a file before this step; it was only the proposal that stood here. It was written from that proposal, trialled on the live database inside a transaction that was rolled back, then applied on 8 Dec 2026.
- **One change from the proposal:** evidence photos are not a column on `v2_violations`. They live in their own table, `v2_violation_photos` (up to 3 per violation, JPEG, PNG or WebP, 450 KB each). Reason: the violation list is read all the time and a photo column would make every read heavy. The table also makes a photo permanent: nobody can edit or delete one (only the whole violation being deleted removes them), and each shows who added it and when. Photos are left out of the audit trail; the fact that one was added is recorded.
- **Note** (300 letters): written by anyone who can already edit violations (Class Mayor, VP, Marshals, General Marshal), on open findings.
- **Who must clear it and by when:** only the Class Mayor, SAILS General Marshal and SAILS VP Internal can set it, only while the finding is open. The name comes from the officer's profile and cannot be typed in, and the date cannot be in the past. The database enforces this, not just the screen.
- **Screens:** the scan flow and "+ Report" have an optional note and photo; every row in the Watch ledger has a **Follow-up** button; overdue findings are tagged in the ledger, listed first in the Inspection monitor's "Current violators" and counted in each report. If there is no signal when a Marshal submits, the note is saved with the report and the photo is skipped with a message (the photo can be added later from Follow-up).
- **Known limit, needs your decision:** the SAILS President can read violations but, under the existing database rules, cannot change them, so the President's Follow-up screen is read-only and the President cannot set a responsible person. Giving the President that power would take one more small database function (v101: an assign function that changes only the responsible person and date, and nothing else on the violation). Not built, because it is a database change.
- Checked: two rolled-back trials (who may assign, forged names, unknown officer, past date, closed finding, status changes keep the assignment, note over 300, 3-photo limit, wrong file type, edit and delete refused, anonymous refused, audit has no photo), then the screens on phone and desktop in light and dark with mock data.

**Checklist per inspection** is built and is live with the database update `supabase/v120_inspection_checklist.sql` (**applied 29 Dec 2026**). See `docs/INSPECTION_CHECKLIST.md`.

## Section 6.9 Request Logs & Audit Trail: filters, paging and export DONE (no database change); richer context needs your decision

Already met before this step (checked): the President's Audit trail lists who did what and when, with date range, person, group and text filters; it is read-only in the screen, and the five audit tables have no update or delete rule for ordinary users; only the President (and, for the Request log, the Secretary and VP Internal) can open it. Photos and old/new row contents are never loaded into this screen.

Built now (`src/app/auditfilter.js`, 11 tests; `src/app/views/audit.js`):
- **Module filter** (Violations, Money entries, Students, Accounts, Fund requests, Archives, Help desk, Inspections and so on) and **Action filter** (Created, Changed, Deleted, Access decisions, Other). Both combine with the date, person, group and search filters, and the module name is searchable.
- **"Show 100 more"** replaces the old hard cap of 200 entries; the screen now loads up to 600 record changes and 300 admin and role entries.
- **Excel export** of exactly what the filters show (when, by, module, what happened, detail); every export is itself written to the request log (`v2_log_export`).

Not built, needs your decision because it needs a database function (same pattern as v99): the blueprint also asks for the *target record* and *outcome/context* of each entry (for example "violation: status pending to resolved", or which fields of a student record changed). The screen cannot show that today because it deliberately never reads the old and new row contents, which can hold personal data. A small read-only function (proposed name v101 or later) could return only safe context (status before and after, names of the fields that changed) to the President. Tell me if you want it.

## Section 6.10 System & Account Management: review and safer sensitive actions DONE (no database change); suspend and last sign-in need your decision

Already met before this step (checked): new sign-ups start as "Pending" with no access until the President approves them and picks a role; only the President approves accounts and the database blocks anyone else; a role change asks for confirmation; every change to accounts and settings lands in the audit trail; backups, health checks and the officer handover list exist; settings are changed only through a database function that checks who is asking.

Built now (`src/app/acctlogic.js`, 4 tests; `src/app/views/accounts.js`, `src/app/views/system.js`):
- **Roles tab** in Accounts: every role, what it can do, and who holds it (including roles nobody holds), so access can be reviewed at a glance and the officer list matches what you expect after a handover.
- **Role history** on each officer ("role history" link): who approved the account, and every later role change with the date.
- **Erasing an account now asks you to type the person's full name** before the Delete button works. Rejecting a request that was never approved keeps the simple confirmation.
- **Recent setting changes** (System, Mayor only): the last 8 changes to settings, showing the setting's name, who changed it and when, never its value.
- **Changing the second-approval amount now asks for confirmation**, and warns when turning it off.

Needs your decision (database change, not built):
- **Suspend and reactivate instead of erasing.** Today the only way to stop an account is to delete it, which erases the login for good. A safe suspend needs a status on each account, and the access checks used by every screen (`v2_role()`) would treat a suspended account as having no role, so the person keeps their history but cannot see or do anything. Reactivating restores the previous role. It touches the function every other rule depends on, so it needs a rolled-back trial like v100 and your approval before it is applied.
- **Last sign-in time per officer.** The site cannot read it today; it needs a small read-only function for the President.
- Both could go in one step. Tell me if you want them.



## Legacy qr-token function (found and retired 11 Dec 2026)
Phase 0 of the overhaul (read-only) found that the live edge function `qr-token` (version 8) was not in the repository. Its source is now saved at `supabase/functions/qr-token/index.ts`, marked legacy.
- It belongs to the first "Alpha Treasury" system. It reads and writes the first-generation tables `students`, `officer_roles`, `transactions` and `audit_log`, and calls `next_receipt_number` and `log_collection`.
- The current app never calls it (searched `src`, `index.html`, the old `alpha-*.html` pages, docs and scripts).
- Those tables still hold data (11 Dec 2026): students 30, transactions 20, officer_roles 1, audit_log 146, shared_data 11, dues_config 1.
- It is deployed with gateway JWT verification off and CORS open to any origin. It checks the bearer token itself, and a caller must hold a row in `officer_roles` with role treasurer, admin or mayor to issue, re-issue or collect.
- **Retired on 11 Dec 2026 at the owner's request.** The legacy tables were exported first (30 students, 20 transactions, 1 officer role, 146 audit rows, 1 dues setting, 11 shared-data rows) to a private file handed to the owner; it is not in the repository because it holds student records. The live function (version 9) is now a stub that answers 410. The original source is kept at `supabase/retired/qr-token/index.ts`.
- To undo: deploy `supabase/retired/qr-token/index.ts` as the function `qr-token` with gateway JWT check off, as before.
- Not done, still open: the legacy tables stay in place and untouched (students, transactions, officer_roles, audit_log, dues_*, one_time_dues*, shared_data). Moving them to an archive schema or dropping them is a separate decision.
- Note: the current QR cards are not affected. They are built and checked by `v2_member_token` and `v2_resolve_token`.
