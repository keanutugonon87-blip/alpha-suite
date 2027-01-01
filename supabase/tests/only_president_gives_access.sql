-- Rolled-back test for v128 (only the SAILS President links officers / gives access). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception; nothing is saved.
-- Records, for every account, BEFORE and AFTER the v128 statements: can(officers.link_any), link a class officer to a student of the mayor's class, unlink an officer, link himself, change a role.
-- Expected differences: only the VP Internal and the Class Mayor lose linking. The SAILS President keeps everything. Role changes stay blocked for everyone but the President (they already were).
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table seedinfo(s_unit uuid, s_ct1 uuid, s_ct2 uuid, s_pend uuid, s_m1 uuid, s_m2 uuid);
do $s$
declare r text; uid uuid; own_unit uuid; ct1 uuid := gen_random_uuid(); ct2 uuid := gen_random_uuid(); pn uuid := gen_random_uuid(); m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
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
  perform set_config('request.jwt.claim.sub', '', true);
  insert into auth.users(id, email) values (ct1, 'zz-ct1@invalid.example'), (ct2, 'zz-ct2@invalid.example'), (pn, 'zz-pend@invalid.example');
  insert into public.v2_profiles(user_id, email, full_name, role) values (ct1, 'zz-ct1@invalid.example', 'ZZ Class Treasurer 1', 'pending'), (ct2, 'zz-ct2@invalid.example', 'ZZ Class Treasurer 2', 'pending'), (pn, 'zz-pend@invalid.example', 'ZZ Pending', 'pending') on conflict (user_id) do nothing;
  update public.v2_profiles set role = 'class_treasurer' where user_id in (ct1, ct2);
  insert into public.v2_members(id, student_no, full_name, status, unit_id) values (m1, 'ZZ-L1', 'ZZ Link Student 1', 'active', own_unit), (m2, 'ZZ-L2', 'ZZ Link Student 2', 'active', own_unit);
  insert into public.v2_member_accounts(member_id, user_id, kind, last_login_at) values (m2, ct2, 'officer', now());   -- an existing link, for the unlink probe
  insert into seedinfo values (own_unit, ct1, ct2, pn, m1, m2);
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
  if sqlerrm like 'OK:%' then return case when sqlerrm = 'OK:0' then 'no rows' else 'passed' end; end if;
  return 'blocked: ' || left(sqlerrm, 70);
end $f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; s seedinfo%rowtype;
begin
  select * into s from seedinfo;
  for a in select * from acct loop
    insert into res values (p, a.user_id, '1 can officers.link_any', pg_temp.asq(a.user_id, $q$select 1 where public.v2_can('officers.link_any')$q$));
    insert into res values (p, a.user_id, '2 link a class officer to a student of the mayor''s class', pg_temp.asq(a.user_id, format($q$select public.v2_link_officer(%L, %L)$q$, s.s_ct1, s.s_m1)));
    insert into res values (p, a.user_id, '3 unlink a class officer', pg_temp.asq(a.user_id, format($q$select public.v2_unlink_officer(%L)$q$, s.s_ct2)));
    insert into res values (p, a.user_id, '4 link himself to a student', pg_temp.asq(a.user_id, format($q$select public.v2_link_officer(%L, %L)$q$, a.user_id, s.s_m1)));
    insert into res values (p, a.user_id, '5 change a role (give access)', pg_temp.asq(a.user_id, format($q$update public.v2_profiles set role = 'class_secretary' where user_id = %L$q$, s.s_pend)));
  end loop;
end $f$;
select pg_temp.snap('before');
-- ===== v128 statements (identical to supabase/v128_only_president_gives_access.sql) =====
delete from public.v2_role_capabilities where role = 'vp_internal' and capability = 'officers.link_any';
update public.v2_capabilities set label = 'Link or unlink an officer account to a student', note = 'sails_president (the SAILS President only)' where code = 'officers.link_any';

create or replace function public.v2_link_officer(p_user uuid, p_member uuid) returns void language plpgsql security definer set search_path = '' as $f$
declare nm text; tr text;
begin
  if not public.v2_can('officers.link_any') then raise exception 'Only the SAILS President links an officer account to a student'; end if;
  select role into tr from public.v2_profiles where user_id = p_user;
  if tr is null then raise exception 'Unknown officer account'; end if;
  perform 1 from public.v2_members where id = p_member and status = 'active';
  if not found then raise exception 'Pick an active student'; end if;
  delete from auth.users where id in (select user_id from public.v2_member_accounts where member_id = p_member and user_id <> p_user and kind = 'student');
  if exists (select 1 from public.v2_member_accounts where member_id = p_member and user_id <> p_user) then raise exception 'That student is already linked to another officer'; end if;
  delete from public.v2_member_accounts where user_id = p_user and member_id <> p_member;
  insert into public.v2_member_accounts(member_id, user_id, kind, last_login_at) values (p_member, p_user, 'officer', now()) on conflict (member_id) do update set kind = 'officer';
  select full_name into nm from public.v2_profiles where user_id = auth.uid();
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id) values (auth.uid(), nm, 'LINK', 'v2_member_accounts', p_user::text);
end $f$;

create or replace function public.v2_unlink_officer(p_user uuid) returns void language plpgsql security definer set search_path = '' as $f$
begin
  if not public.v2_can('officers.link_any') then raise exception 'Only the SAILS President unlinks an officer account from a student'; end if;
  delete from public.v2_member_accounts where user_id = p_user and kind = 'officer';
end $f$;

select pg_temp.snap('after');

do $c$
declare cmp text; same int; caps text;
begin
  select string_agg(format('%s (%s) %s: %s -> %s', coalesce(a.role, 'no role'), case when a.temp then 'temp account' else 'real account' end, b.probe, b.outcome, c.outcome), E'\n' order by a.role nulls first, a.temp, b.probe)
    into cmp from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after'
    left join acct a on a.user_id = b.user_id where b.phase = 'before' and b.outcome is distinct from c.outcome;
  select count(*) into same from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after' where b.phase = 'before' and b.outcome is not distinct from c.outcome;
  select format('capabilities=%s role rows=%s | officers.link_any held by: %s', (select count(*) from public.v2_capabilities), (select count(*) from public.v2_role_capabilities), coalesce((select string_agg(role, ',' order by role) from public.v2_role_capabilities where capability = 'officers.link_any'), '(none)')) into caps;
  raise exception E'DIFFS (before -> after):\n%\n\nunchanged probes: %\n\n%\n\nprobe accounts: %', coalesce(cmp, '(none)'), same, caps, (select string_agg(coalesce(role,'?') || case when temp then '(temp)' else '(real)' end, ', ' order by role) from acct);
end $c$;
