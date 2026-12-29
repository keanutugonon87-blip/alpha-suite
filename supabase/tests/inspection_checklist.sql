-- Rolled-back trial for v120. Nothing is saved: the script ends with an exception. Uses real row-level security (role authenticated).
-- The v120 migration text sits in the middle, so the trial runs the exact SQL that would be applied.
begin;
create temp table res(step int, what text, outcome text);
create temp table a(label text primary key, user_id uuid);
insert into a select role, user_id from public.v2_profiles where role in ('general_marshal','sails_president','vp_internal','vp_external','secretary','treasurer','auditor') order by (email like '%.test'), created_at on conflict do nothing;
create function pg_temp.rls(p_label text, p_sql text) returns text language plpgsql as $f$
declare uid text := (select user_id::text from a where label = p_label); r text;
begin
  perform set_config('request.jwt.claim.sub', uid, true);
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin execute p_sql; r := 'passed';
  exception when others then r := 'refused: ' || left(sqlerrm, 100);
  end;
  reset role;
  return r;
end $f$;
create function pg_temp.q(p_label text, p_sql text) returns text language plpgsql as $f$
declare uid text := (select user_id::text from a where label = p_label); r text;
begin
  perform set_config('request.jwt.claim.sub', uid, true);
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin execute p_sql into r; exception when others then r := 'refused: ' || left(sqlerrm, 100); end;
  reset role;
  return r;
end $f$;
create function pg_temp.anon(p_sql text) returns text language plpgsql as $f$
declare r text;
begin
  perform set_config('request.jwt.claim.sub', '', true); perform set_config('request.jwt.claims', '', true);
  set local role anon;
  begin execute p_sql into r; exception when others then r := 'refused: ' || left(sqlerrm, 100); end;
  reset role;
  return r;
end $f$;

