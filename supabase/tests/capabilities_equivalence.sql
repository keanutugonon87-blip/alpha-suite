-- Equivalence check for the capability layer (Phase 2b onward). SAFE TO RUN ON PRODUCTION: one transaction that
-- always ends with an exception, so nothing is saved. Read the PASS/FAIL lines in the error text.
-- For every capability listed in the `legacy` table below, and for each of the 13 working roles, it checks that
-- v2_can(capability) gives the same answer as the rule it replaces. Roles that have no real account are given a
-- temporary account inside the transaction (it disappears with the rollback), so every role is tested.
-- Add one `legacy` row per capability as each policy is moved onto v2_can() in 2b.
do $t$
declare
  res text[] := '{}'; rec record; leg record; got boolean; want boolean; n_pass int := 0; n_fail int := 0; r text; uid uuid;
begin
  create temp table legacy(cap text, rule text) on commit drop;
  create temp table acct(role text, user_id uuid, temp boolean) on commit drop;
  -- rule = the exact SQL boolean expression the policy used today, e.g. 'public.v2_has_role(''treasurer'',''mayor'')'
  -- insert into legacy values ('finance.record', 'public.v2_has_role(''treasurer'',''mayor'')');
  if (select count(*) from legacy) = 0 then
    raise exception 'NO LEGACY RULES LISTED YET: nothing was compared. Add rows to the legacy table.';
  end if;

  insert into acct select distinct on (role) role, user_id, false from public.v2_profiles where role <> 'pending' order by role;
  foreach r in array array['mayor','vp_internal','vp_external','secretary','treasurer','class_treasurer','class_secretary',
                           'auditor','marshall','pio','general_marshal','dept_marshal','sails_president'] loop
    if not exists (select 1 from acct where role = r) then
      uid := gen_random_uuid();
      perform set_config('request.jwt.claim.sub', '', true);   -- the role guard only lets the President change roles
      insert into auth.users(id, email) values (uid, 'zz-test-' || r || '@invalid.example');
      insert into public.v2_profiles(user_id, email, full_name, role) values (uid, 'zz-test-' || r || '@invalid.example', 'ZZ Test ' || r, 'pending') on conflict (user_id) do nothing;
      update public.v2_profiles set role = r where user_id = uid;
      insert into acct values (r, uid, true);
    end if;
  end loop;

  for rec in select * from acct order by role loop
    perform set_config('request.jwt.claim.sub', rec.user_id::text, true);
    for leg in select * from legacy loop
      got := public.v2_can(leg.cap);
      execute 'select coalesce(' || leg.rule || ', false)' into want;
      if got is not distinct from want then n_pass := n_pass + 1;
      else n_fail := n_fail + 1; res := res || format('FAIL %s as %s: v2_can=%s, old rule=%s', leg.cap, rec.role, got, want); end if;
    end loop;
  end loop;

  raise exception E'%\npass=% fail=% roles tested=% (of which temporary accounts=%)', array_to_string(res, E'\n'), n_pass, n_fail,
    (select count(*) from acct), (select count(*) from acct where temp);
end $t$;
