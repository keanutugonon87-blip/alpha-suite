-- Rolled-back test for v125 (collections opened by the SAILS Treasurer). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception; nothing is saved.
-- BEFORE/AFTER for every account: create a charge, delete a charge, collect with no charge, collect on an open charge, collect a fine.
-- AFTER only: open / stop a collection, collect on a charge that is not open, closing a charge stops collecting.
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table seedinfo(s_unit uuid, s_mo uuid, s_ch uuid, s_vi uuid, s_pe uuid);
do $s$
declare r text; uid uuid; own_unit uuid; mo uuid; ch uuid; vi uuid; pe uuid;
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
  select unit_id into own_unit from public.v2_seat_holders s join acct a on a.user_id = s.user_id where a.role = 'class_treasurer' and s.status in ('active','acting') and s.unit_id is not null limit 1;
  if own_unit is null then select unit_id into own_unit from public.v2_seat_holders s join acct a on a.user_id = s.user_id where a.role = 'mayor' and s.status in ('active','acting') and s.unit_id is not null limit 1; end if;
  select id into mo from public.v2_members where unit_id = own_unit and status = 'active' limit 1;
  select id into ch from public.v2_charges where unit_id = own_unit and not closed limit 1;
  select id into vi from public.v2_violations where unit_id = own_unit and status not in ('resolved','rejected') limit 1;
  select id into pe from public.v2_periods where unit_id = own_unit and status = 'open' limit 1;
  insert into seedinfo values (own_unit, mo, ch, vi, pe);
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
create function pg_temp.ent(p_charge uuid, p_viol uuid) returns text language sql as $f$
  select format($q$insert into public.v2_entries(id, period_id, kind, category, member_id, amount, method, status, source, charge_id, violation_id) values (gen_random_uuid(), %L, 'collection', 'Contribution', %L, 1, 'cash', 'approved', 'manual', %L, %L)$q$,
    (select s_pe from seedinfo), (select s_mo from seedinfo), p_charge, p_viol)
$f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; ch uuid := (select s_ch from seedinfo); vi uuid := (select s_vi from seedinfo); un uuid := (select s_unit from seedinfo);
begin
  for a in select * from acct loop
    insert into res values (p, a.user_id, '1 create a charge', pg_temp.asq(a.user_id, format($q$insert into public.v2_charges(title, amount, unit_id) values ('zz test charge', 1, %L)$q$, un)));
    insert into res values (p, a.user_id, '2 delete a charge', pg_temp.asq(a.user_id, format($q$delete from public.v2_charges where id = %L$q$, ch)));
    insert into res values (p, a.user_id, '3 collect with no charge', pg_temp.asq(a.user_id, pg_temp.ent(null, null)));
    insert into res values (p, a.user_id, '4 collect on the open charge', pg_temp.asq(a.user_id, pg_temp.ent(ch, null)));
    insert into res values (p, a.user_id, '5 collect a fine', pg_temp.asq(a.user_id, pg_temp.ent(null, vi)));
  end loop;
end $f$;
select pg_temp.snap('before');

-- ===== the v125 statements =====
alter table public.v2_charges add column collecting boolean not null default false, add column opened_at timestamptz, add column opened_by_name text;
update public.v2_charges set collecting = true, opened_at = now(), opened_by_name = 'Open before v125' where not closed;

insert into public.v2_capabilities(code, module, label, note)
  select 'collections.open', module, 'Open or stop a collection', 'treasurer (the SAILS Treasurer only)' from public.v2_capabilities where code = 'collections.confirm';
insert into public.v2_role_capabilities(role, capability) values ('treasurer', 'collections.open');
delete from public.v2_role_capabilities where role = 'class_treasurer' and capability in ('charges.record', 'charges.delete');
update public.v2_capabilities set note = 'treasurer (the SAILS Treasurer only)' where code in ('charges.record', 'charges.delete');

create function public.v2_charge_open_guard() returns trigger language plpgsql security definer set search_path = '' as $f$
declare ins boolean := tg_op = 'INSERT';
begin
  if auth.uid() is null then return new; end if;   -- SQL editor / maintenance
  if new.closed then new.collecting := false; end if;   -- closing a charge ends collecting
  if (ins and new.collecting) or (not ins and new.collecting is distinct from old.collecting) then
    if not public.v2_can('collections.open') then raise exception 'Only the SAILS Treasurer opens or stops a collection'; end if;
    if new.collecting then new.opened_at := now(); new.opened_by_name := public.v2__who(); end if;
  end if;
  return new;
end $f$;
revoke execute on function public.v2_charge_open_guard() from public, anon, authenticated;
create trigger a1_charge_open_guard before insert or update on public.v2_charges for each row execute function public.v2_charge_open_guard();