-- ============ v120 migration (exact text) ============
-- v120: inspection checklist. NOT YET APPLIED (waiting for the owner's "Approve v120").
-- Owner answers 28 Dec 2026:
--   1. The SAILS General Marshal chooses the requirements when opening an inspection (all ticked by default); the list is saved with that inspection.
--   2. A pass is recorded only by Scan: each scanned card is saved as "checked", with what failed. The bulk Inspect list stays failures-only.
--   3. Results are for the same people as the inspection reports: SAILS President, VPs, General Marshal, and each Class Mayor for the own class.
--      Totals per class and per requirement for all of them; the list of names only for the President and the Class Mayor (own class).
-- What this adds:
--   * v2_inspections.requirements (uuid[]): the standards checked in that inspection (null on older inspections).
--   * v2_inspection_check_totals(): totals only, no names (President, VPs, General Marshal, Class Mayor for the own class).
--   * v2_inspection_checks: one row per student checked in an inspection (who, when, what failed).
--   * v2_inspection_open(p_note, p_requirements default null): the same function, now taking the list (the old one-argument call still works).
-- Nothing existing is changed or removed. Violations are not touched. Older inspections simply have no checklist.
-- Undo: drop function public.v2_inspection_check_totals(uuid); drop table public.v2_inspection_checks; alter table public.v2_inspections drop column requirements;
--       and restore the one-argument v2_inspection_open from supabase/v58_inspection_open_close.sql.

alter table public.v2_inspections add column if not exists requirements uuid[];

-- Standards that count as inspection requirements: grooming and uniform standards (the app's own list: no attendance, event, tardy or absent kinds)
create or replace function public.v2__inspection_requirement_ok(p_std uuid) returns boolean language sql stable security definer set search_path = '' as $f$
  select exists (select 1 from public.v2_standards s where s.id = p_std and s.active and s.kind is null and s.title !~* 'flag|log\s*in|log\s*out|event log')
$f$;
revoke all on function public.v2__inspection_requirement_ok(uuid) from public, anon, authenticated;

-- 1. open an inspection with its list of requirements
drop function if exists public.v2_inspection_open(text);
create function public.v2_inspection_open(p_note text, p_requirements uuid[] default null) returns uuid language plpgsql security definer set search_path = '' as $f$
declare rid uuid; me text := public.v2__who(); req uuid[];
begin
  if not public.v2_can('marshal.inspection_run') then raise exception 'Only the SAILS General Marshal opens inspection'; end if;
  if exists (select 1 from public.v2_inspections where status = 'open') then raise exception 'An inspection is already open'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'Say what is being inspected'; end if;
  if p_requirements is null then
    select array_agg(s.id order by s.sort_order, s.title) into req from public.v2_standards s where public.v2__inspection_requirement_ok(s.id);
  else
    if array_position(p_requirements, null) is not null then raise exception 'Choose the requirements from the standards list'; end if;
    select array_agg(s.id order by s.sort_order, s.title) into req from public.v2_standards s where s.id = any (p_requirements) and public.v2__inspection_requirement_ok(s.id);
    if req is null or cardinality(req) <> (select count(distinct x) from unnest(p_requirements) x) then raise exception 'Choose the requirements from the standards list'; end if;
  end if;
  if req is null or cardinality(req) = 0 then raise exception 'Choose at least one requirement to check'; end if;
  insert into public.v2_inspections(note, opened_by, opened_by_name, requirements) values (btrim(p_note), auth.uid(), me, req) returning id into rid;
  perform public.v2__inspection_notify('Inspection opened', me || ' opened inspection: ' || btrim(p_note));
  return rid;
end $f$;
revoke all on function public.v2_inspection_open(text, uuid[]) from public, anon;
grant execute on function public.v2_inspection_open(text, uuid[]) to authenticated, service_role;

-- 2. who was checked
create table public.v2_inspection_checks (
  id uuid primary key default gen_random_uuid(),
  inspection_id uuid not null references public.v2_inspections(id) on delete cascade,
  member_id uuid not null references public.v2_members(id) on delete cascade,
  unit_id uuid not null references public.v2_units(id),
  failed uuid[] not null default '{}',
  checked_by uuid,
  checked_by_name text,
  checked_at timestamptz not null default now(),
  unique (inspection_id, member_id)
);
create index v2_inspection_checks_unit_idx on public.v2_inspection_checks (inspection_id, unit_id);
alter table public.v2_inspection_checks enable row level security;
revoke all on public.v2_inspection_checks from public, anon, authenticated;
grant select, insert, delete on public.v2_inspection_checks to authenticated;
grant all on public.v2_inspection_checks to service_role;

-- an inspection takes checks while it is open, or for 2 days after it closed if the check was made inside it (a scan sent late from a phone)
create or replace function public.v2__inspection_accepts(p_insp uuid, p_at timestamptz) returns boolean language sql stable security definer set search_path = '' as $f$
  select exists (select 1 from public.v2_inspections i where i.id = p_insp
    and ((i.status = 'open' and p_at >= i.opened_at - interval '5 minutes')
      or (i.status = 'closed' and i.closed_at >= now() - interval '2 days' and p_at between i.opened_at and i.closed_at)))
$f$;
revoke all on function public.v2__inspection_accepts(uuid, timestamptz) from public, anon, authenticated;

create or replace function public.v2__inspection_check_guard() returns trigger language plpgsql security definer set search_path = '' as $f$
declare req uuid[]; u uuid;
begin
  select m.unit_id into u from public.v2_members m where m.id = new.member_id and m.status = 'active';
  if u is null then raise exception 'That student is not on the active list'; end if;
  new.unit_id := u;
  if auth.uid() is not null then
    new.checked_by := auth.uid(); new.checked_by_name := public.v2__who();
    if new.checked_at > now() + interval '5 minutes' then raise exception 'The time of the check is in the future'; end if;
  end if;
  if not public.v2__inspection_accepts(new.inspection_id, new.checked_at) and auth.uid() is not null then
    raise exception 'Inspection is closed. Checks are saved only while the SAILS General Marshal has an inspection open';
  end if;
  select i.requirements into req from public.v2_inspections i where i.id = new.inspection_id;
  if array_position(new.failed, null) is not null or cardinality(new.failed) <> (select count(distinct x) from unnest(new.failed) x) then
    raise exception 'The list of failed requirements is not valid';
  end if;
  if exists (select 1 from unnest(new.failed) x where not (case when req is null then public.v2__inspection_requirement_ok(x) else x = any (req) end)) then
    raise exception 'A failed requirement is not part of this inspection';
  end if;
  if exists (select 1 from public.v2_inspection_checks c where c.inspection_id = new.inspection_id and c.member_id = new.member_id and c.id <> new.id) then
    raise exception 'That student was already checked in this inspection';
  end if;
  return new;
end $f$;
revoke all on function public.v2__inspection_check_guard() from public, anon, authenticated;
create trigger a0_inspection_check_guard before insert on public.v2_inspection_checks for each row execute function public.v2__inspection_check_guard();
create trigger v2_inspection_checks_audit after delete on public.v2_inspection_checks for each row execute function public.v2_audit_trigger();

-- same people who may scan; the rows themselves are read by the person who checked, the SAILS President and the Class Mayor of that class
create policy ichk_read on public.v2_inspection_checks for select to authenticated
  using (checked_by = auth.uid() or public.v2_is_president() or (public.v2_role() = 'mayor' and public.v2__unit_ok(unit_id)));
create policy ichk_ins on public.v2_inspection_checks for insert to authenticated
  with check ((public.v2_can('discipline.record') and public.v2__unit_ok(unit_id)) or (public.v2_can('discipline.record_block') and public.v2__marshal_sees(unit_id)));
create policy ichk_del on public.v2_inspection_checks for delete to authenticated
  using (checked_by = auth.uid() and exists (select 1 from public.v2_inspections i where i.id = inspection_id
    and (i.status = 'open' or (i.status = 'closed' and i.closed_at >= now() - interval '2 days' and checked_at between i.opened_at and i.closed_at))));

-- 3. totals, no names: for the President, the VPs, the General Marshal and a Class Mayor (own class only)
create or replace function public.v2_inspection_check_totals(p_inspection uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $f$
declare res jsonb;
begin
  if not (public.v2_is_president() or coalesce(public.v2_role(), '') in ('vp_internal', 'vp_external', 'general_marshal', 'mayor')) then
    raise exception 'Not allowed to read inspection results';
  end if;
  if not exists (select 1 from public.v2_inspections where id = p_inspection) then raise exception 'Unknown inspection'; end if;
  select jsonb_build_object(
    'requirements', (select to_jsonb(i.requirements) from public.v2_inspections i where i.id = p_inspection),
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object('unit_id', u.id, 'unit', u.name,
          'students', (select count(*) from public.v2_members m where m.unit_id = u.id and m.status = 'active'),
          'checked', (select count(*) from public.v2_inspection_checks c where c.inspection_id = p_inspection and c.unit_id = u.id),
          'passed', (select count(*) from public.v2_inspection_checks c where c.inspection_id = p_inspection and c.unit_id = u.id and cardinality(c.failed) = 0),
          'failed_by', coalesce((select jsonb_object_agg(f.sid, f.n) from (select x::text sid, count(*) n from public.v2_inspection_checks c, unnest(c.failed) x
                                  where c.inspection_id = p_inspection and c.unit_id = u.id group by x) f), '{}'::jsonb)
        ) order by u.name)
      from public.v2_units u where u.kind = 'section' and public.v2__unit_ok(u.id)
        and (exists (select 1 from public.v2_members m where m.unit_id = u.id and m.status = 'active') or exists (select 1 from public.v2_inspection_checks c where c.inspection_id = p_inspection and c.unit_id = u.id))), '[]'::jsonb))
  into res;
  return res;
