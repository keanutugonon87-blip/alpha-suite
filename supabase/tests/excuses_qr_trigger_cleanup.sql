-- Rolled-back test for v123 (excuses move to SAILS officers, Secretary can reset PINs, two trigger functions closed).
-- SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception; nothing is saved. Read the result from the error text.
-- For every real account (and a temporary account for each role that has none) it records BEFORE and AFTER the v123 statements:
--   can(charges.waive / discipline.decide_excuse / members.pin_reset), excuse a student from a charge, reset a PIN of the own class,
--   accept a violation excuse, set a follow-up due date (trigger v2_violation_followup_guard), add 4 evidence photos (trigger v2_vphoto_guard).
-- Expected differences: see the header of v123. Anything else is a bug.
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table seedinfo(s_unit uuid, s_mo uuid, s_ch uuid, s_vi uuid);
do $s$
declare r text; uid uuid; own_unit uuid; mo uuid; ch uuid; vi uuid;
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
  select unit_id into own_unit from public.v2_seat_holders s join acct a on a.user_id = s.user_id where a.role = 'mayor' and s.status in ('active','acting') and s.unit_id is not null limit 1;
  select id into mo from public.v2_members where unit_id = own_unit and status = 'active' limit 1;
  select id into ch from public.v2_charges where unit_id = own_unit limit 1;
  select id into vi from public.v2_violations where unit_id = own_unit and status not in ('resolved','rejected') limit 1;
  perform set_config('request.jwt.claim.sub', '', true);
  update public.v2_violations set excuse_status = 'pending', excuse_note = 'zz test' where id = vi;   -- seed: an excuse waiting for a decision
  insert into seedinfo values (own_unit, mo, ch, vi);
end $s$;
create function pg_temp.asq(p_uid uuid, p_sql text) returns text language plpgsql as $f$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  execute p_sql;
  get diagnostics n = row_count;
  raise exception 'OK:%', n;
exception when others then
  if sqlerrm like 'OK:%' then return case when sqlerrm = 'OK:0' then 'no rows (row security)' else 'passed' end; end if;
  return 'blocked: ' || left(sqlerrm, 80);
end $f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; mo uuid := (select s_mo from seedinfo); ch uuid := (select s_ch from seedinfo); vi uuid := (select s_vi from seedinfo);
begin
  for a in select * from acct loop
    insert into res values (p, a.user_id, '1 can charges.waive', pg_temp.asq(a.user_id, $q$select 1 where public.v2_can('charges.waive')$q$));
    insert into res values (p, a.user_id, '2 can discipline.decide_excuse', pg_temp.asq(a.user_id, $q$select 1 where public.v2_can('discipline.decide_excuse')$q$));
    insert into res values (p, a.user_id, '3 can members.pin_reset', pg_temp.asq(a.user_id, $q$select 1 where public.v2_can('members.pin_reset')$q$));
    insert into res values (p, a.user_id, '4 excuse a student from a charge', pg_temp.asq(a.user_id, format($q$select public.v2_waive_charge(%L, %L, 'zz test reason')$q$, ch, mo)));
    insert into res values (p, a.user_id, '5 reset PIN, own class', pg_temp.asq(a.user_id, format($q$select public.v2_reset_member_pin(%L)$q$, mo)));
    insert into res values (p, a.user_id, '6 accept a violation excuse', pg_temp.asq(a.user_id, format($q$update public.v2_violations set excuse_status = 'accepted' where id = %L$q$, vi)));
    insert into res values (p, a.user_id, '7 follow-up due date (trigger)', pg_temp.asq(a.user_id, format($q$update public.v2_violations set due_on = (now() at time zone 'Asia/Manila')::date + 3 where id = %L$q$, vi)));
    insert into res values (p, a.user_id, '8 four evidence photos (trigger)', pg_temp.asq(a.user_id, format($q$do $d$ begin
        insert into public.v2_violation_photos(violation_id, photo) values (%L, 'data:zz1'), (%L, 'data:zz2'), (%L, 'data:zz3');
        begin insert into public.v2_violation_photos(violation_id, photo) values (%L, 'data:zz4'); raise exception 'fourth photo was accepted';
        exception when others then if sqlerrm not like 'At most 3%%' then raise; end if; end;
      end $d$$q$, vi, vi, vi, vi)));
  end loop;
end $f$;
select pg_temp.snap('before');
create temp table priv(phase text, fn text, anon boolean, authed boolean);
insert into priv select 'before', p.proname, has_function_privilege('anon', p.oid, 'execute'), has_function_privilege('authenticated', p.oid, 'execute') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('v2_violation_followup_guard', 'v2_vphoto_guard');

