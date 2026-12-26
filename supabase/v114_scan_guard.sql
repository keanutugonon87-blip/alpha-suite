-- v114: the database refuses Scan and Inspect when no inspection is open.
-- NOT YET APPLIED (drafted 26 Dec 2026). Apply only on the owner's explicit "Approve v114", and only AFTER the app is pushed
-- (the app's "Report a violation" form now sends source = 'report'; an older cached app would hit the new error while an inspection is closed).
-- Owner answers 26 Dec 2026: only Scan and Inspect are refused (Report a violation keeps working); a late sync is accepted if the scan is dated
-- within that inspection (up to 2 days after it closed).
-- Rule: a scan-source row (source = 'inspection', no event_id) from a signed-in user is accepted only if
--   (a) an inspection is open, or (b) an inspection closed within the last 2 days and the row is dated between its opened date and closed date (Asia/Manila).
-- Not affected: rows from the server itself (no signed-in user), report-source rows, event-compile rows (they carry an event_id).
-- The trigger fires BEFORE the row-level-security check, so an account that RLS already refuses now sees the inspection message instead of the RLS message (still refused).
create or replace function public.v2__violation_scan_guard() returns trigger language plpgsql security definer set search_path = '' as $f$
begin
  if auth.uid() is null or new.source is distinct from 'inspection' or new.event_id is not null then return new; end if;
  if exists (select 1 from public.v2_inspections where status = 'open') then return new; end if;
  if exists (select 1 from public.v2_inspections i where i.status = 'closed' and i.closed_at >= now() - interval '2 days'
      and new.occurred_on between (i.opened_at at time zone 'Asia/Manila')::date and (i.closed_at at time zone 'Asia/Manila')::date) then return new; end if;
  raise exception 'Inspection is closed. Scan and Inspect work only while the SAILS General Marshal has an inspection open';
end $f$;
revoke execute on function public.v2__violation_scan_guard() from public, anon, authenticated;
create trigger v2_violation_scan_guard before insert on public.v2_violations for each row execute function public.v2__violation_scan_guard();
-- Undo: drop trigger v2_violation_scan_guard on public.v2_violations; drop function public.v2__violation_scan_guard();
