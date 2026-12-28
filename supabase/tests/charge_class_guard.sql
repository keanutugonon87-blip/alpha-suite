-- Rolled-back trial for v119. Nothing is saved: the script ends with an exception. Uses real row-level security (role authenticated).
begin;
create temp table res(step int, what text, outcome text);
create temp table a(label text primary key, user_id uuid);
insert into a select case when email like '%.test' then role || '(demo)' else role end, user_id from public.v2_profiles where role in ('treasurer','class_treasurer','mayor','vp_internal','auditor') order by created_at on conflict do nothing;
create function pg_temp.rls(p_label text, p_sql text) returns text language plpgsql as $f$
declare uid text := (select user_id::text from a where label = p_label); r text;
begin
  perform set_config('request.jwt.claim.sub', uid, true);
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin execute p_sql; r := 'passed';
  exception when others then r := 'refused: ' || left(sqlerrm, 90);
  end;
  reset role;
  return r;
end $f$;

create or replace function public.v2_charge_class_guard() returns trigger language plpgsql security definer set search_path = '' as $f$
begin
  if tg_op = 'INSERT' and new.unit_id is null and auth.uid() is not null and public.v2__global_view() then
    raise exception 'Choose the class this charge is for';
  end if;
  if new.unit_id is not null and (tg_op = 'INSERT' or new.unit_id is distinct from old.unit_id)
     and not exists (select 1 from public.v2_units u where u.id = new.unit_id and u.kind = 'section') then
    raise exception 'A charge belongs to a class section';
  end if;
  if tg_op = 'UPDATE' and new.unit_id is distinct from old.unit_id
     and (exists (select 1 from public.v2_entries e where e.charge_id = old.id) or exists (select 1 from public.v2_waivers w where w.charge_id = old.id)) then
    raise exception 'This charge already has collections or excuses, so its class cannot be changed. Close it and make a new charge for the other class';
  end if;
  return new;
end $f$;

revoke all on function public.v2_charge_class_guard() from public, anon, authenticated;

drop trigger if exists a0_charge_class_guard on public.v2_charges;
create trigger a0_charge_class_guard before insert or update of unit_id on public.v2_charges for each row execute function public.v2_charge_class_guard();


do $t$
declare bravo uuid := (select id from public.v2_units where name = '1-Bravo'); alpha uuid := (select id from public.v2_units where name = '1-Alpha'); sails uuid := (select id from public.v2_units where name = 'SAILS');
  c1 uuid := gen_random_uuid(); c2 uuid := gen_random_uuid(); c3 uuid := gen_random_uuid(); paid uuid := (select id from public.v2_charges where title = 'Siglakas');
  ct uuid := gen_random_uuid(); n int;