end $f$;
revoke all on function public.v2_inspection_check_totals(uuid) from public, anon;
grant execute on function public.v2_inspection_check_totals(uuid) to authenticated, service_role;

-- ============ trial ============
do $t$
declare alpha uuid := (select id from public.v2_units where name = '1-Alpha'); bravo uuid := (select id from public.v2_units where name = '1-Bravo');
  ma uuid := gen_random_uuid(); mb uuid := gen_random_uuid(); mk uuid := gen_random_uuid();
begin
  perform set_config('request.jwt.claim.sub', '', true); perform set_config('request.jwt.claims', '', true);
  insert into auth.users(id, email) values (ma, 'zz-ma@invalid.example'), (mb, 'zz-mb@invalid.example'), (mk, 'zz-mk@invalid.example');
  insert into public.v2_profiles(user_id, email, full_name, role) values (ma, 'zz-ma@invalid.example', 'zz mayor alpha', 'pending'), (mb, 'zz-mb@invalid.example', 'zz mayor bravo', 'pending'), (mk, 'zz-mk@invalid.example', 'zz marshal alpha', 'pending') on conflict (user_id) do nothing;
  update public.v2_profiles set role = 'mayor' where user_id in (ma, mb); update public.v2_profiles set role = 'marshall' where user_id = mk;
  insert into public.v2_seat_holders(unit_id, seat, slot, user_id, holder_name, status) values (alpha, 'mayor', 9, ma, 'zz mayor alpha', 'active'), (bravo, 'mayor', 9, mb, 'zz mayor bravo', 'active'), (alpha, 'marshal', 9, mk, 'zz marshal alpha', 'active');
  insert into a values ('mayor_alpha', ma), ('mayor_bravo', mb), ('marshal_alpha', mk);
