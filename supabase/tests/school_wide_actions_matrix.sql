-- Before/after check for v104. SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception, nothing is saved.
-- Every school-wide function is called as every real account (and as an account with no role) with harmless arguments that stop
-- right after the permission check, before and after the v104 bodies (copied in below). "blocked" = the permission check refused;
-- "passed" = the check let the call through (it then stopped on the harmless argument). Remind-now (it sends alerts) and the
-- two record functions (they read the record before checking) are compared as expressions instead of being called.
begin;
create temp table acct(user_id uuid, role text, label text);
create temp table res(phase text, user_id uuid, fn text, outcome text);
do $s$
declare uid uuid;
begin
  insert into acct select user_id, role, full_name from public.v2_profiles where role <> 'pending';
  uid := gen_random_uuid();
  perform set_config('request.jwt.claim.sub', '', true);
  insert into auth.users(id, email) values (uid, 'zz-test-norole@invalid.example');
  delete from public.v2_profiles where user_id = uid;
  insert into acct values (uid, null, 'ZZ no role');
end $s$;
create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  return 'passed';
exception when others then
  if sqlerrm like 'Only the%' or sqlerrm = 'Not allowed' then return 'blocked'; end if;
  return 'passed';
end $f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; c record;
begin
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    for c in select * from (values
      ('coa_save',  $q$select public.v2_coa_save(null,'t',null,null,null,null,null,null,null)$q$),
      ('coa_submit',$q$select public.v2_coa_submit(gen_random_uuid())$q$),
      ('folder_save',$q$select public.v2_folder_save(null,'')$q$),
      ('folder_delete',$q$select public.v2_folder_delete(gen_random_uuid())$q$),
      ('duty_save', $q$select public.v2_duty_save(null,'x','t',null,'daily',null,null,null,true)$q$),
      ('duty_delete',$q$select public.v2_duty_delete(gen_random_uuid())$q$),
      ('duty_overview',$q$select public.v2_duty_overview()$q$),
      ('duty_settings',$q$select public.v2_duty_settings()$q$),
      ('duty_templates_list',$q$select public.v2_duty_templates_list()$q$),
      ('trash_delete',$q$select public.v2_trash_delete(gen_random_uuid())$q$),
      ('trash_remove',$q$select public.v2_trash_remove('x',gen_random_uuid())$q$),
      ('trash_restore',$q$select public.v2_trash_restore(gen_random_uuid())$q$),
      ('event_notify',$q$select public.v2_event_notify(gen_random_uuid())$q$)
    ) v(fn, q) loop
      insert into res values (p, a.user_id, c.fn, pg_temp.try(c.q));
    end loop;
    -- the three that are compared as expressions: the old and the new condition, as this account
    insert into res values (p, a.user_id, 'doc_approve', case when p = 'before'
        then (case when (public.v2_role() not in ('mayor','vp_internal','vice_mayor')) is not true then 'passed' else 'blocked' end)
        else (case when (coalesce(public.v2_role(), '') not in ('vp_internal','vice_mayor')) is not true then 'passed' else 'blocked' end) end);
    insert into res values (p, a.user_id, 'doc_publish', case when p = 'before'
        then (case when (public.v2_role() not in ('pio','mayor')) is not true then 'passed' else 'blocked' end)
        else (case when (public.v2_role() is distinct from 'pio') is not true then 'passed' else 'blocked' end) end);
    insert into res values (p, a.user_id, 'duty_remind_now', case when p = 'before'
        then (case when (public.v2_has_role('mayor') or public.v2_is_real_president()) then 'passed' else 'blocked' end)
        else (case when public.v2_is_real_president() then 'passed' else 'blocked' end) end);
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
end $f$;
select pg_temp.snap('before');
-- ---- copy of supabase/v104_school_wide_actions.sql ----
-- v104: school-wide actions no longer open to every Class Mayor. DRAFT, NOT APPLIED.
-- Review of 14 Dec 2026, Finding 3. Class governance is a small body inside the classroom and answers to SAILS.
-- Owner's answer on 14 Dec: Class Mayors do not use the duty list, the calendar of activities or the folders.
-- What changes (every other role keeps exactly what it has today):
--   calendar of activities  v2_coa_save, v2_coa_submit        Secretary or the President (was also the Class Mayor)
--   document folders        v2_folder_save, v2_folder_delete  Secretary or the President (was also the Class Mayor)
--   duty list               v2_duty_save, v2_duty_delete, v2_duty_remind_now   the President only (was also the Class Mayor)
--                           v2_duty_overview, v2_duty_settings, v2_duty_templates_list   the VPs and the President (was the Class Mayor and the VPs;
--                           the overview did not let the President in, which was out of step with the other two, so it now does)
--   trash                   v2_trash_delete, v2_trash_remove, v2_trash_restore   Secretary or the President (was also the Class Mayor)
--   records                 v2_doc_approve  the VP Internal (was also the Class Mayor);   v2_doc_publish  the PIO (was also the Class Mayor)
--   event notice            v2_event_notify  the PIO or the President for any event; a Class Mayor only for an event of their own section
--   also fixed: v2_doc_approve and v2_doc_publish compared the role with `not in` / `<>`, which is NULL (not true) for an account with no role,
--   so a signed-in account with no role passed the check. They now refuse it.
-- Not changed: v2_vp_guard (a Class Mayor cannot reach the VP tables, row-level security stops them first) and v2_resolve_token.
-- Undo: the old conditions are listed at the end of this file.

