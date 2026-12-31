# Records retention (v127, Philippine Data Privacy Act)

**Rule (owner, 30 Dec 2026):** keep a former student's records for **2 years after they leave**, then review. **Nothing is removed on its own.** The SAILS President approves each batch by hand.

## What it does
- When a student is made **inactive**, the date is stored (`left_on`). Making them active again clears it.
- The **President** gets a reminder (history and push) **6 months and 3 months** before the first review date: *print the hard copies of all records and log it*. Sent at most once per stage in 60 days. The daily job `alpha28-retention-remind` runs at 08:00 Manila.
- System > **Records retention** (President only) shows: banner, **1. Hard copies** (tick what was printed: financial statements, students' statements of account, student records, violation records, other; note where they are kept), **2. Due for review** (tick students, write a note, type `REMOVE`, confirm), **Coming up in 6 months**, **History**, and an Excel list.
- **Approving a batch** (v2_retention_anonymize) replaces the name and student number with "Former student xxxx" / "ANON-…", clears the section, revokes the QR token, and removes the PIN, sign-in account, login history, push devices, access record, record requests, and the photos the student sent (tickets, ticket messages, excuse images). A log and audit entry are written.

## What stays
Money records, receipts, charges, violation records and evidence photos, and the ticket text. Only the student's personal details and the photos they sent go.

## Database rules (all enforced in v127)
- Only `retention.manage` (the real SAILS President) can see the review, log printed copies or approve. No one can write to the log directly.
- Approval is refused until a **printed** entry exists from the last 12 months.
- Only **inactive** students at least 24 months past `left_on`, not already anonymized. One ineligible student refuses the whole batch. A note is required.
- Ticket messages stay locked. The only exception: the President's approval may set a message **photo** to null while every other column is unchanged (`app.retention`).

## Files
`supabase/v127_records_retention.sql`, `supabase/tests/records_retention.sql` (rolled-back trial, 41+ checks), `src/app/retention.js` (+ `tests/retention.test.mjs`), `src/app/views/retention.js`.
The screen shows "Not switched on in the database yet (v127)" until v127 is applied.
