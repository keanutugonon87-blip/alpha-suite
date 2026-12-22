-- v108: Phase 2b, module 3 (Events and scans: events, scanner orders, attendance compile/report/notify, QR scans, QR tokens) moves onto the capability layer.
-- APPLIED 22 Dec 2026 (owner approved). Written 21 Dec 2026 from the live definitions. The capability list is the one in docs/PHASE2B_REMAINING_MODULES.md (module 3) that the
-- owner approved on 19 Dec 2026.
-- Intent: nobody gains or loses anything in the events and scans module. The live check found NO null-role hole here (the old gates already refused an
-- account with no role: v2_has_role and the coalesce/is-distinct-from forms are null-safe), so this module is a pure like-for-like move. The earlier note in
-- the plan ("v2_resolve_token: null-role hole") was wrong and is corrected in the status section of the plan document.
-- ONE deliberate change, approved by the owner on 21 Dec 2026 ("should the President be able to read the trash? ... Yes"):
--   the SAILS President (and an active deputy) can now READ the trash (capability trash.read gets the 'president' row). Until now only the SAILS Secretary
--   could read it, while the President could already restore and remove items. Nothing else about the trash changes.
-- Left as it is on purpose: events_read and escans_read (row conditions: staff, unit, order sent, secretary only after the report), v2__unit_ok,
-- v2__marshal_sees (block rule), the Mayor-only-for-own-section row rule and the "report not sent yet" checks inside v2_event_notify, the inspection-open and
-- own-block checks and the Class Treasurer scan grant inside v2_resolve_token, and the list of profile roles that may be NAMED as scanners inside
-- v2_event_order (it is a list of who can scan, not a permission to act; it still has the retired 'sails' literal, to go in the final cleanup).
-- Undo: the old policies and the old permission line of each function are at the end, commented out (read from the live database on 21 Dec 2026).
-- Check: supabase/tests/events_scans_matrix.sql

-- 1. The capabilities ------------------------------------------------------------------------------------------------
insert into public.v2_capabilities(code, module, label, note) values
  ('events.manage', 'events', 'Make events, order scanners, compile attendance, send the report', 'vp_external'),
  ('events.notify_students', 'events', 'Send the attendance report to students', 'mayor (own section), pio, sails_president'),
  ('scans.record', 'scans', 'Record a QR scan at an event', 'mayor, vp_external, marshall, class_secretary'),
  ('scans.delete_any', 'scans', 'Delete any scan at an event', 'vp_external'),
  ('scans.delete_own', 'scans', 'Delete a scan you made yourself', 'marshall, class_secretary'),
  ('scans.record_block', 'scans', 'Scan, read and delete own scans inside your block (inspection marshals)', 'general_marshal, dept_marshal'),
  ('scans.resolve_token', 'scans', 'Read a student QR code', 'mayor, vp_internal, vp_external, secretary, treasurer, class_treasurer (with a grant), marshall, dept_marshal, general_marshal'),
  ('scans.member_token', 'scans', 'Make a student QR code', 'sails_president, vp_internal, vp_external, secretary');

insert into public.v2_role_capabilities(role, capability) values
  ('vp_external','events.manage'),
  ('mayor','events.notify_students'), ('pio','events.notify_students'), ('sails_president','events.notify_students'),
  ('mayor','scans.record'), ('vp_external','scans.record'), ('marshall','scans.record'), ('class_secretary','scans.record'),
  ('vp_external','scans.delete_any'),
  ('marshall','scans.delete_own'), ('class_secretary','scans.delete_own'),
  ('general_marshal','scans.record_block'), ('dept_marshal','scans.record_block'),
  ('mayor','scans.resolve_token'), ('vp_internal','scans.resolve_token'), ('vp_external','scans.resolve_token'), ('secretary','scans.resolve_token'),
  ('treasurer','scans.resolve_token'), ('class_treasurer','scans.resolve_token'), ('marshall','scans.resolve_token'), ('dept_marshal','scans.resolve_token'),
  ('general_marshal','scans.resolve_token'),
  ('sails_president','scans.member_token'), ('vp_internal','scans.member_token'), ('vp_external','scans.member_token'), ('secretary','scans.member_token');

