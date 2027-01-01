-- Rolled-back test for v130 (no funds request from a Class Mayor). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception; nothing is saved.
-- Every account tries to send a funds, an activity and an "other" request, before and after. Expected: only the Class Mayor ever passed; after v130 a funds request is refused, activity and other still pass.
begin;
create temp table acct(user_id uuid, role text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
do $s$
declare r text; uid uuid;
begin
  insert into acct select user_id, role, false from public.v2_profiles where role <> 'pending';
  foreach r in array array['mayor','vp_internal','treasurer','class_treasurer','sails_president'] loop
    if not exists (select 1 from acct where role = r) then
      uid := gen_random_uuid(); perform set_config('request.jwt.claim.sub', '', true);
      insert into auth.users(id, email) values (uid, 'zz-test-' || r || '@invalid.example');
      insert into public.v2_profiles(user_id, email, full_name, role) values (uid, 'zz-test-' || r || '@invalid.example', 'ZZ Test ' || r, 'pending') on conflict (user_id) do nothing;
      update public.v2_profiles set role = r where user_id = uid;
      insert into acct values (uid, r, true);
    end if;
  end loop;
end $s$;
create function pg_temp.asq(p_uid uuid, p_sql text) returns text language plpgsql as $f$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  execute p_sql;
  raise exception 'OK';
exception when others then
  if sqlerrm = 'OK' then return 'passed'; end if;
  return 'blocked: ' || left(sqlerrm, 60);
end $f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; k text;
begin
  for a in select * from acct loop
    foreach k in array array['funds', 'activity', 'other'] loop
      insert into res values (p, a.user_id, 'send a ' || k || ' request', pg_temp.asq(a.user_id, format($q$select public.v2_class_ask(%L, 'ZZ trial request', 'ZZ details', 100)$q$, k)));
    end loop;
  end loop;
end $f$;
select pg_temp.snap('before');
-- ===== v130 statements (identical to supabase/v130_no_class_fund_requests.sql) =====
create or replace function public.v2_class_ask(p_kind text, p_title text, p_details text, p_amount numeric) returns uuid language plpgsql security definer set search_path = '' as $f$
declare rid uuid; v record;
begin
  if not public.v2_can('classask.send') then raise exception 'Only the Class Mayor sends a request up'; end if;
  if p_kind = 'funds' then raise exception 'A Class Mayor does not request funds'; end if;
  insert into public.v2_class_asks(from_name, kind, title, details, amount)
  values (public.v2__who(), case when p_kind = 'activity' then p_kind else 'other' end, btrim(p_title), nullif(btrim(coalesce(p_details, '')), ''), p_amount) returning id into rid;
  for v in select user_id from public.v2_profiles where role = 'vp_internal' loop
    perform public.v2__directive_push(v.user_id, 'Request from the Class Mayor', btrim(p_title));
  end loop;
  return rid;
end $f$;

select pg_temp.snap('after');
do $c$
declare cmp text; same int; own text;
begin
  select string_agg(format('%s (%s) %s: %s -> %s', coalesce(a.role, '?'), case when a.temp then 'temp' else 'real' end, b.probe, b.outcome, c.outcome), E'\n' order by a.role, b.probe) into cmp
    from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after' join acct a on a.user_id = b.user_id where b.phase = 'before' and b.outcome is distinct from c.outcome;
  select count(*) into same from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after' where b.phase = 'before' and b.outcome is not distinct from c.outcome;
  select string_agg(distinct a.role || ' ' || b.probe || ' = ' || b.outcome, E'\n') into own from res b join acct a on a.user_id = b.user_id where b.phase = 'after' and b.outcome = 'passed';
  raise exception E'DIFFS (before -> after):\n%\n\nunchanged probes: %\n\nWHO CAN SEND AFTER v130:\n%', coalesce(cmp, '(none)'), same, coalesce(own, '(nobody)');
end $c$;
