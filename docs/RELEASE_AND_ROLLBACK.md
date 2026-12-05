# Release and rollback guide (no staging project)

Decision (6 Dec 2026): no staging project or Supabase branch. Reason: a branch bills by the hour, and the project's recorded migration history holds only the first 19 migrations; most of `supabase/v3` to `v93` were applied by hand, so a branch would not match production. Safety comes from the steps below instead. Revisit if the app grows or more people deploy.

## What protects the data today (verified 6 Dec 2026)
- Weekly backup by pg_cron (`alpha28-weekly-backup`, Sunday 19:00 UTC = Monday 3 AM Manila) into the private `v2-backups` bucket. 9 files held, newest 29 Nov 19:00 UTC; the function keeps the newest 12. A "Back up now" button also exists.
- The backup is DATA ONLY. It leaves out PINs, login secrets, push keys, guest codes, logs and inline photos. The database structure (tables, functions, policies) lives in the repo as `supabase/v*.sql`.
- `scripts/restore-backup.mjs` compares a backup file with the live data and, only with `--apply`, upserts missing or changed rows. It never deletes and never touches the audit log.
- Every website release is a git commit; GitHub Pages serves `main`, so a bad site release is undone with `git revert <commit>` and a push.
- Edge functions: Supabase keeps versions; a bad function is redeployed from the last good file in `supabase/functions/`.

## Before any change
1. Website only: `npm run build` and `npm test` must pass. Look at the screen at phone width.
2. Anything that touches the database or a function:
   - Press "Back up now" (or confirm a backup exists from the last 7 days) and note the file name.
   - Write the change as a new numbered file in `supabase/` (never edit an applied file). Include how to undo it at the top of the file.
   - Rehearse it inside a transaction that ends in an error so nothing is saved (see `supabase/tests/access_rules.sql` for the pattern). Run `supabase/tests/access_rules.sql` again after changes that touch access, PINs or roles; all 20 lines must match the EXPECTED list in the file.
   - Check the advisors (Supabase Advisors) before and after; no new errors.
3. Get the owner's explicit approval before applying SQL, deploying a function, or changing a secret.

## Releasing
1. Commit locally. Push only when the owner says "push".
2. After Pages rebuilds (1 to 2 minutes), hard refresh once (the app caches files for offline use) and test: sign in, open the changed screen, open a deep link such as `#/staff/access`, sign out.
3. For a database or function change: apply, then re-run the rule checks and one real action by the right officer.
4. Watch Supabase logs for errors for the next day.

## Rollback
| What broke | Undo |
|---|---|
| Website screen | `git revert <commit>`, build, push. Tell users to refresh once. |
| Edge function | Redeploy the previous file from git history with Verify JWT as before. |
| A SQL change | Run the undo written at the top of that SQL file. If data was changed, run `restore-backup.mjs` in look-only mode with the pre-change backup, review, then `--apply` for the named tables. |
| Wrong or missing rows | `restore-backup.mjs <file> --tables name` (look first, then `--apply`). |

## Known gaps (to confirm with the owner)
- No backup of database structure; the repo SQL files are the only copy. Keep every applied change as a file.
- Backups leave out PINs: after a full data loss, students would need new PINs.
- No automatic test of a restore. Do one look-only run of the restore script against the newest backup each term.
- Schema changes are not recorded in Supabase's migration history; this guide's numbered SQL files are the record.
