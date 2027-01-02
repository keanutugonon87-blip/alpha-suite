-- Rolled-back test for v131 (SAILS Treasurer reads class names). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception; nothing is saved.
-- For every role: how many sections can it read before and after. Expected: only the SAILS Treasurer changes (0 -> all sections); everyone else is identical.
begin;
create temp table acct(user_id uuid, role text, temp boolean);
create temp table res(phase text, user_id uuid, role text, seen int);
do $s$
declare r text; uid uuid;
begin
  insert into acct select user_id, role, false from public.v2_profiles where role <> 'pending';
  foreach r in array array['mayor','vp_internal','treasurer','class_treasurer','sails_president','auditor'] loop
    if not exists (select 1 from acct where role = r) then
      uid := gen_random_uuid();
      insert into auth.users(id, email) values (uid, 'zz-test-' || r || '@invalid.example');
      insert into public.v2_profiles(user_id, email, full_name, role) values (uid, 'zz-test-' || r || '@invalid.example', 'ZZ Test ' || r, 'pending') on conflict (user_id) do nothing;
      update public.v2_profiles set role = r where user_id = uid;
      insert into acct values (uid, r, true);
    end if;
  end loop;
end $s$;
create function pg_temp.cnt(p_uid uuid) returns int language plpgsql as $f$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.v2_units;
  raise exception 'N=%', n;
exception when others then
  if sqlerrm like 'N=%' then return substr(sqlerrm, 3)::int; end if;
  return -1;
end $f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record;
begin
  for a in select * from acct loop insert into res values (p, a.user_id, a.role || case when a.temp then ' (test account)' else '' end, pg_temp.cnt(a.user_id)); end loop;
end $f$;
select pg_temp.snap('before');
drop policy if exists units_read on public.v2_units;
create policy units_read on public.v2_units for select to authenticated
  using (public.v2_can('org.see_all') or id = public.v2__my_unit() or public.v2_can('collections.open'));
select pg_temp.snap('after');
do $o$
declare msg text;
begin
  select string_agg(format('%s | %s | before %s | after %s', b.role, left(b.user_id::text, 8), b.seen, a.seen), E'\n' order by b.role) into msg
  from res b join res a on a.user_id = b.user_id and a.phase = 'after' where b.phase = 'before';
  raise exception E'TRIAL RESULT (rolled back)\n%', msg;
end $o$;
rollback;
