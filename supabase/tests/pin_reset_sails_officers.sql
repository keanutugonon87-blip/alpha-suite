-- Rolled-back test for v116 + v117 (run 27 Dec 2026; nothing saved).
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table seedinfo(m_own uuid, m_other uuid);
do $s$
declare r text; uid uuid; own_unit uuid; mo uuid; mx uuid;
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
  select unit_id into own_unit from public.v2_seat_holders s join acct a on a.user_id = s.user_id where a.role = 'mayor' and s.status in ('active','acting') and s.unit_id is not null limit 1;
  select id into mo from public.v2_members where unit_id = own_unit and status = 'active' limit 1;
  select id into mx from public.v2_members where unit_id is distinct from own_unit and status = 'active' limit 1;
  insert into seedinfo values (mo, mx);
end $s$;
create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  raise exception 'OK';
exception when others then
  if sqlerrm = 'OK' then return 'passed'; end if;
  if sqlerrm like 'Only %' or sqlerrm in ('Not allowed', 'Staff only') then return 'blocked'; end if;
  if sqlerrm like 'You can reset PINs only%' then return 'blocked (other class)'; end if;
  return 'err:' || left(sqlerrm, 50);
end $f$;
create function pg_temp.val(p_sql text) returns text language plpgsql as $f$
declare v text;
begin
  execute p_sql into v;
  return coalesce(left(v, 200), '(null)');
exception when others then
  return 'err:' || left(sqlerrm, 60);
end $f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; mo uuid := (select m_own from seedinfo); mx uuid := (select m_other from seedinfo);
begin
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    insert into res values (p, a.user_id, 'can members.pin_reset', pg_temp.val($q$select public.v2_can('members.pin_reset')::text$q$));
    insert into res values (p, a.user_id, 'reset PIN, student of the Mayor class', pg_temp.try(format($q$select public.v2_reset_member_pin(%L)$q$, mo)));
    insert into res values (p, a.user_id, 'reset PIN, student of another class', pg_temp.try(format($q$select public.v2_reset_member_pin(%L)$q$, mx)));
  end loop;
end $f$;
select pg_temp.snap('before');
update public.v2_capabilities set note = 'treasurer, vp_internal, vp_external, sails_president' where code = 'members.pin_reset';
delete from public.v2_role_capabilities where capability = 'members.pin_reset' and role in ('mayor', 'class_treasurer');
insert into public.v2_role_capabilities(role, capability) values ('vp_internal', 'members.pin_reset'), ('vp_external', 'members.pin_reset');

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
select pg_temp.patchfn('v2_reset_member_pin', $p$'Only the Mayor or Treasurer can reset a PIN'$p$, $p$'Only the SAILS Treasurer, a SAILS VP or the SAILS President can reset a PIN'$p$);

create or replace function public.v2_public_sails_officers() returns jsonb language plpgsql stable security definer set search_path = '' as $f$
begin
  if public.v2__viewer() is null then raise exception 'Sign in required' using errcode = '28000'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('name', p.full_name, 'position', x.label, 'credentials', o.credentials, 'photo', o.photo,
        'x', o.photo_pos_x, 'y', o.photo_pos_y, 'bio', o.bio, 'term', o.term, 'awards', o.awards,
        'bday', case when o.show_birthday and o.birth_month is not null then jsonb_build_object('m', o.birth_month, 'd', o.birth_day) end)
      order by x.ord, p.full_name)
    from public.v2_profiles p
    join (values ('sails_president', 'SAILS President', 1), ('vp_internal', 'SAILS VP Internal', 2), ('vp_external', 'SAILS VP External', 3),
                 ('secretary', 'SAILS Secretary', 4), ('treasurer', 'SAILS Treasurer', 5), ('auditor', 'SAILS Auditor', 6),
                 ('pio', 'SAILS PIO', 7), ('general_marshal', 'SAILS General Marshal', 8)) x(role, label, ord) on x.role = p.role
    left join lateral (select * from public.v2_officers oo where oo.user_id = p.user_id order by oo.sort_order limit 1) o on true
    where p.email not like '%.test'
  ), '[]'::jsonb);
end $f$;

select pg_temp.snap('after');

do $c$
declare cmp text; sails text; sails_cards text; own int; oth int;
begin
  select string_agg(format('%s (%s) %s: %s -> %s', coalesce(a.role, 'no role'), a.label, b.probe, b.outcome, c.outcome), E'\n' order by a.role nulls first, a.label, b.probe)
    into cmp from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = 'after'
    left join acct a on a.user_id = b.user_id where b.phase = 'before' and b.outcome is distinct from c.outcome;
  select count(*) into own from res where phase = 'before' and probe like 'reset PIN, student of the Mayor class';
  perform set_config('request.jwt.claim.sub', (select user_id::text from acct where role = 'mayor' limit 1), true);
  select string_agg(e->>'position' || ' | ' || (e->>'name') || ' | photo=' || coalesce(left(e->>'photo', 12), 'none'), E'\n') into sails from jsonb_array_elements(public.v2_public_sails_officers()) e;
  insert into public.v2_officers(full_name, position, photo, photo_pos_x, photo_pos_y, sort_order, user_id)
    select 'x', 'x', 'data:test-photo', 50, 50, 99, user_id from public.v2_profiles where role = 'vp_internal' and email not like '%.test' limit 1;
  select string_agg(e->>'position' || ' | photo=' || coalesce(left(e->>'photo', 15), 'none'), E'\n') into sails_cards from jsonb_array_elements(public.v2_public_sails_officers()) e where e->>'position' = 'SAILS VP Internal';
  raise exception E'PIN RESET DIFFS (before -> after):\n%\n\nSAILS OFFICERS LIST (as signed-in Class Mayor):\n%\n\nVP Internal with a card linked (test row, rolled back):\n%\n\ncount of capability rows now: %', coalesce(cmp, '(none)'), coalesce(sails, '(empty)'), coalesce(sails_cards, '(none)'),
    (select string_agg(role, ',' order by role) from public.v2_role_capabilities where capability = 'members.pin_reset');
end $c$;
