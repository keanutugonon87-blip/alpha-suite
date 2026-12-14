-- Vacancy check for v102. SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception, nothing is saved.
-- The v102 statements are copied in below and run inside the same transaction, then for the President present and then simulated away
-- checks that no Class Mayor passes the President tests. Read the PASS/FAIL lines in the error text.
begin;
-- ---- copy of supabase/v102_no_mayor_as_president.sql (functions only) ----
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

-- ---- end copy ----
do $t$
declare res text[] := '{}'; m record; pres record; got boolean; n_pass int := 0; n_fail int := 0; rid uuid;
begin
  select * into pres from public.v2_profiles where role = 'sails_president' limit 1;
  for m in select user_id from public.v2_profiles where role = 'mayor' loop
    perform set_config('request.jwt.claim.sub', m.user_id::text, true);
    got := public.v2_is_president();
    if got is false then n_pass := n_pass + 1; else n_fail := n_fail + 1; res := res || 'FAIL mayor is President (President present)'; end if;
  end loop;
  perform set_config('request.jwt.claim.sub', pres.user_id::text, true);
  if public.v2_is_president() and public.v2_is_real_president() then n_pass := n_pass + 1; else n_fail := n_fail + 1; res := res || 'FAIL the SAILS President no longer passes the President test'; end if;
  perform set_config('request.jwt.claim.sub', '', true);
  update public.v2_profiles set role = 'pending' where user_id = pres.user_id;   -- simulate the SAILS President away
  for m in select user_id from public.v2_profiles where role = 'mayor' loop
    perform set_config('request.jwt.claim.sub', m.user_id::text, true);
    if public.v2_is_president() is false and public.v2_is_real_president() is false then n_pass := n_pass + 1;
    else n_fail := n_fail + 1; res := res || 'FAIL mayor still passes the President test (vacant)'; end if;
  end loop;
  if (select count(*) from public.v2__president_ids()) = 0 then n_pass := n_pass + 1; else n_fail := n_fail + 1; res := res || 'FAIL president_ids not empty when vacant'; end if;
  raise exception E'%\npass=% fail=%', array_to_string(res, E'\n'), n_pass, n_fail;
end $t$;
