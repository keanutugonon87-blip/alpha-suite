# SAILS ’28 (Batch 28, PIT-COMED)

One app, one address: https://keanutugonon87-blip.github.io/alpha-suite/

A static single-page app (vanilla JavaScript, bundled by esbuild) on GitHub Pages, with Supabase as the whole backend.

## Routes (hash-based, so refresh works on GitHub Pages)
- `#/` public page: class fund, standing board, officers, announcements, student sign-in.
- `#/staff/<tab>` officer and student-officer app. The tabs a person sees depend on their role (`src/app/views/staff.js`).
- `#/receipt/<code>` and `#/legacy/<code>` public receipt verification (the receipt QR opens these).
- `#/welcome` preview of the student welcome screen.

## Backend
Supabase project `gxwgkbplscsduscoeoph`.
- Tables are `v2_*` with row-level security on every table; role checks live in the policies and in `SECURITY DEFINER` functions.
- Officers sign in with Supabase Auth; students use a PIN or QR through the `student-auth` function after approval.
- Edge functions in `supabase/functions/`: `student-auth`, `sails-ai`, `help-ai`, `drive-sync`, `notify-announcement`, `weekly-backup`. `qr-token` was retired on 11 Dec 2026 and now answers 410; its old source is in `supabase/retired/`.
- Database changes are numbered files in `supabase/` (v3 to v101). Each is applied by hand after review, and carries undo notes.
- No service-role key or other secret belongs in `src/`. The Supabase publishable key in `src/app/core.js` is meant to be public.

## Develop
```
npm install
npm run build     # bundles src/app -> assets/build/*.js|css and rewrites index.html and sw.js
npm test          # node --test tests/*.test.mjs
```
Commit the build output; GitHub Pages serves the repository as it is. Hashed filenames mean browsers never serve stale code.

## More
- `docs/RELEASE_AND_ROLLBACK.md` how to release and how to go back.
- `docs/WEBSITE_UPGRADE_GAP_AUDIT.md` audit notes and open owner decisions.
- `docs/SAILS_AI.md` the AI helper.
- `supabase/tests/access_rules.sql` rolled-back checks for student access rules.
- `docs/PHASE2_CAPABILITIES.md` design for the capability layer (draft only, in `supabase/drafts/`; not applied).
