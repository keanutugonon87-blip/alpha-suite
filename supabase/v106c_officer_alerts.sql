-- v106c: every signed-in officer can register a phone for alerts. APPLIED 20 Dec 2026 (owner approved the same day).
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

-- UNDO (live rules as of 20 Dec 2026)
-- CREATE OR REPLACE FUNCTION public.v2_push_subscribe_staff(p_endpoint text, p_p256dh text, p_auth text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
-- begin
--   if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Only the Mayor or Vice Mayor can get sign-up alerts'; end if;
--   insert into public.v2_push_subs(endpoint,p256dh,auth,user_id) values (p_endpoint,p_p256dh,p_auth,auth.uid())
--   on conflict (endpoint) do update set p256dh=excluded.p256dh, auth=excluded.auth, user_id=auth.uid();
-- end $function$;
-- CREATE OR REPLACE FUNCTION public.v2_push_test() RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
-- declare n integer;
-- begin
--   if not public.v2_is_staff() then raise exception 'Officers only'; end if;
--   select count(*)::int into n from public.v2_push_subs where user_id = auth.uid();
--   if n = 0 then return 0; end if;
--   perform public.v2__directive_push(auth.uid(), '🔔 Alert test', 'If you felt a buzz or saw this, alerts work on this phone.');
--   return n;
-- end $function$;