create or replace function public.v2_coa_save(p_id uuid, p_title text, p_details text, p_category text, p_starts date, p_ends date, p_time text, p_venue text, p_minutes uuid)
returns uuid language plpgsql security definer set search_path to '' as $function$
declare c public.v2_coa; mt text; rid uuid := p_id; mayor boolean := public.v2_is_president(); who text := public.v2__who();
begin
  if not (public.v2_has_role('secretary') or public.v2_is_president()) then raise exception 'Only the Secretary or the President can change the calendar'; end if;
  if p_starts is null then raise exception 'Pick the date'; end if;
  if p_ends is not null and p_ends < p_starts then raise exception 'The end date is before the start date'; end if;
  if p_minutes is not null then
    select title into mt from public.v2_office_records where id = p_minutes and kind = 'minutes';
    if mt is null then raise exception 'Pick minutes from the Minutes list'; end if;
  end if;
  if p_id is null then
    insert into public.v2_coa(title, details, category, starts_on, ends_on, time_note, venue, minutes_id, minutes_title, status, created_by_name, approved_by_name, approved_at)
    values (btrim(p_title), nullif(btrim(coalesce(p_details, '')), ''), coalesce(nullif(p_category, ''), 'activity'), p_starts, p_ends, nullif(btrim(coalesce(p_time, '')), ''), nullif(btrim(coalesce(p_venue, '')), ''),
            p_minutes, mt, case when mayor then 'approved' else 'draft' end, who, case when mayor then who end, case when mayor then now() end)
    returning id into rid;
  else
    select * into c from public.v2_coa where id = p_id for update;
    if c.id is null then raise exception 'Activity not found'; end if;
    if not mayor and c.status not in ('draft', 'returned') then raise exception 'Only the President can change an activity that was sent or approved'; end if;
    update public.v2_coa set title = btrim(p_title), details = nullif(btrim(coalesce(p_details, '')), ''), category = coalesce(nullif(p_category, ''), 'activity'), starts_on = p_starts, ends_on = p_ends,
      time_note = nullif(btrim(coalesce(p_time, '')), ''), venue = nullif(btrim(coalesce(p_venue, '')), ''), minutes_id = p_minutes, minutes_title = coalesce(mt, case when p_minutes is null then null else minutes_title end), updated_at = now()
    where id = p_id;
  end if;
  return rid;
end $function$;

