-- Check for v106d: for every account (real accounts, a temporary one per role that has none, a no-role account) the OLD WITH CHECK and the NEW one give the same answer.
-- SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception. Expected: "0 differences".
begin;
create temp table acct(user_id uuid, role text, label text);
create temp table res(label text, role text, policy text, old_ok boolean, new_ok boolean);
do $s$
declare r text; uid uuid;
begin
  insert into acct select user_id, role, full_name from public.v2_profiles where role <> 'pending';
  foreach r in array array['mayor','vp_internal','vp_external','secretary','treasurer','class_treasurer','class_secretary','auditor','marshall','pio','general_marshal','dept_marshal','sails_president'] loop
    if not exists (select 1 from acct where role = r) then
      uid := gen_random_uuid();
      perform set_config('request.jwt.claim.sub', '', true);
      insert into auth.users(id, email) values (uid, 'zz-test-' || r || '@invalid.example');
      insert into public.v2_profiles(user_id, email, full_name, role) values (uid, 'zz-test-' || r || '@invalid.example', 'ZZ Test ' || r, 'pending') on conflict (user_id) do nothing;
      update public.v2_profiles set role = r where user_id = uid;
      insert into acct values (uid, r, 'ZZ Test ' || r);
    end if;
  end loop;
  uid := gen_random_uuid();
  perform set_config('request.jwt.claim.sub', '', true);
  insert into auth.users(id, email) values (uid, 'zz-test-norole@invalid.example');
  delete from public.v2_profiles where user_id = uid;
  insert into acct values (uid, null, 'ZZ no role');
end $s$;
create function pg_temp.pair(p_old text, p_new text, p_policy text) returns void language plpgsql as $f$
declare a record; o boolean; n boolean;
begin
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    execute 'select coalesce(' || p_old || ', false)' into o;
    execute 'select coalesce(' || p_new || ', false)' into n;
    insert into res values (a.label, a.role, p_policy, o, n);
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
end $f$;
select pg_temp.pair($q$(public.v2_has_role(VARIADIC ARRAY['pio','secretary','vice_mayor']) OR public.v2_is_president())$q$, $q$public.v2_can('officers.manage_directory')$q$, 'officers_write_upd');
select pg_temp.pair($q$public.v2_is_president()$q$, $q$public.v2_can('vpdesk.decide')$q$, 'president_decides (activities, meetings, partners)');
select pg_temp.pair($q$(public.v2_role() = ANY (ARRAY['vp_external','vice_mayor']))$q$, $q$public.v2_can('vpdesk.write_external')$q$, 'vp external writes (activities, council, partners, reps)');
select pg_temp.pair($q$(public.v2_role() = ANY (ARRAY['vp_internal','vice_mayor']))$q$, $q$public.v2_can('vpdesk.write_internal')$q$, 'vp internal writes (meetings, resolutions)');
select pg_temp.pair($q$public.v2_has_role(VARIADIC ARRAY['vice_mayor'])$q$, $q$public.v2_can('vpdesk.write_tasks')$q$, 'vp_tasks_write');
select pg_temp.pair($q$public.v2_is_president()$q$, $q$public.v2_can('vpdesk.delegate')$q$, 'vp_deleg_write');
do $c$
declare n int; t int; d text;
begin
  select count(*), count(*) filter (where old_ok is distinct from new_ok) into t, n from res;
  select string_agg(format('%s | %s | %s: old=%s new=%s', policy, coalesce(role,'no role'), label, old_ok, new_ok), E'\n') into d from res where old_ok is distinct from new_ok;
  raise exception E'% comparisons, % differences\n%', t, n, coalesce(d, '');
end $c$;
