# Phase 2: capability layer and access tests (design, not applied)

Status: design and draft SQL. Nothing is applied to the database.
Trial run 12 Dec 2026 (approved by the owner), inside a transaction that was rolled back, then confirmed that no table or function was left behind:
the draft created cleanly; three throwaway capabilities copying the Treasurer rule, the VP rule and the President rule matched the old rules
(`v2_has_role('treasurer')`, `v2_has_role('vice_mayor')`, `v2_is_president()`) for every one of the 8 roles that have an account (40 comparisons, 0 differences);
an unknown or empty capability gave false for all of them; `anon` cannot run `v2_can`, `authenticated` can; the new tables have read policies only (no write policy).
Not covered by the trial: the Auditor, Class Treasurer, Class Secretary, General Marshal and Dept Marshal (no accounts), and the deputy path of the President check (no deputy was active).
Files: `supabase/drafts/p2a_capabilities_DRAFT.sql` (structure), `supabase/tests/capabilities_equivalence.sql` (rolled-back check).

## Why
Who may do what is written in the database in about 130 places, each with its own list of roles. That is secure but hard to review
and hard to change safely: "what can the Auditor do?" means reading every policy and function. A capability layer puts those answers
in one readable table, so a rule change is one row and a test, and new modules (committees, officer terms, student concerns) are
built on named capabilities from the start.

## What exists today (read from the live database, 12 Dec 2026)
- 168 row-level-security policies. 131 mention a role or the President check; 35 are owner-only. The role-based ones fall into 46 distinct combinations of
  (role list, President allowed, staff-only), counting "President only" and "any staff" as combinations, so the first pass needs on the order of 46 capabilities, not hundreds.
- 330 functions, 172 with some role check. The functions that call `v2_has_role` (46 of them) use 14 distinct role lists. Function bodies that check the role another way have not been counted yet.
- Three helpers carry the rules: `v2_has_role(roles…)`, `v2_role()` and `v2_is_president()` / `v2_is_staff()`.
- `v2_has_role` has two aliases built in: the VPs count as the old Vice Mayor, and the Class Treasurer counts as the Treasurer.
  `vice_mayor` still appears 47 times and `sails` 10 times in policy text. `sails` matches nobody (that role was removed); `vice_mayor` means "VP Internal or VP External".
- `v2_role()` returns nothing for a student account that has not signed in for 30 days, so those accounts hold no capability.

## Design
1. **Two tables** (`v2_capabilities`, `v2_role_capabilities`). A capability is named `module.action`, for example `discipline.record`. A row says a role holds it.
   Rows are explicit: where today's rules use an alias, the seed writes one row per role, so the table shows exactly what applies. `president` is a pseudo-role for "the SAILS President or an active deputy".
2. **One function** `v2_can('discipline.record')`, true when the signed-in account's role holds it. It reuses `v2_role()` and `v2_is_president()`, so the 30-day rule and deputy rules are inherited, not re-written.
3. **No behaviour change in 2a.** Applying the draft creates tables and a function that nothing uses. No role can gain or lose anything.
4. **One module at a time in 2b.** For each module: list its policies and functions, write the capability rows, replace `v2_has_role(...)` with `v2_can(...)` in those policies only, add the old rule to the equivalence test, run it. A module is done only when the test shows PASS for every role that has an account.
5. **The screens follow.** The app's menus already use their own role lists. Once a module is on capabilities, the screen asks the same question (a small `can('discipline.record')` helper fed by one read of the role's capabilities), so menu and database cannot disagree.
6. **Cleanup last.** After every module is moved, remove the `vice_mayor` and `sails` literals and the alias lines from `v2_has_role`.

## The access test
`supabase/tests/capabilities_equivalence.sql` follows the style of `access_rules.sql`: one transaction, always ends in an exception, nothing is saved. For each capability it lists the old rule as SQL and, signed in as each role that has an account, compares `v2_can(...)` with that old rule. Mismatches are printed as FAIL. Roles without an account are printed as NOT TESTED, never as passed.
Gap to close first: only 8 of the 13 working roles have an account today (no Auditor, Class Treasurer, Class Secretary, General Marshal or Dept Marshal). Those need test accounts, or the test has to simulate the role inside the transaction; the second option is possible but I have not checked that the guard triggers on `v2_profiles` allow it.

## Order of modules (smallest and clearest first)
Marshal and discipline → Secretariat (archives, desk receipts, office records) → Events and scans → Council and VP desk → Finance (largest; Treasurer, Class Treasurer, Auditor, funds, procurement) → profiles and roles last.
Finance goes late on purpose: it holds money, and the Class Mayor no longer records money (v61), so that rule must be copied exactly, not tidied.

## Risks and how they are handled
- Widening by accident (an alias copied to the wrong role): rows are explicit and the equivalence test compares every role with an account.
- Narrowing by accident: same test; plus the browser check of all 15 role menus used in Phase 1.
- A role with no account is untested: shown as NOT TESTED; get test accounts before that module.
- Permission changes are made by numbered files, applied by hand after review, each with undo notes, and not applied until you approve.

## What I need from you
1. Approval to run the 2a draft inside a rolled-back transaction first (creates the tables, runs a check, then discards everything). Then, separately, approval to apply it for real.
2. A decision on test accounts for the five roles that have none.
3. The open policy questions from the assessment still stand, in particular whether to add a Super Administrator and who approves what; capabilities make those changes small, but they remain your decision.