create or replace function public.v2_coa_submit(p_id uuid)
returns void language plpgsql security definer set search_path to '' as $function$
declare c public.v2_coa; m record;
begin
  if not (public.v2_has_role('secretary') or public.v2_is_president()) then raise exception 'Only the Secretary sends activities for approval'; end if;
  select * into c from public.v2_coa where id = p_id for update;
  if c.id is null then raise exception 'Activity not found'; end if;
  if c.status not in ('draft', 'returned') then raise exception 'It was already sent'; end if;
  if c.minutes_id is null then raise exception 'Link the council minutes where this was decided before sending it'; end if;
  update public.v2_coa set status = 'proposed', submitted_at = now(), return_note = null, updated_at = now() where id = p_id;
  for m in select i as user_id from public.v2__president_ids() i loop
    perform public.v2__coa_push(m.user_id, 'Activity waiting for your approval', c.title || ' · ' || to_char(c.starts_on, 'Mon FMDD'));
  end loop;
end $function$;

create or replace function public.v2_folder_delete(p_id uuid)
returns void language plpgsql security definer set search_path to '' as $function$
begin
  if not (public.v2_has_role('secretary') or public.v2_is_real_president()) then raise exception 'Only the Secretary or the President can manage folders'; end if;
  delete from public.v2_doc_folders where id = p_id;
end $function$;

create or replace function public.v2_folder_save(p_id uuid, p_name text)
returns uuid language plpgsql security definer set search_path to '' as $function$
declare rid uuid := p_id; nm text := btrim(coalesce(p_name, ''));
begin
  if not (public.v2_has_role('secretary') or public.v2_is_real_president()) then raise exception 'Only the Secretary or the President can manage folders'; end if;
  if char_length(nm) < 2 then raise exception 'Give the folder a name'; end if;
  if exists (select 1 from public.v2_doc_folders where lower(name) = lower(nm) and id is distinct from rid) then raise exception 'A folder with that name already exists'; end if;
  if rid is null then insert into public.v2_doc_folders(name, sort) values (nm, 100) returning id into rid;
  else update public.v2_doc_folders set name = nm where id = rid; if not found then raise exception 'That folder no longer exists'; end if; end if;
  return rid;
end $function$;

create or replace function public.v2_duty_delete(p_id uuid)
returns void language plpgsql security definer set search_path to '' as $function$
begin
  if not public.v2_is_real_president() then raise exception 'Only the President can change the duty list'; end if;
  delete from public.v2_duty_templates where id = p_id;
end $function$;

create or replace function public.v2_duty_remind_now(p_kind text)
returns integer language plpgsql security definer set search_path to '' as $function$
begin
  if not public.v2_is_real_president() then raise exception 'Only the President can do this'; end if;
  if p_kind not in ('morning', 'followup') then raise exception 'Unknown reminder'; end if;
  return public.v2__duty_notify(p_kind);
end $function$;

create or replace function public.v2_duty_save(p_id uuid, p_role text, p_title text, p_detail text, p_repeat text, p_days integer[], p_month_day integer, p_due_on date, p_active boolean default true)
returns uuid language plpgsql security definer set search_path to '' as $function$
declare ttl text := btrim(coalesce(p_title, '')); det text := nullif(btrim(coalesce(p_detail, '')), ''); rid uuid := p_id;
        dd int[] := null; md int := null; du date := null;
