-- Rule checks for student access and PIN gating. SAFE TO RUN ON PRODUCTION: everything happens inside one
-- transaction that ends with an exception, so nothing is saved. Read the PASS/FAIL lines in the error text.
-- Run with the Supabase SQL editor (or the MCP execute_sql tool). Needs one officer of each role below.
do $t$
declare
  res text[] := '{}'; r jsonb; mid uuid := gen_random_uuid(); unit uuid; tok text;
  u_sec uuid; u_tre uuid; u_vpi uuid; u_pres uuid; sn text := 'ZZTEST-' || substr(md5(random()::text), 1, 6);
  i int;
begin
  select user_id into u_sec  from public.v2_profiles where role = 'secretary' limit 1;
  select user_id into u_tre  from public.v2_profiles where role = 'treasurer' limit 1;
  select user_id into u_vpi  from public.v2_profiles where role = 'vp_internal' limit 1;
  select user_id into u_pres from public.v2_profiles where role = 'sails_president' limit 1;
  select id into unit from public.v2_units limit 1;
  insert into public.v2_members(id, student_no, full_name, status, unit_id) values (mid, sn, 'Rule Test Student', 'active', unit);
  insert into public.v2_access(member_id, status) values (mid, 'pending');

  -- helper: run a statement as a user and report the error text (or 'ok')
  create temp table _o(n text, got text) on commit drop;

  -- 1-2 roles that must NOT decide access
  perform set_config('request.jwt.claim.sub', u_sec::text, true);
  begin perform public.v2_access_decide(mid, true, null); insert into _o values ('secretary cannot approve', 'ok'); exception when others then insert into _o values ('secretary cannot approve', sqlerrm); end;
  perform set_config('request.jwt.claim.sub', u_tre::text, true);
  begin perform public.v2_access_decide(mid, true, null); insert into _o values ('treasurer cannot approve', 'ok'); exception when others then insert into _o values ('treasurer cannot approve', sqlerrm); end;

  -- 3 PIN setup before approval is refused
  tok := public.v2__token_for(mid);
  r := public.v2_pin_setup(sn, tok, '482915'); insert into _o values ('pin setup while pending', r->>'error');

  -- 4 VP Internal first step, then cannot repeat or skip
  perform set_config('request.jwt.claim.sub', u_vpi::text, true);
  perform public.v2_access_decide(mid, true, null);
  insert into _o select 'vp internal first step', status from public.v2_access where member_id = mid;
  begin perform public.v2_access_decide(mid, true, null); insert into _o values ('vp internal second approval', 'ok'); exception when others then insert into _o values ('vp internal second approval', sqlerrm); end;
  r := public.v2_pin_setup(sn, tok, '482915'); insert into _o values ('pin setup after vp step only', r->>'error');

  -- 5 decline needs a reason
  perform set_config('request.jwt.claim.sub', u_pres::text, true);
  begin perform public.v2_access_decide(mid, false, '  '); insert into _o values ('decline without reason', 'ok'); exception when others then insert into _o values ('decline without reason', sqlerrm); end;

  -- 6 President final approval, no double decision
  perform public.v2_access_decide(mid, true, null);
  insert into _o select 'president final approval', status from public.v2_access where member_id = mid;
  begin perform public.v2_access_decide(mid, true, null); insert into _o values ('president second approval', 'ok'); exception when others then insert into _o values ('president second approval', sqlerrm); end;

  -- 7 PIN rules after approval
  r := public.v2_pin_setup(sn, tok, '123456'); insert into _o values ('weak pin 123456', r->>'error');
  r := public.v2_pin_setup(sn, tok, '111111'); insert into _o values ('weak pin 111111', r->>'error');
  r := public.v2_pin_setup(sn, tok, '12ab56'); insert into _o values ('pin format', r->>'error');
  r := public.v2_pin_setup(sn, tok, '482915'); insert into _o values ('good pin accepted', coalesce(r->>'ok', 'null'));
  r := public.v2_pin_login(sn, '482915');      insert into _o values ('login with right pin', coalesce(r->>'ok', 'null'));
  r := public.v2_pin_login(sn, '999999');      insert into _o values ('login with wrong pin', r->>'error');

  -- 8 lockout after 5 wrong tries
  for i in 1..4 loop r := public.v2_pin_login(sn, '000' || (100 + i)); end loop;
  insert into _o values ('locked after 5 wrong tries', r->>'error');
  r := public.v2_pin_login(sn, '482915'); insert into _o values ('right pin refused while locked', r->>'error');
  update public.v2_member_pins set locked_until = null, fails = 0 where member_id = mid;

  -- 9 revoked or declined students cannot log in
  update public.v2_access set status = 'denied' where member_id = mid;
  r := public.v2_pin_login(sn, '482915'); insert into _o values ('login after decline', r->>'error');
  update public.v2_access set status = 'approved' where member_id = mid;
  update public.v2_members set token_revoked = true where id = mid;
  r := public.v2_pin_login(sn, '482915'); insert into _o values ('login after revoke', r->>'error');

  -- 10 stored PIN is a hash, not the PIN
  insert into _o select 'pin stored as hash', case when pin_hash like '$2%' and pin_hash <> '482915' then 'hash' else 'PLAIN' end from public.v2_member_pins where member_id = mid;

  select array_agg(n || ' -> ' || coalesce(got, 'null')) into res from _o;
  raise exception E'RULE CHECKS (rolled back)\n%', array_to_string(res, E'\n');
end $t$;

/* EXPECTED (verified live 5 Dec 2026, all 20 as listed):
secretary cannot approve -> Only the SAILS VP Internal or the SAILS President decide student access
treasurer cannot approve -> (same message)
pin setup while pending -> pending
vp internal first step -> vpi_ok
vp internal second approval -> This request is past your step
pin setup after vp step only -> pending
decline without reason -> Say why it is declined
president final approval -> approved
president second approval -> This request is already decided
weak pin 123456 -> weak | weak pin 111111 -> weak | pin format -> format
good pin accepted -> true | login with right pin -> true | login with wrong pin -> bad
locked after 5 wrong tries -> locked | right pin refused while locked -> locked
login after decline -> pending | login after revoke -> revoked | pin stored as hash -> hash
Any other text means a rule changed: investigate before deploying. */
