-- v102: a Class Mayor never acts as the SAILS President. APPLIED to the live database on 14 Dec 2026 (migration v102_no_mayor_as_president).
-- Class governance is a small body inside the classroom and answers to SAILS. Until now three functions let any
-- Class Mayor stand in as President whenever no SAILS President account existed (a v46 transition rule).
-- After this file: with no SAILS President account the seat is simply vacant (nobody holds President powers,
-- except a deputy the President named earlier while that period lasts). The role is then given in the database.
-- v2_president_exists() stays: the role guard still uses it so a SAILS President can be given only when none exists.
-- Undo: the old bodies are kept at the end of this file, commented out (taken from the live database on 14 Dec 2026).

create or replace function public.v2_is_real_president() returns boolean
language sql stable security definer set search_path to '' as $$
  select coalesce(public.v2_role() = 'sails_president', false)
$$;

create or replace function public.v2__president_ids() returns setof uuid
language sql stable security definer set search_path to '' as $$
  select user_id from public.v2_profiles where role = 'sails_president'
$$;

-- v2__directive_make_for: only the one condition changes (the Class Mayor branch is removed).
create or replace function public.v2__directive_make_for(p_issuer uuid, p_assignee uuid, p_title text, p_details text, p_due date, p_link text, p_batch uuid)
returns uuid language plpgsql security definer set search_path to '' as $function$
declare i public.v2_profiles; a public.v2_profiles; rid uuid; src text;
begin
  select * into i from public.v2_profiles where user_id = p_issuer;
  select * into a from public.v2_profiles where user_id = p_assignee;
  if i.user_id is null or a.user_id is null or i.user_id = a.user_id then return null; end if;
  if not (public.v2__directive_may(i.role, a.role)
          or (i.role = 'sails_president' and public.v2__directive_may('president', a.role))) then return null; end if;
  src := case when a.role in ('vp_internal', 'vp_external', 'secretary', 'treasurer', 'auditor', 'pio', 'general_marshal') then 'the President' when i.role = 'vp_internal' then 'the VP Internal' when i.role = 'vp_external' then 'the VP External' when i.role = 'general_marshal' then 'the General Marshal' else 'the Class Mayor' end;
  insert into public.v2_directives(title, details, assignee_id, assignee_name, assignee_role, due_on, priority, link_note, issued_by, issued_by_name, issuer_role, batch_id)
  values (btrim(p_title), nullif(btrim(coalesce(p_details, '')), ''), a.user_id, a.full_name, a.role, p_due, 'normal', p_link, i.user_id, i.full_name, i.role, p_batch) returning id into rid;
  perform public.v2__directive_push(a.user_id, 'New directive from ' || src, btrim(p_title) || case when p_due is not null then ' · due ' || to_char(p_due, 'Mon FMDD') else '' end || '. Open SAILS ’28 to receive it.');
  return rid;
end $function$;

-- ===== UNDO (old bodies, commented out) =====
-- create or replace function public.v2_is_real_president() returns boolean language sql stable security definer set search_path to '' as $$
--   select coalesce(public.v2_role() = 'sails_president' or (public.v2_role() = 'mayor' and not public.v2_president_exists()), false) $$;
-- create or replace function public.v2__president_ids() returns setof uuid language sql stable security definer set search_path to '' as $$
--   select user_id from public.v2_profiles where role = 'sails_president'
--   union
--   select user_id from public.v2_profiles where role = 'mayor' and not exists (select 1 from public.v2_profiles where role = 'sails_president') $$;
-- v2__directive_make_for: restore the condition
--   if not (public.v2__directive_may(i.role, a.role)
--           or ((i.role = 'sails_president' or (i.role = 'mayor' and not public.v2_president_exists())) and public.v2__directive_may('president', a.role))) then return null; end if;