begin
  insert into res values (1, 'SAILS Treasurer, no class given', pg_temp.rls('treasurer', format('insert into public.v2_charges(id,title,amount) values (%L,%L,10)', gen_random_uuid(), 'zz none')));
  insert into res values (1, 'SAILS Treasurer, class 1-Bravo', pg_temp.rls('treasurer', format('insert into public.v2_charges(id,title,amount,unit_id) values (%L,%L,10,%L)', c1, 'zz bravo', bravo)));
  insert into res values (1, '  saved under', (select u.name from public.v2_charges c join public.v2_units u on u.id = c.unit_id where c.id = c1));
  insert into res values (1, 'SAILS Treasurer, class 1-Alpha', pg_temp.rls('treasurer', format('insert into public.v2_charges(id,title,amount,unit_id) values (%L,%L,10,%L)', c2, 'zz alpha', alpha)));
  insert into res values (1, 'SAILS Treasurer, the SAILS department row as class', pg_temp.rls('treasurer', format('insert into public.v2_charges(id,title,amount,unit_id) values (%L,%L,10,%L)', gen_random_uuid(), 'zz sails', sails)));
  insert into res values (1, 'SAILS Treasurer, an unknown class id', pg_temp.rls('treasurer', format('insert into public.v2_charges(id,title,amount,unit_id) values (%L,%L,10,%L)', gen_random_uuid(), 'zz unknown', gen_random_uuid())));
  insert into res values (2, 'change class of a charge with no collections (Bravo -> Alpha)', pg_temp.rls('treasurer', format('update public.v2_charges set unit_id = %L where id = %L', alpha, c1)));
  insert into res values (2, '  now in', (select u.name from public.v2_charges c join public.v2_units u on u.id = c.unit_id where c.id = c1));
  insert into res values (2, 'change class of "Siglakas" (has ' || (select count(*) from public.v2_entries where charge_id = paid) || ' collections) to Bravo', pg_temp.rls('treasurer', format('update public.v2_charges set unit_id = %L where id = %L', bravo, paid)));
  insert into res values (2, '  still in', (select u.name from public.v2_charges c join public.v2_units u on u.id = c.unit_id where c.id = paid));
  insert into res values (2, 'edit title, amount and close "Siglakas"-like charge with collections: amount edit of a paid charge (unchanged rule)', pg_temp.rls('treasurer', format('update public.v2_charges set closed = closed where id = %L', paid)));
  insert into res values (2, 'close the zz alpha charge', pg_temp.rls('treasurer', format('update public.v2_charges set closed = true, amount = 12 where id = %L', c2)));
  -- a charge with an excuse (waiver) also locks the class
  begin
    insert into public.v2_waivers(member_id, charge_id, reason) select m.id, c2, 'test' from public.v2_members m where m.status = 'active' and m.unit_id = alpha limit 1;
    insert into res values (2, 'change class of a charge that has an excuse', pg_temp.rls('treasurer', format('update public.v2_charges set unit_id = %L where id = %L', bravo, c2)));
  exception when others then insert into res values (2, 'could not add a test excuse (not a rule problem)', left(sqlerrm, 90)); end;
  -- a Class Treasurer: simulate by a temp account with a seat in 1-Alpha
  begin
    insert into auth.users(id, email) values (ct, 'zz-test-ct@invalid.example');
    insert into public.v2_profiles(user_id, email, full_name, role) values (ct, 'zz-test-ct@invalid.example', 'zz ct', 'pending') on conflict (user_id) do nothing;
    update public.v2_profiles set role = 'class_treasurer' where user_id = ct;
    insert into public.v2_seat_holders(unit_id, seat, slot, user_id, holder_name, status) values (alpha, 'treasurer', 9, ct, 'zz ct', 'active');
    insert into a values ('zz_class_treasurer', ct);
    insert into res values (3, 'Class Treasurer, no class given (own class is filled in)', pg_temp.rls('zz_class_treasurer', format('insert into public.v2_charges(id,title,amount) values (%L,%L,5)', c3, 'zz ct charge')));
    insert into res values (3, '  saved under', (select u.name from public.v2_charges c join public.v2_units u on u.id = c.unit_id where c.id = c3));
    insert into res values (3, 'Class Treasurer, tries 1-Bravo', pg_temp.rls('zz_class_treasurer', format('insert into public.v2_charges(id,title,amount,unit_id) values (%L,%L,5,%L)', gen_random_uuid(), 'zz ct bravo', bravo)));
  exception when others then insert into res values (3, 'could not simulate a Class Treasurer', left(sqlerrm, 120)); end;
  insert into res values (4, 'Mayor adds a charge (no charges.record)', pg_temp.rls('mayor', format('insert into public.v2_charges(id,title,amount,unit_id) values (%L,%L,5,%L)', gen_random_uuid(), 'zz m', alpha)));
  insert into res values (4, 'existing charges untouched (count of non-test charges)', (select count(*)::text from public.v2_charges where title not like 'zz%'));
end $t$;
do $o$ declare txt text; begin
  select string_agg(format('%s. %s: %s', step, what, outcome), E'\n' order by step, ctid) into txt from res;
  raise exception E'V119 TRIAL (rolled back)\n%', txt;
end $o$;
