-- v94: stop signed-in users from calling internal helper functions directly.   NOT YET APPLIED (needs owner approval).
-- Found 6 Dec 2026: any signed-in user (a student's guest session, or an officer with no matching role) could call
-- public.v2__token_for(member_id) and get a valid QR token for ANY student, and could call public.v2__admin_log(...) to add
-- lines to the audit trail. A QR token plus the student number is what v2_pin_setup needs to set (or overwrite) a PIN.
-- Student ids are not readable by students (members_read needs staff), so the practical risk is an officer or an id leak,
-- but these helpers should never have been callable from the browser.
--
-- Checked before writing this: none of these 10 is used by the website code or the edge functions, none appears in a row-level-security
-- policy or a column default, and every function that calls them is SECURITY DEFINER (so it keeps working, because it runs as the owner).
-- The rest of the v2__ helpers (about 60) are NOT touched: several are used inside RLS policies (v2__unit_ok, v2__marshal_sees, ...)
-- and revoking them would lock people out. They need a separate, careful review.
--
-- UNDO (restores exactly the previous access):
--   grant execute on function public.v2__token_for(uuid) to authenticated;   -- repeat for each function below
-- (look up each argument list with:  select p.oid::regprocedure from pg_proc p where proname = '<name>';)

do $$
declare f regprocedure;
begin
  for f in
    select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('v2__token_for','v2__admin_log','v2__log_login','v2__log_decision','v2__log_deputy',
                        'v2__log_profile_delete','v2__role_log','v2__alert_staff','v2__send_reminder_core','v2__escalate')
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    raise notice 'locked %', f;
  end loop;
end $$;

-- Check after applying (changes nothing; the last line raises on purpose so it rolls back):
--   do $t$ declare r text; begin
--     set local role authenticated; perform set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
--     begin perform public.v2__token_for(gen_random_uuid()); r := 'STILL CALLABLE (bad)'; exception when insufficient_privilege then r := 'blocked (good)'; end;
--     raise exception '%', r;
--   end $t$;
