# Post-event report (Blueprint v3, commitment C4 Transparency)

Where: Fund requests → open a request → Liquidation → **Post-event report** (shown once a liquidation report has been sent).

What it shows (totals only): approved, spent, not spent or over, cash returned, spending by category (count and total), how many expenses have a receipt, audit opinion if any, and optionally attendance as counts (scanned in, of active members).

What it never shows: who was paid, who paid, who was fined, who was absent, individual amounts, the Treasurer's remarks, bank or account details. Tests check this.

Rules:
- Built from the fund request and its liquidation. No database change.
- Events (attendance) are not linked to money in the database, so the preparer picks an attendance event from those within 3 days of the activity date (same day is preselected). Without a pick, attendance is left out.
- A liquidation that the President has not approved gives a report marked DRAFT.
- It is a staff screen with a printout. Whether it may be posted publicly or only to members is an Adviser ruling (blueprint C4, ◐ Gap). Nothing is published automatically.
- Logic: `src/app/eventreport.js`, tests: `tests/eventreport.test.mjs`.