-- ===== the v123 statements (same as supabase/v123_excuses_qr_and_trigger_clean_up.sql) =====
update public.v2_capabilities set note = 'treasurer, vp_internal, vp_external, president' where code = 'charges.waive';
insert into public.v2_role_capabilities(role, capability) values ('president', 'charges.waive');
update public.v2_capabilities set note = 'vp_internal, vp_external' where code = 'discipline.decide_excuse';
delete from public.v2_role_capabilities where capability = 'discipline.decide_excuse' and role = 'mayor';
update public.v2_capabilities set note = 'treasurer, vp_internal, vp_external, secretary, sails_president' where code = 'members.pin_reset';
insert into public.v2_role_capabilities(role, capability) values ('secretary', 'members.pin_reset');
create function pg_temp.patchfn(p_name text, p_old text, p_new text, p_count int default 1) returns void language plpgsql as $f$
declare o oid; def text; n int;
begin
  if (select count(*) from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace where ns.nspname = 'public' and p.proname = p_name) <> 1 then
    raise exception 'patchfn %: expected exactly one function of that name', p_name;
  end if;
  select p.oid into o from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace where ns.nspname = 'public' and p.proname = p_name;
  def := replace(pg_get_functiondef(o), E'\r\n', E'\n');
  n := (length(def) - length(replace(def, p_old, ''))) / length(p_old);
  if n <> p_count then raise exception 'patchfn %: expected % occurrence(s) of the old text, found %', p_name, p_count, n; end if;
  execute replace(def, p_old, p_new);
end $f$;
select pg_temp.patchfn('v2_waive_charge', $p$'Only the SAILS Treasurer or a SAILS VP can excuse a student'$p$, $p$'Only the SAILS Treasurer, a SAILS VP or the SAILS President can excuse a student'$p$);
select pg_temp.patchfn('v2_excuse_guard', $p$'Only the Class Mayor or a Vice President can accept or reject an excuse'$p$, $p$'Only a SAILS Vice President can accept or reject an excuse'$p$);
select pg_temp.patchfn('v2_reset_member_pin', $p$'Only the SAILS Treasurer, a SAILS VP or the SAILS President can reset a PIN'$p$, $p$'Only the SAILS Treasurer, a SAILS VP, the SAILS Secretary or the SAILS President can reset a PIN'$p$);
revoke execute on function public.v2_violation_followup_guard() from public, anon, authenticated;
revoke execute on function public.v2_vphoto_guard() from public, anon, authenticated;
-- ===== end of the v123 statements =====

select pg_temp.snap('after');
insert into priv select 'after', p.proname, has_function_privilege('anon', p.oid, 'execute'), has_function_privilege('authenticated', p.oid, 'execute') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('v2_violation_followup_guard', 'v2_vphoto_guard');

do $c$
declare cmp text; same int; priv_txt text; caps text;
begin
  select string_agg(format('%s (%s) %s: %s -> %s', coalesce(a.role, 'no role'), case when a.temp then 'temp account' else 'real account' end, b.probe, b.outcome, c.outcome), E'\n' order by a.role nulls first, a.temp, b.probe)
    into cmp from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after'
    left join acct a on a.user_id = b.user_id where b.phase = 'before' and b.outcome is distinct from c.outcome;
  select count(*) into same from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after' where b.phase = 'before' and b.outcome is not distinct from c.outcome;
  select string_agg(phase || ' ' || fn || ': anon=' || anon || ' authenticated=' || authed, E'\n' order by fn, phase desc) into priv_txt from priv;
  select format('capabilities=%s role rows=%s | waive: %s | decide_excuse: %s | pin_reset: %s',
      (select count(*) from public.v2_capabilities), (select count(*) from public.v2_role_capabilities),
      (select string_agg(role, ',' order by role) from public.v2_role_capabilities where capability = 'charges.waive'),
      (select string_agg(role, ',' order by role) from public.v2_role_capabilities where capability = 'discipline.decide_excuse'),
      (select string_agg(role, ',' order by role) from public.v2_role_capabilities where capability = 'members.pin_reset')) into caps;
  raise exception E'DIFFS (before -> after):\n%\n\nunchanged probes: %\n\nFUNCTION PRIVILEGES:\n%\n\n%', coalesce(cmp, '(none)'), same, priv_txt, caps;
end $c$;
