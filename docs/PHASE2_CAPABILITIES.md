# Phase 2: capability layer and access tests (design, not applied)

Status: step 2a (`supabase/v101_capabilities.sql`) was applied to the live database on 12 Dec 2026 with the owner's approval, after a rolled-back trial.
It adds two empty tables (`v2_capabilities`, `v2_role_capabilities`) and the `v2_can()` function. Nothing reads them yet, so no role gained or lost anything.
Checked after applying: the tables are empty, row-level security is on, they have read policies only, `anon` cannot run `v2_can`, `authenticated` can.
Check file: `supabase/tests/capabilities_equivalence.sql`.
Equivalence trial, 12 Dec 2026 (rolled back, then confirmed that no extra account, capability or role row remained): four throwaway capabilities copying the Treasurer rule,
the VP rule, the President rule and the any-staff rule gave the same answer as the old rule for all 13 working roles (52 comparisons, 0 differences).
8 roles used the existing accounts; the Auditor, Class Treasurer, Class Secretary, General Marshal and Dept Marshal used temporary accounts that exist only inside that transaction.
The deputy path of the President check (a named VP Internal acting for the SAILS President) and the vacancy case (no SAILS President account) were checked separately the same way, rolled back: `v2_can` matched `v2_is_president()` in every case (see `docs/PHASE2B_MARSHAL_DISCIPLINE.md`).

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
Roles without a real account (Auditor, Class Treasurer, Class Secretary, General Marshal, Dept Marshal) are tested with temporary accounts created inside the same rolled-back transaction, so no extra privileged login exists in the live system. If you also want permanent demo logins for trying the screens by hand, that is a separate decision.

## Order of modules (smallest and clearest first)
Marshal and discipline → Secretariat (archives, desk receipts, office records) → Events and scans → Council and VP desk → Finance (largest; Treasurer, Class Treasurer, Auditor, funds, procurement) → profiles and roles last.
Finance goes late on purpose: it holds money, and the Class Mayor no longer records money (v61), so that rule must be copied exactly, not tidied.

## Risks and how they are handled
- Widening by accident (an alias copied to the wrong role): rows are explicit and the equivalence test compares every role with an account.
- Narrowing by accident: same test; plus the browser check of all 15 role menus used in Phase 1.
- A role with no account is untested: shown as NOT TESTED; get test accounts before that module.
- Permission changes are made by numbered files, applied by hand after review, each with undo notes, and not applied until you approve.

## What I need from you
1. Nothing is blocking 2b's first module. I would start with Marshal and discipline and show you the capability list for that module before any policy is changed.
2. The open policy questions from the assessment still stand, in particular whether to add a Super Administrator and who approves what; capabilities make those changes small, but they remain your decision.