begin
  if not public.v2_is_real_president() then raise exception 'Only the President can change the duty list'; end if;
  if p_role not in ('mayor','vice_mayor','secretary','treasurer','auditor','marshall','sails','pio') then raise exception 'Choose an officer post'; end if;
  if char_length(ttl) < 2 or char_length(ttl) > 80 then raise exception 'Write the duty in 2 to 80 characters'; end if;
  if det is not null and char_length(det) > 200 then raise exception 'Keep the details under 200 characters'; end if;
  if p_repeat = 'weekly' then
    select array_agg(distinct x order by x) into dd from unnest(coalesce(p_days, '{}')) x where x between 1 and 7;
    if dd is null then raise exception 'Pick at least one day of the week'; end if;
  elsif p_repeat = 'monthly' then
    if p_month_day is null or p_month_day not between 1 and 31 then raise exception 'Pick a day of the month (1 to 31)'; end if;
    md := p_month_day;
  elsif p_repeat = 'once' then
    if p_due_on is null then raise exception 'Pick the deadline'; end if;
    du := p_due_on;
  elsif p_repeat <> 'daily' then raise exception 'Choose how often it repeats'; end if;
  if rid is null then
    insert into public.v2_duty_templates(role, title, detail, repeat, days, month_day, due_on, active, created_by)
      values (p_role, ttl, det, p_repeat, dd, md, du, coalesce(p_active, true), auth.uid()) returning id into rid;
  else
    update public.v2_duty_templates set role = p_role, title = ttl, detail = det, repeat = p_repeat, days = dd, month_day = md, due_on = du, active = coalesce(p_active, true)
      where id = rid;
    if not found then raise exception 'That duty no longer exists'; end if;
  end if;
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id, new_row)
    values (auth.uid(), (select full_name from public.v2_profiles where user_id = auth.uid()), 'DUTY', 'v2_duty_templates', rid::text, jsonb_build_object('role', p_role, 'title', ttl, 'repeat', p_repeat));
  return rid;
end $function$;

create or replace function public.v2_duty_overview()
returns jsonb language plpgsql stable security definer set search_path to '' as $function$
declare today date := (now() at time zone 'Asia/Manila')::date;
begin
  if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Not allowed'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'user_id', o.user_id, 'name', o.full_name, 'role', o.role,
      'items', coalesce((select jsonb_agg(jsonb_build_object('title', x.title, 'done', x.done, 'note', x.note, 'done_at', x.done_at)) from public.v2__duty_rows(o.user_id, o.role, today) x), '[]'::jsonb),
      'days', (
        select jsonb_agg(jsonb_build_object('d', g.d::date, 'total', c.total, 'done', c.done) order by g.d)
        from generate_series(today - 6, today, interval '1 day') as g(d)
        cross join lateral (
          select count(*)::int as total,
                 count(*) filter (where exists (select 1 from public.v2_duty_log l where l.duty_id = t.id and l.user_id = o.user_id
                                                and (l.on_date = g.d::date or (t.repeat = 'once' and l.on_date >= g.d::date))))::int as done
          from public.v2_duty_templates t where t.role = o.role and public.v2__duty_applies(t, g.d::date)) c
      )) order by array_position(array['mayor','vice_mayor','secretary','treasurer','auditor','marshall','sails','pio'], o.role), o.full_name)
    from public.v2_profiles o
    where o.role in ('mayor','vice_mayor','secretary','treasurer','auditor','marshall','sails','pio')), '[]'::jsonb);
end $function$;

create or replace function public.v2_duty_settings()
returns jsonb language plpgsql stable security definer set search_path to '' as $function$
begin
  if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Not allowed'; end if;
  return jsonb_build_object('alerts', coalesce(public.v2__setting('duty_alerts'), 'on'),
    'morning', coalesce(public.v2__setting('duty_morning'), '06:30'), 'followup', coalesce(public.v2__setting('duty_followup'), '16:00'));
end $function$;

create or replace function public.v2_duty_templates_list()
returns jsonb language plpgsql stable security definer set search_path to '' as $function$
begin
  if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Not allowed'; end if;
  return coalesce((select jsonb_agg(to_jsonb(t) - 'created_by' - 'created_at' order by t.role, t.sort, t.created_at) from public.v2_duty_templates t), '[]'::jsonb);
end $function$;

create or replace function public.v2_trash_delete(p_id uuid)
returns void language plpgsql security definer set search_path to '' as $function$
begin
  if not (public.v2_has_role('secretary') or public.v2_is_president()) then raise exception 'Only the Secretary or the President can empty the trash'; end if;
  delete from public.v2_trash where id = p_id;
