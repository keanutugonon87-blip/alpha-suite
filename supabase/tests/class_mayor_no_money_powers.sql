-- Rolled-back test for v124 (Class Mayor has no money powers). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception; nothing is saved.
-- Records, for every account, BEFORE and AFTER the v124 statements: can(...) for the five capabilities, delete a charge, update an entry, verify the current month,
-- approve a pending expense. Expected differences: only the Class Mayor accounts lose the five powers. Anything else is a bug.
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table seedinfo(s_unit uuid, s_ch uuid, s_en uuid, s_pe uuid);
do $s$
declare r text; uid uuid; own_unit uuid; ch uuid; en uuid; pe uuid;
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
  select id into ch from public.v2_charges where unit_id = own_unit limit 1;
  select id into en from public.v2_entries where unit_id = own_unit and kind = 'collection' limit 1;
  select id into pe from public.v2_entries where unit_id = own_unit and kind = 'expense' and amount < 500 limit 1;
  perform set_config('request.jwt.claim.sub', '', true);
  update public.v2_entries set status = 'pending' where id = pe;   -- seed: a small expense waiting for approval
  insert into seedinfo values (own_unit, ch, en, pe);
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
  return 'blocked: ' || left(sqlerrm, 60);
end $f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; ch uuid := (select s_ch from seedinfo); en uuid := (select s_en from seedinfo); pe uuid := (select s_pe from seedinfo); cap text; i int := 0;
begin
  for a in select * from acct loop
    foreach cap in array array['charges.delete','entries.update','entries.approve','entries.second_approve','month.verify'] loop
      insert into res values (p, a.user_id, '1 can ' || cap, pg_temp.asq(a.user_id, format($q$select 1 where public.v2_can(%L)$q$, cap)));
    end loop;
    insert into res values (p, a.user_id, '2 delete a charge', pg_temp.asq(a.user_id, format($q$delete from public.v2_charges where id = %L$q$, ch)));
    insert into res values (p, a.user_id, '3 update an entry', pg_temp.asq(a.user_id, format($q$update public.v2_entries set amount = amount where id = %L$q$, en)));
    insert into res values (p, a.user_id, '4 verify the current month', pg_temp.asq(a.user_id, $q$select public.v2_verify_month(to_char(now() at time zone 'Asia/Manila', 'YYYY-MM'), 0, 'zz test note')$q$));
    insert into res values (p, a.user_id, '5 approve a small expense', pg_temp.asq(a.user_id, format($q$select public.v2_approve_entry(%L)$q$, pe)));
  end loop;
end $f$;
select pg_temp.snap('before');

-- ===== the v124 statements =====
delete from public.v2_role_capabilities where role = 'mayor' and capability in ('charges.delete', 'entries.update', 'entries.approve', 'entries.second_approve', 'month.verify');
update public.v2_capabilities set note = 'class_treasurer, treasurer' where code = 'charges.delete';
update public.v2_capabilities set note = 'class_treasurer, treasurer' where code = 'entries.update';
update public.v2_capabilities set note = '(no holder)' where code = 'entries.approve';
update public.v2_capabilities set note = 'secretary, treasurer, vp_internal, vp_external' where code = 'entries.second_approve';
update public.v2_capabilities set note = 'auditor, class_treasurer, treasurer, vp_internal, vp_external' where code = 'month.verify';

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
select pg_temp.patchfn('v2_approve_entry', $p$'Only the Mayor can approve this entry'$p$, $p$'This entry needs an approver that is not set up yet. Ask the SAILS President'$p$);
select pg_temp.patchfn('v2_verify_month', $p$'Only the Auditor, Vice Mayor, Treasurer or Mayor can verify a month'$p$, $p$'Only the Auditor, a SAILS VP or a Treasurer can verify a month'$p$);


select pg_temp.snap('after');

do $c$
declare cmp text; same int; caps text;
begin
  select string_agg(format('%s (%s) %s: %s -> %s', coalesce(a.role, 'no role'), case when a.temp then 'temp account' else 'real account' end, b.probe, b.outcome, c.outcome), E'\n' order by a.role nulls first, a.temp, b.probe)
    into cmp from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after'
    left join acct a on a.user_id = b.user_id where b.phase = 'before' and b.outcome is distinct from c.outcome;
  select count(*) into same from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after' where b.phase = 'before' and b.outcome is not distinct from c.outcome;
  select format('capabilities=%s role rows=%s | mayor rows=%s', (select count(*) from public.v2_capabilities), (select count(*) from public.v2_role_capabilities), (select count(*) from public.v2_role_capabilities where role = 'mayor')) into caps;
  select caps || E'\n' || string_agg(c2.code || ': ' || coalesce((select string_agg(role, ',' order by role) from public.v2_role_capabilities where capability = c2.code), '(none)'), E'\n' order by c2.code)
    into caps from public.v2_capabilities c2 where c2.code in ('charges.delete','entries.update','entries.approve','entries.second_approve','month.verify');
  raise exception E'DIFFS (before -> after):\n%\n\nunchanged probes: %\n\n%', coalesce(cmp, '(none)'), same, caps;
end $c$;
