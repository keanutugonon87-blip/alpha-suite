-- Rolled-back test for v114 + v115 (run 26 Dec 2026; nothing saved). States: no inspection open (closed), one open, closed yesterday (grace). Compare before/after.
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table eqres(who text, cap text, got boolean, want boolean);
create temp table seedinfo(mid uuid, unit uuid, ct uuid);
do $s$
declare r text; uid uuid; un uuid; mid uuid; ct uuid;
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
  select id, unit_id into mid, un from public.v2_members where status = 'active' limit 1;
  select user_id into ct from acct where role = 'class_treasurer' limit 1;
  insert into seedinfo values (mid, un, ct);
end $s$;
create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  raise exception 'OK';
exception when others then
  if sqlerrm = 'OK' then return 'passed'; end if;
  if sqlerrm like 'Only %' or sqlerrm in ('Not allowed', 'Staff only') or sqlerrm like 'You can link only%' or sqlerrm like 'You can unlink only%' then return 'blocked'; end if;
  return 'passed';
end $f$;
create function pg_temp.val(p_sql text) returns text language plpgsql as $f$
declare v text;
begin
  execute p_sql into v;
  return coalesce(left(v, 200), '(null)');
exception when others then
  return 'err:' || left(sqlerrm, 60);
end $f$;
create function pg_temp.rd(p_tbl text) returns text language plpgsql as $f$
declare n bigint;
begin
  execute 'set local role authenticated';
  execute 'select count(*) from public.' || p_tbl into n;
  raise exception 'ROWS:%', n;
exception when others then
  if sqlerrm like 'ROWS:%' then return substr(sqlerrm, 6); end if;
  return 'err:' || left(sqlerrm, 60);
end $f$;
create function pg_temp.wprobe(p_sql text) returns text language plpgsql as $f$
declare n bigint;
begin
  execute 'set local role authenticated';
  execute p_sql;
  get diagnostics n = row_count;
  raise exception 'ROWS:%', n;
exception when others then
  if sqlerrm like 'ROWS:%' then return 'rows=' || substr(sqlerrm, 6); end if;
  if sqlerrm like '%row-level security%' then return 'rls'; end if;
  return 'err:' || left(sqlerrm, 60);
end $f$;
create function pg_temp.rdh(p_tbl text, p_col text, p_where text) returns text language plpgsql as $f$
declare r text;
begin
  execute 'set local role authenticated';
  execute 'select count(*) || '':'' || coalesce(md5(string_agg(' || p_col || '::text, '','' order by ' || p_col || ')), ''-'') from ' || p_tbl || ' where ' || p_where into r;
  raise exception 'ROWS:%', r;
exception when others then
  if sqlerrm like 'ROWS:%' then return substr(sqlerrm, 6); end if;
  return 'err:' || left(sqlerrm, 60);
