# Notification centre (v121)

Status: built and **applied 29 Dec 2026** (owner: "Approve V121"). Trial: rolled back, passed.

## What it does
- The 🔔 in the header now opens a notification centre: what was sent to you, newest first, grouped by day (Philippine time), unread in bold with a red dot. A small number on the bell shows how many are unread.
- Tap an unread item to mark it read, or use **Mark all read**. **Alert settings** (the old bell screen: turn push on, send a test, buzz) is one tap away.
- Every push that officers already get (directives, memos, incident reports, archive decisions, questions, inspection opened/closed, weekly summary: about 40 places) is also saved here, so a message the phone missed is still on the list. Only pushes sent from now on appear; nothing is back-filled.
- Before v121 existed the bell opened alert settings; the app still falls back to that if the history is unavailable.

## Rules
- Each person reads only their own notifications. Nobody can add, edit or delete one directly; marking read goes through `v2_notifications_mark_read()` and only touches the caller's own rows.
- History is written by the one push helper (`v2__directive_push`) first and quietly: a failure there never blocks the push or the action that caused it.
- Nothing is deleted. Any retention rule (for example 90 days) would be its own migration and needs approval.

## Not in this round
Global search and an academic-year chip in the header (owner chose notification centre only). Notifications have no deep links yet: they show the same title and text as the push.

## Undo (database)
Restore `v2__directive_push` from `supabase/v36_directives.sql`, then `drop function public.v2_notifications_mark_read(uuid[]); drop table public.v2_notifications;`