end $t$;
create temp table mem as select id, row_number() over (order by full_name) rn from public.v2_members where status = 'active' and unit_id = (select id from public.v2_units where name = '1-Alpha');
create temp table base as select (select count(*) from public.v2_violations) viol, (select count(*) from public.v2_capabilities) caps, (select count(*) from public.v2_role_capabilities) rolecaps, (select count(*) from public.v2_inspections) insp;

do $t$
declare alpha uuid := (select id from public.v2_units where name = '1-Alpha'); bravo uuid := (select id from public.v2_units where name = '1-Bravo');
  checkable uuid[] := (select array_agg(id order by sort_order, title) from public.v2_standards where public.v2__inspection_requirement_ok(id));
  sub uuid[]; outside uuid := (select id from public.v2_standards where title ~* 'flag' and active limit 1); tardy uuid := (select id from public.v2_standards where kind = 'tardy' limit 1);
  i1 uuid; i2 uuid; bm uuid := gen_random_uuid(); m1 uuid; m2 uuid; m3 uuid; m4 uuid; m5 uuid; m6 uuid; m7 uuid;
begin
  select id into m1 from mem where rn = 1; select id into m2 from mem where rn = 2; select id into m3 from mem where rn = 3; select id into m4 from mem where rn = 4; select id into m5 from mem where rn = 5; select id into m6 from mem where rn = 6; select id into m7 from mem where rn = 7;
  sub := checkable[1:3];
  insert into res values (0, 'requirements the app counts (grooming and uniform standards)', cardinality(checkable)::text || ' of ' || (select count(*) from public.v2_standards where active)::text || ' active standards; attendance, event, tardy, absent excluded');
  insert into res values (0, '  attendance standard is not a requirement', (not public.v2__inspection_requirement_ok(outside))::text);
  insert into res values (0, '  tardy standard is not a requirement', (not public.v2__inspection_requirement_ok(tardy))::text);

  -- 1. opening
  insert into res values (1, 'President opens an inspection', pg_temp.rls('sails_president', 'select public.v2_inspection_open(''zz x'')'));
  insert into res values (1, 'Vice President Internal opens an inspection', pg_temp.rls('vp_internal', 'select public.v2_inspection_open(''zz x'')'));
  insert into res values (1, 'Class Mayor opens an inspection', pg_temp.rls('mayor_alpha', 'select public.v2_inspection_open(''zz x'')'));
  insert into res values (1, 'General Marshal, one-argument call (old app), default list', pg_temp.rls('general_marshal', 'select public.v2_inspection_open(''zz default'')'));
  select id into i1 from public.v2_inspections where status = 'open';
  insert into res values (1, '  saved list holds', (select cardinality(requirements)::text || ' requirements, same as the app list: ' || (requirements = checkable)::text from public.v2_inspections where id = i1));
  insert into res values (1, 'second open while one is open', pg_temp.rls('general_marshal', 'select public.v2_inspection_open(''zz again'')'));
  insert into res values (1, 'General Marshal closes it', pg_temp.rls('general_marshal', 'select public.v2_inspection_close()'));
  insert into res values (1, 'open with an empty list', pg_temp.rls('general_marshal', 'select public.v2_inspection_open(''zz e'', ''{}''::uuid[])'));
  insert into res values (1, 'open with an attendance standard in the list', pg_temp.rls('general_marshal', format('select public.v2_inspection_open(%L, array[%L]::uuid[])', 'zz a', outside)));
  insert into res values (1, 'open with an unknown id', pg_temp.rls('general_marshal', format('select public.v2_inspection_open(%L, array[%L]::uuid[])', 'zz u', gen_random_uuid())));
  insert into res values (1, 'open with a null in the list', pg_temp.rls('general_marshal', format('select public.v2_inspection_open(%L, array[%L,null]::uuid[])', 'zz n', sub[1])));
  insert into res values (1, 'General Marshal opens with 3 chosen requirements', pg_temp.rls('general_marshal', format('select public.v2_inspection_open(%L, %L::uuid[])', 'zz three', sub)));
  select id into i2 from public.v2_inspections where status = 'open';
  insert into res values (1, '  saved list holds', (select cardinality(requirements)::text || ' requirements, as chosen: ' || (requirements @> sub and cardinality(requirements) = 3)::text from public.v2_inspections where id = i2));

  -- 2. checking students (inspection i2 is open)
  insert into res values (2, 'Class Marshal checks a student, passed', pg_temp.rls('marshal_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id) values (%L,%L,%L)', gen_random_uuid(), i2, m1)));
  insert into res values (2, 'Class Mayor checks a student, failed 2 requirements', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,failed) values (%L,%L,%L,%L::uuid[])', gen_random_uuid(), i2, m2, array[sub[1], sub[2]])));
  insert into res values (2, 'Vice President Internal checks a student, failed 1', pg_temp.rls('vp_internal', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,failed) values (%L,%L,%L,%L::uuid[])', gen_random_uuid(), i2, m3, array[sub[1]])));
  insert into res values (2, 'General Marshal checks a student, passed', pg_temp.rls('general_marshal', format('insert into public.v2_inspection_checks(id,inspection_id,member_id) values (%L,%L,%L)', gen_random_uuid(), i2, m4)));
  insert into res values (2, '  the saved row names who checked and the class', (select checked_by_name || ' / ' || (select name from public.v2_units where id = c.unit_id) from public.v2_inspection_checks c where member_id = m2));
  insert into res values (2, 'same student checked again by another officer', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id) values (%L,%L,%L)', gen_random_uuid(), i2, m1)));
  insert into res values (2, 'same row sent twice (a retry from the offline queue, on conflict do nothing)', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,failed) values (%L,%L,%L,%L::uuid[]) on conflict (id) do nothing', (select id from public.v2_inspection_checks where member_id = m2), i2, m2, array[sub[1], sub[2]])));
  insert into res values (2, '  still one row for that student', (select count(*)::text from public.v2_inspection_checks where member_id = m2));
  insert into res values (2, 'failed a requirement that is not in this inspection', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,failed) values (%L,%L,%L,%L::uuid[])', gen_random_uuid(), i2, m5, array[(select x from unnest(checkable) x where not x = any (sub) limit 1)])));
  insert into res values (2, 'failed an attendance standard', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,failed) values (%L,%L,%L,%L::uuid[])', gen_random_uuid(), i2, m5, array[outside])));
  insert into res values (2, 'failed list with a repeated requirement', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,failed) values (%L,%L,%L,%L::uuid[])', gen_random_uuid(), i2, m5, array[sub[1], sub[1]])));
  insert into res values (2, 'a student of another class, by the Alpha Mayor', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id) values (%L,%L,%L)', gen_random_uuid(), i2, bm)));
  insert into public.v2_members(id, full_name, student_no, unit_id) values (bm, 'zz bravo student', 'ZZ-B1', bravo);
  insert into res values (2, 'a Bravo student, by the Alpha Mayor', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id) values (%L,%L,%L)', gen_random_uuid(), i2, bm)));
  insert into res values (2, 'a Bravo student, by the Bravo Mayor', pg_temp.rls('mayor_bravo', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,failed) values (%L,%L,%L,%L::uuid[])', gen_random_uuid(), i2, bm, array[sub[3]])));
  begin update public.v2_members set status = 'inactive' where id = m6; insert into res values (2, 'a student who is not active', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id) values (%L,%L,%L)', gen_random_uuid(), i2, m6)));
  exception when others then insert into res values (2, 'could not mark a test student inactive (not a rule problem)', left(sqlerrm, 90)); end;
  insert into res values (2, 'Secretary checks a student (no scan permission)', pg_temp.rls('secretary', format('insert into public.v2_inspection_checks(id,inspection_id,member_id) values (%L,%L,%L)', gen_random_uuid(), i2, m7)));
  insert into res values (2, 'SAILS Treasurer checks a student (no scan permission)', pg_temp.rls('treasurer', format('insert into public.v2_inspection_checks(id,inspection_id,member_id) values (%L,%L,%L)', gen_random_uuid(), i2, m7)));
  insert into res values (2, 'Auditor checks a student (no scan permission)', pg_temp.rls('auditor', format('insert into public.v2_inspection_checks(id,inspection_id,member_id) values (%L,%L,%L)', gen_random_uuid(), i2, m7)));
  insert into res values (2, 'a check dated in the future', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,checked_at) values (%L,%L,%L,now() + interval ''1 hour'')', gen_random_uuid(), i2, m7)));
  insert into res values (2, 'update a check (not allowed)', pg_temp.q('mayor_alpha', format('with u as (update public.v2_inspection_checks set failed = ''{}'' where member_id = %L returning 1) select count(*)::text from u', m2)));

  -- 3. who reads what
  insert into res values (3, 'President reads the rows', pg_temp.q('sails_president', 'select count(*)::text from public.v2_inspection_checks'));
  insert into res values (3, 'Alpha Mayor reads the rows (own class only, so no Bravo student)', pg_temp.q('mayor_alpha', 'select count(*)::text || '' rows, Bravo rows: '' || count(*) filter (where unit_id = (select id from public.v2_units where name = ''1-Bravo'')) from public.v2_inspection_checks'));
  insert into res values (3, 'Bravo Mayor reads the rows (only Bravo)', pg_temp.q('mayor_bravo', 'select count(*)::text from public.v2_inspection_checks'));
  insert into res values (3, 'Class Marshal reads the rows (only what the Marshal checked)', pg_temp.q('marshal_alpha', 'select count(*)::text from public.v2_inspection_checks'));
  insert into res values (3, 'VP Internal reads the rows (only own checks, no list of names)', pg_temp.q('vp_internal', 'select count(*)::text from public.v2_inspection_checks'));
  insert into res values (3, 'General Marshal reads the rows (only own checks)', pg_temp.q('general_marshal', 'select count(*)::text from public.v2_inspection_checks'));
  insert into res values (3, 'Secretary reads the rows', pg_temp.q('secretary', 'select count(*)::text from public.v2_inspection_checks'));
  insert into res values (3, 'Treasurer reads the rows', pg_temp.q('treasurer', 'select count(*)::text from public.v2_inspection_checks'));
  insert into res values (3, 'totals, President', pg_temp.q('sails_president', format('select (select string_agg(c->>''unit'' || '': '' || (c->>''checked'') || ''/'' || (c->>''students'') || '' checked, '' || (c->>''passed'') || '' passed'', ''; '') from jsonb_array_elements(public.v2_inspection_check_totals(%L)->''classes'') c where (c->>''checked'')::int > 0)', i2)));
  insert into res values (3, 'totals, failed per requirement (Alpha)', pg_temp.q('sails_president', format('select (select c->''failed_by'' from jsonb_array_elements(public.v2_inspection_check_totals(%L)->''classes'') c where c->>''unit'' = ''1-Alpha'')::text', i2)));
  insert into res values (3, '  expected', jsonb_build_object(sub[1]::text, 2, sub[2]::text, 1)::text);
  insert into res values (3, 'totals, VP Internal sees all classes', pg_temp.q('vp_internal', format('select jsonb_array_length(public.v2_inspection_check_totals(%L)->''classes'')::text', i2)));
  insert into res values (3, 'totals, VP External', pg_temp.q('vp_external', format('select jsonb_array_length(public.v2_inspection_check_totals(%L)->''classes'')::text', i2)));
  insert into res values (3, 'totals, General Marshal', pg_temp.q('general_marshal', format('select jsonb_array_length(public.v2_inspection_check_totals(%L)->''classes'')::text', i2)));
  insert into res values (3, 'totals, Alpha Mayor sees only the own class', pg_temp.q('mayor_alpha', format('select (select string_agg(c->>''unit'', '','') from jsonb_array_elements(public.v2_inspection_check_totals(%L)->''classes'') c)', i2)));
  insert into res values (3, 'totals, Bravo Mayor sees only the own class', pg_temp.q('mayor_bravo', format('select (select string_agg(c->>''unit'', '','') from jsonb_array_elements(public.v2_inspection_check_totals(%L)->''classes'') c)', i2)));
  insert into res values (3, 'totals, Secretary', pg_temp.q('secretary', format('select public.v2_inspection_check_totals(%L)::text', i2)));
  insert into res values (3, 'totals, SAILS Treasurer', pg_temp.q('treasurer', format('select public.v2_inspection_check_totals(%L)::text', i2)));
  insert into res values (3, 'totals, Class Marshal', pg_temp.q('marshal_alpha', format('select public.v2_inspection_check_totals(%L)::text', i2)));
  insert into res values (3, 'totals, unknown inspection', pg_temp.q('sails_president', format('select public.v2_inspection_check_totals(%L)::text', gen_random_uuid())));
  insert into res values (3, 'anonymous reads the table', pg_temp.anon('select count(*)::text from public.v2_inspection_checks'));
  insert into res values (3, 'anonymous asks for totals', pg_temp.anon(format('select public.v2_inspection_check_totals(%L)::text', i2)));
  insert into res values (3, 'anonymous inserts', pg_temp.anon(format('insert into public.v2_inspection_checks(inspection_id,member_id) values (%L,%L)', i2, m7)));

  -- 4. undo
  insert into res values (4, 'Alpha Mayor undoes a check made by the VP (someone else''s)', pg_temp.q('mayor_alpha', format('with d as (delete from public.v2_inspection_checks where member_id = %L returning 1) select count(*)::text || '' deleted'' from d', m3)));
  insert into res values (4, 'Alpha Mayor undoes the own check', pg_temp.q('mayor_alpha', format('with d as (delete from public.v2_inspection_checks where member_id = %L returning 1) select count(*)::text || '' deleted'' from d', m2)));
  insert into res values (4, '  the undo is in the audit log', (select count(*)::text from public.v2_audit where table_name = 'v2_inspection_checks' and action = 'DELETE'));
  insert into res values (4, 'check the student again after the undo', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,failed) values (%L,%L,%L,%L::uuid[])', gen_random_uuid(), i2, m2, array[sub[2]])));

  -- 5. closed inspection
  insert into res values (5, 'General Marshal closes the inspection', pg_temp.rls('general_marshal', 'select public.v2_inspection_close()'));
  insert into res values (5, 'a scan sent late, dated inside the inspection (accepted for 2 days)', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id) values (%L,%L,%L)', gen_random_uuid(), i2, m5)));
  insert into res values (5, 'a check dated after it closed', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,checked_at) values (%L,%L,%L,now() + interval ''2 minutes'')', gen_random_uuid(), i2, m7)));
  insert into res values (5, 'undo after it closed (inside the 2 days)', pg_temp.q('mayor_alpha', format('with d as (delete from public.v2_inspection_checks where member_id = %L returning 1) select count(*)::text || '' deleted'' from d', m5)));
  update public.v2_inspections set opened_at = now() - interval '6 days', closed_at = now() - interval '4 days' where id = i2;
  insert into res values (5, 'a check 4 days after it closed', pg_temp.rls('mayor_alpha', format('insert into public.v2_inspection_checks(id,inspection_id,member_id,checked_at) values (%L,%L,%L,now() - interval ''5 days'')', gen_random_uuid(), i2, m7)));
  insert into res values (5, 'undo 4 days after it closed', pg_temp.q('mayor_alpha', format('with d as (delete from public.v2_inspection_checks where member_id = %L returning 1) select count(*)::text || '' deleted'' from d', m2)));
  insert into res values (5, 'older inspection (no list saved): its totals still work', pg_temp.q('sails_president', format('select (public.v2_inspection_check_totals((select id from public.v2_inspections where requirements is null and status = ''closed'' order by opened_at limit 1)) -> ''requirements'')::text')));

  -- 6. nothing else changed
  insert into res values (6, 'violations unchanged', (select (viol = (select count(*) from public.v2_violations))::text || ' (' || viol || ')' from base));
  insert into res values (6, 'capabilities and role rows unchanged', (select (caps = (select count(*) from public.v2_capabilities) and rolecaps = (select count(*) from public.v2_role_capabilities))::text from base));
  insert into res values (6, 'old inspections keep their data', (select count(*)::text || ' older inspection(s), none with a list' from public.v2_inspections where requirements is null));
  insert into res values (6, 'helper functions are not callable by the app', (select string_agg(p.proname || ': ' || has_function_privilege('authenticated', p.oid, 'execute')::text, ', ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('v2__inspection_requirement_ok', 'v2__inspection_accepts', 'v2__inspection_check_guard')));
  insert into res values (6, 'anonymous can run the open function', has_function_privilege('anon', 'public.v2_inspection_open(text, uuid[])', 'execute')::text);
end $t$;
do $o$ declare txt text; begin
  select string_agg(format('%s. %s: %s', step, what, outcome), E'\n' order by step, ctid) into txt from res;
  raise exception E'V120 TRIAL (rolled back)\n%', txt;
end $o$;
