-- Equivalence check for the capability layer (Phase 2b onward). SAFE TO RUN ON PRODUCTION: one transaction that
-- always ends with an exception, so nothing is saved. Read the PASS/FAIL lines in the error text.
-- For every capability listed in the `legacy` table below, and for every account that exists, it checks that
-- v2_can(capability) gives the same answer as the rule it replaces. Roles with no account are reported as
-- NOT TESTED (never as passed). Add one row per capability as each policy is swapped in 2b.
do $t$
declare
  res text[] := '{}'; rec record; leg record; got boolean; want boolean; n_pass int := 0; n_fail int := 0; n_skip int := 0;
begin
  create temp table legacy(cap text, rule text) on commit drop;
  -- rule = the exact SQL boolean expression the policy used today, e.g. 'public.v2_has_role(''treasurer'',''mayor'')'
  -- insert into legacy values ('finance.record', 'public.v2_has_role(''treasurer'',''mayor'')');
  if (select count(*) from legacy) = 0 then
    raise exception 'NO LEGACY RULES LISTED YET: nothing was compared. Add rows to the legacy table.';
  end if;

  for rec in select distinct on (role) role, user_id from public.v2_profiles where role <> 'pending' order by role loop
    perform set_config('request.jwt.claim.sub', rec.user_id::text, true);
    for leg in select * from legacy loop
      got := public.v2_can(leg.cap);
      execute 'select coalesce(' || leg.rule || ', false)' into want;
      if got is not distinct from want then n_pass := n_pass + 1;
      else n_fail := n_fail + 1; res := res || format('FAIL %s as %s: v2_can=%s, old rule=%s', leg.cap, rec.role, got, want); end if;
    end loop;
  end loop;

  -- roles without an account cannot be impersonated here
  for rec in select r from unnest(array['mayor','vp_internal','vp_external','secretary','treasurer','class_treasurer','class_secretary',
                                        'auditor','marshall','pio','general_marshal','dept_marshal','sails_president']) r
             where not exists (select 1 from public.v2_profiles p where p.role = r) loop
    n_skip := n_skip + 1; res := res || format('NOT TESTED: no account has the role %s', rec.r);
  end loop;

  raise exception E'%\npass=% fail=% roles not tested=%', array_to_string(res, E'\n'), n_pass, n_fail, n_skip;
end $t$;