create function public.v2_entry_open_collection_guard() returns trigger language plpgsql security definer set search_path = '' as $f$
begin
  if auth.uid() is null or new.kind is distinct from 'collection' or new.violation_id is not null then return new; end if;
  if new.charge_id is null or not exists (select 1 from public.v2_charges c where c.id = new.charge_id and c.unit_id = new.unit_id and c.collecting and not c.closed) then
    raise exception 'The SAILS Treasurer has not opened this collection. Ask in Requests to the Treasurer';
  end if;
  return new;
end $f$;
revoke execute on function public.v2_entry_open_collection_guard() from public, anon, authenticated;
create trigger ab_entry_open_collection_guard before insert on public.v2_entries for each row execute function public.v2_entry_open_collection_guard();


-- ===== end of the v125 statements =====
select pg_temp.snap('after');

create temp table extra(role text, probe text, outcome text);
do $x$
declare a record; ch uuid := (select s_ch from seedinfo); un uuid := (select s_unit from seedinfo); draft uuid := gen_random_uuid(); closed_one uuid := gen_random_uuid(); got text;
begin
  perform set_config('request.jwt.claim.sub', '', true);
  insert into public.v2_charges(id, title, amount, unit_id) values (draft, 'zz draft', 1, un);   -- not open (default)
  insert into public.v2_charges(id, title, amount, unit_id, collecting) values (closed_one, 'zz to close', 1, un, true);
  insert into extra values ('(setup)', 'draft charge collecting?', (select collecting::text from public.v2_charges where id = draft));
  insert into extra values ('(setup)', 'Siglakas-type charge backfilled collecting?', (select collecting::text || ' by ' || coalesce(opened_by_name, '-') from public.v2_charges where id = ch));
  for a in select * from acct loop
    insert into extra values (coalesce(a.role, 'none') || case when a.temp then ' (temp)' else '' end, 'open the draft charge', pg_temp.asq(a.user_id, format($q$update public.v2_charges set collecting = true where id = %L$q$, draft)));
    insert into extra values (coalesce(a.role, 'none') || case when a.temp then ' (temp)' else '' end, 'stop the open charge', pg_temp.asq(a.user_id, format($q$update public.v2_charges set collecting = false where id = %L$q$, ch)));
    insert into extra values (coalesce(a.role, 'none') || case when a.temp then ' (temp)' else '' end, 'collect on the draft charge', pg_temp.asq(a.user_id, pg_temp.ent(draft, null)));
  end loop;
  -- as the SAILS Treasurer: open the draft, collect on it works, close it, collecting stops, collect refused
  select user_id into a from acct where role = 'treasurer' limit 1;
  perform set_config('request.jwt.claim.sub', a.user_id::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', a.user_id, 'role', 'authenticated')::text, true);
  update public.v2_charges set collecting = true where id = draft;
  insert into extra values ('treasurer', 'opened: collecting / opened_by_name set', (select collecting::text || ' / ' || coalesce(opened_by_name, 'NULL') from public.v2_charges where id = draft));
  update public.v2_charges set closed = true where id = closed_one;
  insert into extra values ('treasurer', 'closing a collecting charge: collecting is now', (select collecting::text from public.v2_charges where id = closed_one));
  select user_id into a from acct where role = 'class_treasurer' limit 1;
  insert into extra values ('class_treasurer', 'collect on the charge the treasurer opened', pg_temp.asq(a.user_id, pg_temp.ent(draft, null)));
  insert into extra values ('class_treasurer', 'collect on the charge the treasurer closed', pg_temp.asq(a.user_id, pg_temp.ent(closed_one, null)));
end $x$;

do $c$
declare cmp text; same int; ex text; caps text;
begin
  select string_agg(format('%s (%s) %s: %s -> %s', coalesce(a.role, 'no role'), case when a.temp then 'temp account' else 'real account' end, b.probe, b.outcome, c.outcome), E'\n' order by a.role nulls first, a.temp, b.probe)
    into cmp from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after'
    left join acct a on a.user_id = b.user_id where b.phase = 'before' and b.outcome is distinct from c.outcome;
  select count(*) into same from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after' where b.phase = 'before' and b.outcome is not distinct from c.outcome;
  select string_agg(role || ' | ' || probe || ': ' || outcome, E'\n' order by role, probe) into ex from (select distinct role, probe, outcome from extra) e;
  select format('capabilities=%s role rows=%s | collections.open: %s | charges.record: %s | charges.delete: %s', (select count(*) from public.v2_capabilities), (select count(*) from public.v2_role_capabilities),
      (select string_agg(role, ',' order by role) from public.v2_role_capabilities where capability = 'collections.open'),
      (select string_agg(role, ',' order by role) from public.v2_role_capabilities where capability = 'charges.record'),
      (select string_agg(role, ',' order by role) from public.v2_role_capabilities where capability = 'charges.delete')) into caps;
  raise exception E'DIFFS (before -> after):\n%\n\nunchanged probes: %\n\nAFTER-ONLY PROBES:\n%\n\n%', coalesce(cmp, '(none)'), same, coalesce(ex, '(none)'), caps;
end $c$;