-- The one deliberate change: the President (and an active deputy) may read the trash.
insert into public.v2_role_capabilities(role, capability) values ('president','trash.read');
update public.v2_capabilities set note = 'secretary, president' where code = 'trash.read';

-- 2. Policies (same command; only the role part of the condition changes; both USING and WITH CHECK are set where the policy has both) -----------------
alter policy events_write on public.v2_events
  using (public.v2_can('events.manage') and public.v2__unit_ok(unit_id))
  with check (public.v2_can('events.manage') and public.v2__unit_ok(unit_id));
alter policy escans_insert on public.v2_event_scans
  with check (public.v2_can('scans.record') and public.v2__unit_ok((select e.unit_id from public.v2_events e where e.id = v2_event_scans.event_id)));
alter policy escans_delete on public.v2_event_scans
  using ((public.v2_can('scans.delete_any') or (scanned_by = auth.uid() and public.v2_can('scans.delete_own')))
    and public.v2__unit_ok((select e.unit_id from public.v2_events e where e.id = v2_event_scans.event_id)));
alter policy escans_marshal_ins on public.v2_event_scans
  with check (public.v2_can('scans.record_block') and exists (select 1 from public.v2_members m where m.id = v2_event_scans.member_id and public.v2__marshal_sees(m.unit_id)));
alter policy escans_marshal_read on public.v2_event_scans
  using (public.v2_can('scans.record_block') and exists (select 1 from public.v2_members m where m.id = v2_event_scans.member_id and public.v2__marshal_sees(m.unit_id)));
alter policy escans_marshal_del on public.v2_event_scans
  using (public.v2_can('scans.record_block') and scanned_by = auth.uid());
alter policy events_marshal_read on public.v2_events
  using (public.v2_can('scans.record_block') and auth.uid() = any (scanner_ids));

-- 3. Functions (bodies identical except the permission line named in the undo list) ---------------------------------------

