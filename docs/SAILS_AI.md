# SAILS AI: audit, design and release notes

Status: built locally and tested; NOT deployed. Nothing below has run against the live AI or live database yet.

## 1. Audit (verified 2026-12-05)
- Frontend: static ES-module app bundled by esbuild (`build.mjs` -> `assets/build`, plus generated `sw.js`), hash routing (`#/staff/<tab>`), roles and tabs in `src/app/views/staff.js`, GitHub Pages serves the committed build.
- Backend: Supabase project `gxwgkbplscsduscoeoph`. 94 public tables, all with RLS (163 policies); 305 SECURITY DEFINER functions; 3 storage buckets (`v2-receipts`, `v2-backups`, `v2-docs`). DB roles: sails_president, mayor, secretary, treasurer, vp_internal, vp_external, pio, marshall.
- Edge functions: student-auth, drive-sync, weekly-backup, notify-announcement, help-ai (public Timon), and the new sails-ai.
- Secrets: no provider keys, service-role keys or private keys in the repo or in the built assets (scanned; values never printed). The only client key is the publishable Supabase key, which is meant to be public.
- Tests: `npm test` (node --test), 18 passing, including the new ones. Build: `npm run build`.
- Security advisors: leaked-password protection is off (enable in Supabase Auth); advisors also flag executable SECURITY DEFINER functions (by design here, each checks roles internally); one table has RLS with no policy (info only).
- Finding: the public Timon endpoint (`help-ai`) takes `role` and `audience` from the browser. It reads no private data, so this is not a leak, but it is why SAILS AI is a separate endpoint that reads the role from the database.

## 2. Owner decisions applied (Dec 5)
1. Access: officers by desk, mode map in `supabase/functions/sails-ai/index.ts` (`ROLE_MODES`), checked server-side and by a test.
2. History: on the device only (localStorage per user), deletable in the app. Nothing new stored in the database.
3. Records: public facts plus the officer's own permitted desk items (Secretary, Mayor and SAILS President see titles, refs and statuses of non-confidential Secretary records, read through their own session so RLS decides; record text is never sent).
4. Provider: Gemini free tier. Free-tier text may be used by Google, so no student data, balances or discipline records are sent.

## 3. Architecture
- `sails-ai` edge function, Verify JWT ON. Flow: validate session -> role from `v2_profiles` -> mode must be allowed for the role -> per-user daily quota (40) and per-minute limit -> build context (public facts, guide text, own records via the user's session) -> Gemini -> answer plus `sources` for provenance.
- Read and prepare only: no table writes in the function (a test enforces this). Quota counters use the existing `v2_help_ai_hit`.
- Client: `src/app/views/ai.js` (SAILS AI tab; chats and mode chips, loading, retry and error states, provenance chips, keyboard and focus support), `src/app/md.js` (escapes everything, then renders lists and tables), styles in `styles.css`.
- Prompt-injection: blocks and pasted text are declared data; titles are stripped to one line; output is escaped (tested).

## 4. Files changed
New: `supabase/functions/sails-ai/index.ts`, `src/app/views/ai.js`, `src/app/md.js`, `tests/md.test.mjs`, `tests/ai-modes.test.mjs`, `docs/SAILS_AI.md`. Edited: `src/app/views/staff.js` (SAILS AI tab, icon, hub and group entries), `src/app/helpdesk.js` (exports `guideFor`), `src/app/styles.css`, regenerated build output.

## 5. Database changes
None. No migration is needed for this release.

## 6. Owner steps before it works
1. Approve deploying `sails-ai` (Verify JWT ON). The function reuses the existing `GEMINI_API_KEY` secret; no new secret is needed.
2. Approve pushing to GitHub so Pages serves the new screen.
3. Enable leaked-password protection in Supabase Auth.

## 7. Known limits and next steps
- Treasury Analyst sees only the public treasury summary; Records Assistant covers Secretary records only. More sources (own-desk waiting items, period detail for money officers) each need a role-filtered query and a test.
- No server-side conversation storage, so no cross-device history. Add `ai_conversations` with RLS and a retention rule only if wanted.
- No server-side audit events for AI questions yet: only usage counts are kept. Add minimal audit rows before any write action is enabled.
- Write actions: SAILS AI has none. Separately, Timon's "Save draft + make Google Doc" card (already built) inserts a Secretary record as the signed-in officer through RLS after an explicit tap; `v2_office_records` already has audit triggers.
- Free-tier Gemini has small daily quotas; move to a paid key for heavier use.
- Deployment verification on the real Pages URL (deep link and refresh) is still to do after the push.
