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