end $function$;

create or replace function public.v2_trash_remove(p_source text, p_id uuid)
returns uuid language plpgsql security definer set search_path to '' as $function$
declare tid uuid; rq public.v2_record_requests; orr public.v2_office_records; ca public.v2_coa; who text := public.v2__who();
begin
  if not (public.v2_has_role('secretary') or public.v2_is_president()) then raise exception 'Only the Secretary or the President can remove records'; end if;
  perform public.v2_trash_purge();
  if p_source = 'record_request' then
    select * into rq from public.v2_record_requests where id = p_id for update;
    if rq.id is null then raise exception 'Request not found'; end if;
    insert into public.v2_trash(source, source_id, title, subtitle, snapshot, removed_by, removed_by_name)
    values ('record_request', rq.id, rq.title, rq.requester_name || ' · ' || rq.status, to_jsonb(rq), auth.uid(), who) returning id into tid;
    delete from public.v2_record_requests where id = rq.id;
  elsif p_source = 'office_record' then
    select * into orr from public.v2_office_records where id = p_id for update;
    if orr.id is null then raise exception 'Record not found'; end if;
    if not (public.v2_office_can(orr.kind) or public.v2_is_president()) then raise exception 'You cannot remove this kind of record'; end if;
    insert into public.v2_trash(source, source_id, title, subtitle, snapshot, removed_by, removed_by_name)
    values ('office_record', orr.id, orr.title, orr.kind, to_jsonb(orr), auth.uid(), who) returning id into tid;
    delete from public.v2_office_records where id = orr.id;
  elsif p_source = 'coa' then
    select * into ca from public.v2_coa where id = p_id for update;
    if ca.id is null then raise exception 'Activity not found'; end if;
    if not public.v2_is_president() and ca.status not in ('draft', 'returned') then raise exception 'Only the President can remove an activity that was sent or approved'; end if;
    insert into public.v2_trash(source, source_id, title, subtitle, snapshot, removed_by, removed_by_name)
    values ('coa', ca.id, ca.title, 'Calendar · ' || ca.status || ' · ' || to_char(ca.starts_on, 'Mon FMDD'), to_jsonb(ca), auth.uid(), who) returning id into tid;
    delete from public.v2_coa where id = ca.id;
  else raise exception 'Unknown kind of record'; end if;
  return tid;
end $function$;

create or replace function public.v2_trash_restore(p_id uuid)
returns void language plpgsql security definer set search_path to '' as $function$
declare t public.v2_trash;
begin
  if not (public.v2_has_role('secretary') or public.v2_is_president()) then raise exception 'Only the Secretary or the President can restore records'; end if;
  select * into t from public.v2_trash where id = p_id for update;
  if t.id is null or t.expires_at <= now() then perform public.v2_trash_purge(); raise exception 'This item is no longer in the trash'; end if;
  begin
    if t.source = 'record_request' then
      insert into public.v2_record_requests select * from jsonb_populate_record(null::public.v2_record_requests, t.snapshot);
    elsif t.source = 'coa' then
      if not public.v2_is_president() and (t.snapshot ->> 'status') not in ('draft', 'returned') then raise exception 'Only the President can restore an activity that was sent or approved'; end if;
      insert into public.v2_coa select * from jsonb_populate_record(null::public.v2_coa, t.snapshot);
    else
      if not public.v2_office_can(t.snapshot ->> 'kind') then raise exception 'You cannot restore this kind of record'; end if;
      insert into public.v2_office_records select * from jsonb_populate_record(null::public.v2_office_records, t.snapshot);
    end if;
  exception when foreign_key_violation then raise exception 'It cannot be restored because the student, event or minutes it belongs to no longer exist';
            when unique_violation then raise exception 'It is already back in the list';
  end;
  delete from public.v2_trash where id = t.id;
