-- Rolled-back test for v129 (a student's statement counts only the own class charges). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception; nothing is saved.
-- Trial result 1 Jan 2027 (production, rolled back): 31 real students, all 31 statements identical apart from the seeded test charges, payments lists unchanged, the Bravo charge seen by 31 Alpha students before and 0 after, still seen by the Bravo student. (The "no-class" seed got an Alpha class from the aa_fill_unit trigger, so it vanished only from the Bravo student; expected.)
-- Temporarily replaces the token check inside the transaction so the statement can be read for every student; that replacement is rolled back with everything else.
-- Seeds a fake 1-Bravo student, a 1-Bravo charge and a charge with no class. Expected: the 31 real 1-Alpha students stop seeing the Bravo charge, the Bravo student still sees it, everyone still sees the no-class charge, and nothing else changes.
begin;
create temp table seed(bravo uuid, bm uuid, c_b uuid, c_n uuid);
do $s$
declare bravo uuid; bm uuid := gen_random_uuid(); cb uuid := gen_random_uuid(); cn uuid := gen_random_uuid();
begin
  select id into bravo from public.v2_units where name = '1-Bravo';
  perform set_config('request.jwt.claim.sub', '', true);
  insert into public.v2_members(id, student_no, full_name, status, unit_id) values (bm, 'ZZ-B1', 'ZZ Bravo Student', 'active', bravo);
  insert into public.v2_charges(id, title, amount, category, created_by_name, unit_id) values (cb, 'ZZ Bravo shirt', 150, 'Contribution', 'ZZ', bravo);
  begin insert into public.v2_charges(id, title, amount, category, created_by_name, unit_id) values (cn, 'ZZ Everyone', 50, 'Contribution', 'ZZ', null); exception when others then cn := null; end;
  insert into seed values (bravo, bm, cb, cn);
end $s$;
create or replace function public.v2_member_from_token(p_token text) returns uuid language sql as $$ select p_token::uuid $$;   -- test hook, rolled back
create temp table res(phase text, mid uuid, j jsonb);
create function pg_temp.run(p text) returns void language plpgsql as $f$
begin insert into res select p, id, public.v2_self_statement(id::text) from public.v2_members where status = 'active'; end $f$;
select pg_temp.run('before');
-- ===== v129 statements (identical to supabase/v129_statement_own_class.sql) =====
create or replace function public.v2_self_statement(p_token text) returns jsonb language plpgsql security definer set search_path = '' as $f$
declare mid uuid; m public.v2_members;
begin
  mid := public.v2_member_from_token(p_token);
  select * into m from public.v2_members where id = mid;
  return jsonb_build_object(
    'name', m.full_name, 'student_no', m.student_no, 'at', now(),
    'payments', (select coalesce(jsonb_agg(jsonb_build_object('at', e.occurred_at,
          'receipt_no', case when e.confirmed_at is not null then e.receipt_no end, 'code', case when e.confirmed_at is not null then e.verify_code end, 'confirmed', e.confirmed_at is not null,
          'for', coalesce(c.title, e.purpose, e.category), 'amount', e.amount, 'method', e.method, 'fund', coalesce(e.fund, c.fund), 'status', e.status)
          order by e.occurred_at desc), '[]'::jsonb)
        from public.v2_entries e left join public.v2_charges c on c.id = e.charge_id
        where e.member_id = mid and e.kind = 'collection' and e.status in ('approved', 'pending')),
    'balances', (select coalesce(jsonb_agg(jsonb_build_object('charge', c.title,
          'due', case when w.id is null then c.amount else 0 end, 'paid', coalesce(p.paid, 0),
          'owed', case when w.id is null then greatest(c.amount - coalesce(p.paid, 0), 0) else 0 end,
          'closed', c.closed, 'waived', w.id is not null) order by c.created_at), '[]'::jsonb)
        from public.v2_charges c
        left join public.v2_waivers w on w.charge_id = c.id and w.member_id = mid
        left join (select charge_id, sum(amount) paid from public.v2_entries
          where member_id = mid and kind = 'collection' and status in ('approved', 'pending') and charge_id is not null group by 1) p on p.charge_id = c.id
        where c.unit_id is null or c.unit_id = m.unit_id));
end $f$;

select pg_temp.run('after');
create function pg_temp.nozz(j jsonb) returns jsonb language sql as $f$
  select jsonb_set(j, '{balances}', coalesce((select jsonb_agg(b) from jsonb_array_elements(j->'balances') b where b->>'charge' not like 'ZZ %'), '[]'::jsonb)) $f$;
do $c$
declare bm uuid := (select bm from seed); real_n int; real_same int; sees_b_before int; sees_b_after int; bravo_before boolean; bravo_after boolean; ev_before int; ev_after int; null_charge boolean := (select c_n is not null from seed); nopay int;
begin
  select count(*) into real_n from res where phase = 'before' and mid <> bm;
  select count(*) into real_same from res b join res a on a.mid = b.mid and a.phase = 'after' where b.phase = 'before' and b.mid <> bm and pg_temp.nozz(b.j) = pg_temp.nozz(a.j);
  select count(*) into nopay from res b join res a on a.mid = b.mid and a.phase = 'after' where b.phase = 'before' and b.j->'payments' is distinct from a.j->'payments';
  select count(*) into sees_b_before from res where phase = 'before' and mid <> bm and j->'balances' @> '[{"charge":"ZZ Bravo shirt"}]';
  select count(*) into sees_b_after from res where phase = 'after' and mid <> bm and j->'balances' @> '[{"charge":"ZZ Bravo shirt"}]';
  select bool_or(j->'balances' @> '[{"charge":"ZZ Bravo shirt"}]') into bravo_before from res where phase = 'before' and mid = bm;
  select bool_or(j->'balances' @> '[{"charge":"ZZ Bravo shirt"}]') into bravo_after from res where phase = 'after' and mid = bm;
  select count(*) into ev_before from res where phase = 'before' and j->'balances' @> '[{"charge":"ZZ Everyone"}]';
  select count(*) into ev_after from res where phase = 'after' and j->'balances' @> '[{"charge":"ZZ Everyone"}]';
  raise exception E'real students: %\nreal students whose statement is identical once the ZZ test charges are ignored: %\nstatements whose payments list changed: %\nreal students who see the Bravo charge: before % -> after %\nthe Bravo student sees the Bravo charge: before % -> after %\nno-class charge created: % | statements showing it: before % -> after % (of % statements)', real_n, real_same, nopay, sees_b_before, sees_b_after, bravo_before, bravo_after, null_charge, ev_before, ev_after, real_n + 1;
end $c$;
