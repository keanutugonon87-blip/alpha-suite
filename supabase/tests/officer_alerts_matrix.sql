-- Before/after check for v106c (who can register a phone for alerts). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception.
-- Every real account, a temporary account for each role that has none, one with no role: can it register a phone, can it press "Send me a test".
-- Expected: before, only the President and the VPs could register; after, every account with a role can (the stale PIO and the no-role account cannot).
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
do $s$
declare r text; uid uuid;
begin
  insert into acct select user_id, role, full_name, false from public.v2_profiles where role <> 'pending';
  foreach r in array array['mayor','vp_internal','vp_external','secretary','treasurer','class_treasurer','class_secretary','auditor','marshall','pio','general_marshal','dept_marshal','sails_president'] loop
    if not exists (select 1 from acct where role = r) then
      uid := gen_random_uuid();
      perform set_config('request.jwt.claim.sub', '', true);
      insert into auth.users(id, email) values (uid, 'zz-test-' || r || '@invalid.example');
      insert into public.v2_profiles(user_id, email, full_name, role) values (uid, 'zz-test-' || r || '@invalid.example', 'ZZ Test ' || r, 'pending') on conflict (user_id) do nothing;
      update public.v2_profiles set role = r where user_id = uid;
      insert into acct values (uid, r, 'ZZ Test ' || r, true);
    end if;
  end loop;
  uid := gen_random_uuid();
  perform set_config('request.jwt.claim.sub', '', true);
  insert into auth.users(id, email) values (uid, 'zz-test-norole@invalid.example');
  delete from public.v2_profiles where user_id = uid;
  insert into acct values (uid, null, 'ZZ no role', true);
  uid := gen_random_uuid();
  perform set_config('request.jwt.claim.sub', '', true);
  insert into auth.users(id, email) values (uid, 'zz-test-pending@invalid.example');
  insert into public.v2_profiles(user_id, email, full_name, role) values (uid, 'zz-test-pending@invalid.example', 'ZZ Test pending', 'pending') on conflict (user_id) do nothing;
  insert into acct values (uid, 'pending', 'ZZ Test pending', true);
end $s$;
create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  raise exception 'OK';
exception when others then
  if sqlerrm = 'OK' then return 'allowed'; end if;
  if sqlerrm in ('Only the Mayor or Vice Mayor can get sign-up alerts','Sign in with an approved officer account to get alerts','Officers only','Staff only') then return 'refused'; end if;
  return 'error: ' || sqlerrm;
end $f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record;
begin
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    insert into res values (p, a.user_id, 'register a phone', pg_temp.try($q$select public.v2_push_subscribe_staff('https://zz.invalid/endpoint', 'k', 'a')$q$));
    insert into res values (p, a.user_id, 'send me a test', pg_temp.try($q$select public.v2_push_test()$q$));
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
end $f$;
select pg_temp.snap('before');
do $d$ declare jid uuid := (select user_id from acct where role = 'sails_president' and not temp limit 1); begin
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_set((select user_id from acct where role = 'general_marshal' and not temp limit 1), current_date, current_date + 3);
  perform pg_temp.snap('before_dep_gm');
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_revoke();
end $d$;
-- ---- copy of supabase/v106c_officer_alerts.sql ----
-- v106c: every signed-in officer can register a phone for alerts. DRAFT, NOT APPLIED.
-- Found 20 Dec 2026 on the Class Mayor's account: "Alerts are on" on the phone, "the server has no record of it", turning alerts off and on did nothing,
-- and the toast said "Only the Mayor or Vice Mayor can get sign-up alerts". v2_push_subscribe_staff only let the VPs and the President register a
-- phone (an old check from when it was for sign-up alerts), so the Class Mayor, Secretary, Treasurer, Auditor, PIO, Marshals and General Marshal
-- could not. The database holds no officer phones at all today (0 officer devices, 5 student devices), so nobody gets directive or report alerts.
-- Change: any account that has a role (not pending, not an account with no role) may register a phone and send itself a test, the General Marshal
-- and the SAILS Marshals included (v2_is_staff() leaves them out, so the test button refused them too).
-- Undo: the old functions are at the end, commented out (taken from the live database on 20 Dec 2026).
-- Check: supabase/tests/officer_alerts_matrix.sql

CREATE OR REPLACE FUNCTION public.v2_push_subscribe_staff(p_endpoint text, p_p256dh text, p_auth text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if coalesce(public.v2_role(), 'pending') = 'pending' then raise exception 'Sign in with an approved officer account to get alerts'; end if;
  insert into public.v2_push_subs(endpoint,p256dh,auth,user_id) values (p_endpoint,p_p256dh,p_auth,auth.uid())
  on conflict (endpoint) do update set p256dh=excluded.p256dh, auth=excluded.auth, user_id=auth.uid();
end $function$;

CREATE OR REPLACE FUNCTION public.v2_push_test()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare n integer;
begin
  if coalesce(public.v2_role(), 'pending') = 'pending' then raise exception 'Officers only'; end if;
  select count(*)::int into n from public.v2_push_subs where user_id = auth.uid();
  if n = 0 then return 0; end if;
  perform public.v2__directive_push(auth.uid(), '🔔 Alert test', 'If you felt a buzz or saw this, alerts work on this phone.');
  return n;
end $function$;


-- ---- end copy ----
select pg_temp.snap('after');
do $d$ declare jid uuid := (select user_id from acct where role = 'sails_president' and not temp limit 1); begin
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_set((select user_id from acct where role = 'general_marshal' and not temp limit 1), current_date, current_date + 3);
  perform pg_temp.snap('after_dep_gm');
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_revoke();
end $d$;
do $c$
declare diffs text; allp text;
begin
  select string_agg(format('[%s] %s (%s) %s: %s -> %s', b.phase, coalesce(a.role, 'no role'), a.label, b.probe, b.outcome, c.outcome), E'\n' order by b.phase, a.role nulls first, a.label, b.probe) into diffs
    from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') join acct a on a.user_id = b.user_id
    where b.phase = 'before' and b.outcome is distinct from c.outcome;
  select string_agg(format('%s (%s): register=%s test=%s', coalesce(a.role,'no role'), a.label, r1.outcome, r2.outcome), E'\n' order by a.role nulls first, a.label) into allp
    from acct a join res r1 on r1.user_id = a.user_id and r1.phase = 'after' and r1.probe = 'register a phone' join res r2 on r2.user_id = a.user_id and r2.phase = 'after' and r2.probe = 'send me a test';
  raise exception E'BEFORE -> AFTER differences (plain):\n%\n\nAFTER:\n%', coalesce(diffs, '(none)'), allp;
end $c$;
