# Suspend / reactivate accounts and last sign-in (v118)

Status: written and trialled (rolled back) on 28 Dec 2026. NOT applied until the owner says "Approve v118". The Accounts screen works without it (the Suspend button explains that v118 is missing; sign-in lines stay hidden).

Where: Accounts → Officers. Visible to the SAILS President only (the database checks again).

- **Suspend** keeps the account, role and history; the person has no access (`v2_role()` answers none). Optional reason, up to 200 letters.
- **Reactivate** gives the same role back, with no new approval.
- Refused: yourself, the SAILS President account, a Pending account (approve or reject those), and the last active Mayor.
- A suspended officer who opens the app sees "Account suspended" (not "expired"), and the page updates by itself after reactivation.
- Every suspend and reactivate is written to the admin log; the profile change is also in the audit trail.
- **Last active / last sign-in** per officer. Last active comes from live sessions and is newer than last sign-in because phones stay signed in. "quiet 60+ days" flags accounts nobody has used.
- Suspended officers disappear from the public SAILS officers list.

Not covered: students (QR and PIN), and the existing rule that a linked officer must type a PIN every 30 days.
Files: `supabase/v118_suspend_accounts.sql`, `supabase/tests/suspend_accounts_matrix.sql`, `src/app/acctlogic.js`, `src/app/views/accounts.js`, `src/app/views/staff.js`.