end $function$;

create or replace function public.v2_doc_approve(p_id uuid, p_ok boolean, p_note text default null::text)
returns void language plpgsql security definer set search_path to '' as $function$
declare r public.v2_office_records := public.v2__doc(p_id); n text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if coalesce(public.v2_role(), '') not in ('vp_internal', 'vice_mayor') then raise exception 'Only the VP Internal approves records'; end if;
  if r.flow <> 'reviewed' then raise exception 'This record is not waiting for approval'; end if;
  if not coalesce(p_ok, false) and n is null then raise exception 'Say what needs to change'; end if;
  perform set_config('app.docflow', '1', true);
  if coalesce(p_ok, false) then update public.v2_office_records set flow = 'approved', flow_note = n, approved_by_name = public.v2__who(), approved_at = now() where id = p_id;
  else update public.v2_office_records set flow = 'returned', flow_note = n, approved_by_name = null, approved_at = null where id = p_id; end if;
end $function$;

create or replace function public.v2_doc_publish(p_id uuid, p_on boolean default true)
returns void language plpgsql security definer set search_path to '' as $function$
declare r public.v2_office_records := public.v2__doc(p_id);
begin
  if public.v2_role() is distinct from 'pio' then raise exception 'Only the PIO posts records'; end if;
  perform set_config('app.docflow', '1', true);
  if coalesce(p_on, true) then
    if r.flow <> 'classified' or r.classification <> 'public' then raise exception 'Only a record the Auditor classified as public can be posted'; end if;
    update public.v2_office_records set flow = 'published', published_by_name = public.v2__who(), published_at = now() where id = p_id;
  else
    if r.flow <> 'published' then raise exception 'This record is not posted'; end if;
    update public.v2_office_records set flow = 'classified', published_by_name = null, published_at = null where id = p_id;
  end if;
end $function$;

create or replace function public.v2_event_notify(p_event uuid)
returns void language plpgsql security definer set search_path to '' as $function$
declare e public.v2_events; who text; n int;
begin
  if not (public.v2_has_role('mayor', 'pio') or public.v2_is_real_president()) then raise exception 'Only the PIO or Mayor can send the report to students'; end if;
  select * into e from public.v2_events where id = p_event for update;
  if not found then raise exception 'Event not found'; end if;
  -- a Class Mayor may only notify for an event of their own section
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


-- ---- end copy ----
select pg_temp.snap('after');
do $c$
declare lines text; same int; diff int; norole text; ev text;
begin
  select string_agg(format('%s (%s) %s: %s -> %s', coalesce(a.role, 'NO ROLE'), a.label, b.fn, b.outcome, c.outcome), E'\n' order by a.role, a.label, b.fn) into lines
    from res b join res c on c.user_id = b.user_id and c.fn = b.fn and c.phase = 'after' join acct a on a.user_id = b.user_id where b.phase = 'before' and b.outcome <> c.outcome;
  select count(*) filter (where b.outcome = c.outcome), count(*) filter (where b.outcome <> c.outcome) into same, diff
    from res b join res c on c.user_id = b.user_id and c.fn = b.fn and c.phase = 'after' where b.phase = 'before';
  select string_agg(format('%s: %s of %s events are in their section', a.label, (select count(*) from public.v2_events e where e.unit_id is not null and e.unit_id = (select unit_id from public.v2_seat_holders s where s.user_id = a.user_id and s.status in ('active','acting') and s.unit_id is not null limit 1)), (select count(*) from public.v2_events)), '; ') into ev from acct a where a.role = 'mayor';
  raise exception E'CHANGED OUTCOMES (before -> after):\n%\naccounts=% unchanged=% changed=%\nrole seen by the no-role account: %\nevent notice, Class Mayor scope: %',
    coalesce(lines, '(none)'), (select count(*) from acct), same, diff, (select coalesce(role, 'NULL') from acct where label = 'ZZ no role'), ev;
end $c$;