CREATE OR REPLACE FUNCTION public.v2_event_compile(p_event uuid, p_members uuid[])
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e public.v2_events; who text; n int;
begin
  if not public.v2_can('events.manage') then raise exception 'Only the SAILS VP External can compile attendance'; end if;
  select * into e from public.v2_events where id = p_event for update;
  if not found then raise exception 'Event not found'; end if;
  if e.finalized_at is not null then raise exception 'Attendance for this event is already compiled'; end if;
  if e.standard_id is null and coalesce(array_length(p_members, 1), 0) > 0 then raise exception 'This event has no standard to record absences under'; end if;
  perform set_config('app.eventflow', '1', true); perform set_config('app.eventcompile', '1', true);
  select coalesce(full_name, '') into who from public.v2_profiles where user_id = auth.uid();
  insert into public.v2_violations (member_id, standard_id, occurred_on, reported_by, status, event_id)
    select m.id, e.standard_id, e.event_date, 'VP External ' || who || ' · ' || e.title, 'pending', e.id
    from public.v2_members m
    where m.id = any (p_members) and m.status = 'active' and m.unit_id = e.unit_id
      and (not exists (select 1 from public.v2_event_scans s where s.event_id = e.id and s.member_id = m.id and s.kind = 'in')
        or (e.needs_out and not exists (select 1 from public.v2_event_scans s where s.event_id = e.id and s.member_id = m.id and s.kind = 'out')));
  get diagnostics n = row_count;
  update public.v2_events set status = 'closed', closed_at = coalesce(closed_at, now()), finalized_at = now() where id = e.id;
  return n;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_event_notify(p_event uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e public.v2_events; who text; n int;
begin
  if not public.v2_can('events.notify_students') then raise exception 'Only the PIO or Mayor can send the report to students'; end if;
  select * into e from public.v2_events where id = p_event for update;
  if not found then raise exception 'Event not found'; end if;
  if not (public.v2_has_role('pio') or public.v2_is_real_president() or (e.unit_id is not null and e.unit_id = public.v2__my_unit())) then raise exception 'Only the PIO or Mayor can send the report to students'; end if;
  if e.report_sent_at is null then raise exception 'The SAILS VP External has not sent the report yet'; end if;
  if e.notified_at is not null then raise exception 'Students were already notified'; end if;
  perform set_config('app.eventflow', '1', true);
  select coalesce(full_name, '') into who from public.v2_profiles where user_id = auth.uid();
  select count(*) into n from public.v2_violations where event_id = e.id and status <> 'rejected';
  insert into public.v2_announcements (title, body, expires_on, created_by_name)
    values ('Attendance report: ' || e.title, n || ' student' || case when n = 1 then '' else 's' end || ' did not log in' || case when e.needs_out then ' or out' else '' end
      || '. Open your card to see your own fine and pay it to the Treasurer.', e.event_date + 14, who);
  update public.v2_events set notified_at = now(), notified_by_name = who where id = e.id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_event_order(p_event uuid, p_scanners uuid[], p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e public.v2_events; ids uuid[]; names text[]; want int;
begin
  if not public.v2_can('events.manage') then raise exception 'Only the SAILS VP External sets the scanners for an event'; end if;
  select * into e from public.v2_events where id = p_event for update;
  if e.id is null then raise exception 'Event not found'; end if;
  if e.status <> 'open' then raise exception 'This event is closed'; end if;
  select count(distinct x) into want from unnest(coalesce(p_scanners, '{}'::uuid[])) x;
  select coalesce(array_agg(p.user_id order by p.full_name), '{}'), coalesce(array_agg(p.full_name order by p.full_name), '{}') into ids, names
    from public.v2_profiles p where p.user_id = any (coalesce(p_scanners, '{}'::uuid[]))
      and p.role in ('mayor', 'vp_internal', 'vp_external', 'class_secretary', 'general_marshal', 'marshall', 'sails');
  if coalesce(array_length(ids, 1), 0) = 0 then raise exception 'Name at least one officer to scan'; end if;
  if array_length(ids, 1) < want then raise exception 'One of the people you picked cannot scan'; end if;
  perform set_config('app.eventorder', '1', true);
  update public.v2_events set scanner_ids = ids, scanner_names = names, order_note = nullif(left(btrim(coalesce(p_note, '')), 300), ''),
    ordered_by_name = public.v2__who(), ordered_at = now(), legacy_open = false where id = p_event;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_event_send_report(p_event uuid, p_note text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e public.v2_events; who text;
begin
  if not public.v2_can('events.manage') then raise exception 'Only the SAILS VP External can send the report'; end if;
  select * into e from public.v2_events where id = p_event for update;
  if not found then raise exception 'Event not found'; end if;
  if e.finalized_at is null then raise exception 'Compile the attendance first'; end if;
  perform set_config('app.eventflow', '1', true);
  select coalesce(full_name, '') into who from public.v2_profiles where user_id = auth.uid();
  update public.v2_events set report_sent_at = now(), report_by_name = who, report_note = nullif(left(trim(coalesce(p_note, '')), 500), '') where id = e.id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_member_token(p_member uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v int; k bytea;
begin
  if not public.v2_can('scans.member_token') then raise exception 'Not allowed'; end if;
  select token_version into v from public.v2_members where id = p_member;
  if v is null then raise exception 'Unknown member'; end if;
  select value into k from public.v2_secrets where key = 'qr_hmac';
  return 'A1.' || p_member || '.' || v || '.' || left(encode(extensions.hmac((p_member::text || '.' || v)::bytea, k, 'sha256'), 'hex'), 16);
end $function$;

CREATE OR REPLACE FUNCTION public.v2_resolve_token(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare parts text[]; m public.v2_members; k bytea; good text;
begin
  if not public.v2_can('scans.resolve_token') then raise exception 'Not allowed'; end if;
  if public.v2_role() = 'class_treasurer' and not exists (select 1 from public.v2_treasury_requests r where r.requested_by = auth.uid() and r.kind = 'scan' and r.status = 'granted' and (r.expires_at is null or r.expires_at > now())) then raise exception 'QR scanning is not switched on for you. Ask the SAILS Treasurer in Requests to the Treasurer'; end if;
  parts := string_to_array(p_token, '.');
  if array_length(parts, 1) <> 4 or parts[1] <> 'A1' then raise exception 'Not an Alpha Suite QR code'; end if;
  select * into m from public.v2_members where id = parts[2]::uuid;
  if m.id is null then raise exception 'Unknown student'; end if;
  if public.v2_role() in ('marshall', 'dept_marshal') and not exists (select 1 from public.v2_inspections where status = 'open') then raise exception 'Inspection is closed. The SAILS General Marshal opens it.'; end if;
  if public.v2_role() in ('dept_marshal', 'general_marshal') and not public.v2__marshal_sees(m.unit_id) then raise exception 'That student is not in your block'; end if;
  select value into k from public.v2_secrets where key = 'qr_hmac';
  good := left(encode(extensions.hmac((m.id::text || '.' || parts[3])::bytea, k, 'sha256'), 'hex'), 16);
  if good <> parts[4] then raise exception 'QR code could not be verified'; end if;
  if m.token_revoked or m.token_version::text <> parts[3] then raise exception 'This QR code was revoked or replaced'; end if;
  return jsonb_build_object('id', m.id, 'name', m.full_name, 'student_no', m.student_no);
end $function$;

-- 4. Undo (commented) -----------------------------------------------------------------------------------------------------
-- delete from public.v2_role_capabilities where capability like 'events.%' or capability like 'scans.%' or (role = 'president' and capability = 'trash.read');
-- delete from public.v2_capabilities where code like 'events.%' or code like 'scans.%';
-- update public.v2_capabilities set note = 'secretary' where code = 'trash.read';
-- Functions: put the old permission line back (the line, as it was, is listed here; the rest of each body did not change):
--   v2_event_compile: if public.v2_role() is distinct from 'vp_external' then raise exception 'Only the SAILS VP External can compile attendance'
--   v2_event_notify: if not (public.v2_has_role('mayor', 'pio') or public.v2_is_real_president()) then raise exception
--   v2_event_order: if public.v2_role() is distinct from 'vp_external' then raise exception 'Only the SAILS VP External sets the scanners for an event'
--   v2_event_send_report: if public.v2_role() is distinct from 'vp_external' then raise exception 'Only the SAILS VP External can send the report'
--   v2_member_token: if coalesce(public.v2_role(), '') not in ('sails_president','vp_internal','vp_external','secretary') then raise exception
--   v2_resolve_token: if not public.v2_has_role('mayor', 'vice_mayor', 'secretary', 'treasurer', 'marshall', 'sails', 'dept_marshal', 'general_marshal') then raise exception
-- policies as they were:
-- alter policy escans_delete on public.v2_event_scans using (((v2_has_role(VARIADIC ARRAY['vp_external'::text]) OR ((scanned_by = auth.uid()) AND (v2_has_role(VARIADIC ARRAY['marshall'::text, 'sails'::text]) OR (v2_role() = 'class_secretary'::text)))) AND v2__unit_ok(( SELECT e.unit_id    FROM v2_events e   WHERE (e.id = v2_event_scans.event_id)))));
-- alter policy escans_insert on public.v2_event_scans with check (((v2_has_role(VARIADIC ARRAY['mayor'::text, 'vp_external'::text, 'marshall'::text, 'sails'::text]) OR (v2_role() = 'class_secretary'::text)) AND v2__unit_ok(( SELECT e.unit_id    FROM v2_events e   WHERE (e.id = v2_event_scans.event_id)))));
-- alter policy escans_marshal_del on public.v2_event_scans using (((v2_role() = ANY (ARRAY['general_marshal'::text, 'dept_marshal'::text])) AND (scanned_by = auth.uid())));
-- alter policy escans_marshal_ins on public.v2_event_scans with check (((v2_role() = ANY (ARRAY['general_marshal'::text, 'dept_marshal'::text])) AND (EXISTS ( SELECT 1    FROM v2_members m   WHERE ((m.id = v2_event_scans.member_id) AND v2__marshal_sees(m.unit_id))))));
-- alter policy escans_marshal_read on public.v2_event_scans using (((v2_role() = ANY (ARRAY['general_marshal'::text, 'dept_marshal'::text])) AND (EXISTS ( SELECT 1    FROM v2_members m   WHERE ((m.id = v2_event_scans.member_id) AND v2__marshal_sees(m.unit_id))))));
-- alter policy events_marshal_read on public.v2_events using (((v2_role() = ANY (ARRAY['general_marshal'::text, 'dept_marshal'::text])) AND (auth.uid() = ANY (scanner_ids))));
-- alter policy events_write on public.v2_events using ((v2_has_role(VARIADIC ARRAY['vp_external'::text]) AND v2__unit_ok(unit_id))) with check ((v2_has_role(VARIADIC ARRAY['vp_external'::text]) AND v2__unit_ok(unit_id)));