end $f$;
create function pg_temp.sprobe(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  raise exception 'OK';
exception when others then
  if sqlerrm = 'OK' then return 'ok'; end if;
  return 'err:' || left(sqlerrm, 60);
end $f$;
create temp table vseed as select (select id from public.v2_standards limit 1) std;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; mid uuid := (select mid from seedinfo); std uuid := (select std from vseed); sfx text := replace(p, 'before_', '');
begin
  sfx := replace(sfx, 'after_', '');
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    insert into res values (p, a.user_id, 'insert scan-source dated today', pg_temp.wprobe(format($q$insert into public.v2_violations(member_id, standard_id, occurred_on) values (%L, %L, current_date)$q$, mid, std)));
    insert into res values (p, a.user_id, 'insert scan-source dated yesterday', pg_temp.wprobe(format($q$insert into public.v2_violations(member_id, standard_id, occurred_on) values (%L, %L, current_date - 1)$q$, mid, std)));
    insert into res values (p, a.user_id, 'insert scan-source dated 10 days ago', pg_temp.wprobe(format($q$insert into public.v2_violations(member_id, standard_id, occurred_on) values (%L, %L, current_date - 10)$q$, mid, std)));
    insert into res values (p, a.user_id, 'insert report-source dated today', pg_temp.wprobe(format($q$insert into public.v2_violations(member_id, standard_id, occurred_on, source) values (%L, %L, current_date, 'report')$q$, mid, std)));
    if sfx = 'closed' then
      insert into res values (p, a.user_id, 'can month.close', pg_temp.val($q$select public.v2_can('month.close')::text$q$));
      insert into res values (p, a.user_id, 'can charges.waive', pg_temp.val($q$select public.v2_can('charges.waive')::text$q$));
      insert into res values (p, a.user_id, 'can charges.unwaive', pg_temp.val($q$select public.v2_can('charges.unwaive')::text$q$));
      insert into res values (p, a.user_id, 'fn close_month', pg_temp.try($q$select public.v2_close_month('2026-12', null)$q$));
      insert into res values (p, a.user_id, 'fn close_period', pg_temp.try($q$select public.v2_close_period('zz next', null)$q$));
      insert into res values (p, a.user_id, 'fn reopen_month', pg_temp.try($q$select public.v2_reopen_month('2026-12', 'test', null)$q$));
      insert into res values (p, a.user_id, 'fn waive_charge', pg_temp.try($q$select public.v2_waive_charge(gen_random_uuid(), gen_random_uuid(), 'test reason')$q$));
      insert into res values (p, a.user_id, 'fn unwaive_charge', pg_temp.try($q$select public.v2_unwaive_charge(gen_random_uuid(), gen_random_uuid())$q$));
    end if;
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
  insert into res values (p, '00000000-0000-0000-0000-000000000000', 'system insert (no user), scan-source', pg_temp.sprobe(format($q$insert into public.v2_violations(member_id, standard_id, occurred_on) values (%L, %L, current_date)$q$, mid, std)));
end $f$;
create function pg_temp.states(p_pre text) returns void language plpgsql as $f$
declare oid_ uuid;
begin
  perform pg_temp.snap(p_pre || 'closed');
  insert into public.v2_inspections(note, opened_by_name) values ('zz test inspection', 'zz') returning id into oid_;
  update public.v2_inspections set status = 'open', closed_at = null where id = oid_;
  perform pg_temp.snap(p_pre || 'open');
  update public.v2_inspections set status = 'closed', opened_at = now() - interval '2 days', closed_at = now() - interval '1 day', closed_by_name = 'zz' where id = oid_;
  perform pg_temp.snap(p_pre || 'grace');
  delete from public.v2_inspections where id = oid_;
end $f$;
select pg_temp.states('before_');

create or replace function public.v2__violation_scan_guard() returns trigger language plpgsql security definer set search_path = '' as $f$
begin
  if auth.uid() is null or new.source is distinct from 'inspection' or new.event_id is not null then return new; end if;
  if exists (select 1 from public.v2_inspections where status = 'open') then return new; end if;
  if exists (select 1 from public.v2_inspections i where i.status = 'closed' and i.closed_at >= now() - interval '2 days'
      and new.occurred_on between (i.opened_at at time zone 'Asia/Manila')::date and (i.closed_at at time zone 'Asia/Manila')::date) then return new; end if;
  raise exception 'Inspection is closed. Scan and Inspect work only while the SAILS General Marshal has an inspection open';
end $f$;
revoke execute on function public.v2__violation_scan_guard() from public, anon, authenticated;
create trigger v2_violation_scan_guard before insert on public.v2_violations for each row execute function public.v2__violation_scan_guard();

update public.v2_capabilities set label = 'Close and reopen a month or a period', note = 'treasurer (the SAILS Treasurer only)' where code = 'month.close';
update public.v2_capabilities set note = 'treasurer, vp_internal, vp_external' where code = 'charges.waive';
update public.v2_capabilities set note = 'treasurer (the SAILS Treasurer only)' where code = 'charges.unwaive';
delete from public.v2_role_capabilities where role = 'mayor' and capability in ('month.close', 'charges.waive', 'charges.unwaive');
insert into public.v2_role_capabilities(role, capability) values
  ('treasurer', 'month.close'), ('treasurer', 'charges.waive'), ('treasurer', 'charges.unwaive');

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
select pg_temp.patchfn('v2_close_month', $p$'Only the Mayor can close a month'$p$, $p$'Only the SAILS Treasurer can close a month'$p$);
select pg_temp.patchfn('v2_close_month', $p$'A different officer (Treasurer, Auditor or Vice Mayor) must verify the count before you close it'$p$, $p$'A different officer (Class Treasurer, Auditor or a SAILS VP) must verify the count before you close it'$p$);
select pg_temp.patchfn('v2_close_period', $p$'Only the Mayor can close a period'$p$, $p$'Only the SAILS Treasurer can close a period'$p$);
select pg_temp.patchfn('v2_reopen_month', $p$'Only the Mayor can reopen a month'$p$, $p$'Only the SAILS Treasurer can reopen a month'$p$);
select pg_temp.patchfn('v2_unwaive_charge', $p$'Only the Mayor can undo an excuse'$p$, $p$'Only the SAILS Treasurer can undo an excuse'$p$);
select pg_temp.patchfn('v2_waive_charge', $p$'Only the Mayor or Vice Mayor can excuse a student'$p$, $p$'Only the SAILS Treasurer or a SAILS VP can excuse a student'$p$);

select pg_temp.states('after_');
do $c$
declare ncomp int; nd int;
begin
  select count(*) into ncomp from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before_', 'after_') where b.phase like 'before_%';
  select count(*) into nd from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before_', 'after_') where b.phase like 'before_%' and b.outcome is distinct from c.outcome;
  raise exception E'BEFORE -> AFTER: % comparisons, % differ\n%', ncomp, nd,
    coalesce((select string_agg(format('[%s] %s (%s) %s: %s -> %s', replace(b.phase, 'before_', ''), coalesce(a.role, 'no role'), coalesce(a.label, 'system'), b.probe, b.outcome, c.outcome), E'\n' order by b.phase, a.role nulls first, a.label, b.probe)
      from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before_', 'after_') left join acct a on a.user_id = b.user_id
      where b.phase like 'before_%' and b.outcome is distinct from c.outcome), '(none)');
end $c$;
