-- v123: excuses move to the SAILS officers, the Secretary can finish "Replace QR", and two trigger functions stop being callable from outside.
-- APPLIED 30 Dec 2026 (owner: "approve v123"); verified read-only on the live database.
-- Owner (30 Dec 2026):
--   * "Remove the class mayor authority" from excuses. Only the VP Internal, VP External, the President and the SAILS Treasurer excuse a student from a charge.
--   * "Let the Secretary reset PINs" so that Replace QR (new QR + cleared PIN) works for the Secretary; own class only, like the VPs.
--
-- 1. charges.waive (excuse a student from a charge): holders after = treasurer, vp_internal, vp_external, president (the President account and a deputy).
-- 2. discipline.decide_excuse (accept/reject a violation excuse): the Class Mayor is removed -> vp_internal, vp_external.
--    The President is NOT added: the database keeps the President read-only on violations (policy needs discipline.record), so a row would do nothing.
-- 3. members.pin_reset: the Secretary is added (v2_reset_member_pin already limits every holder to students of their own class).
-- 4. v2_violation_followup_guard() and v2_vphoto_guard() are trigger functions that only the triggers need; EXECUTE is revoked from public, anon and authenticated
--    (a trigger does not need the caller to hold EXECUTE; the rolled-back test proves the triggers still fire).
-- Leaked-password protection is a Supabase dashboard setting (Authentication > Password protection), not SQL.

-- 1
update public.v2_capabilities set note = 'treasurer, vp_internal, vp_external, president' where code = 'charges.waive';
insert into public.v2_role_capabilities(role, capability) values ('president', 'charges.waive');
-- 2
update public.v2_capabilities set note = 'vp_internal, vp_external' where code = 'discipline.decide_excuse';
delete from public.v2_role_capabilities where capability = 'discipline.decide_excuse' and role = 'mayor';
-- 3
update public.v2_capabilities set note = 'treasurer, vp_internal, vp_external, secretary, sails_president' where code = 'members.pin_reset';
insert into public.v2_role_capabilities(role, capability) values ('secretary', 'members.pin_reset');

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
select pg_temp.patchfn('v2_waive_charge', $p$'Only the SAILS Treasurer or a SAILS VP can excuse a student'$p$, $p$'Only the SAILS Treasurer, a SAILS VP or the SAILS President can excuse a student'$p$);
select pg_temp.patchfn('v2_excuse_guard', $p$'Only the Class Mayor or a Vice President can accept or reject an excuse'$p$, $p$'Only a SAILS Vice President can accept or reject an excuse'$p$);
select pg_temp.patchfn('v2_reset_member_pin', $p$'Only the SAILS Treasurer, a SAILS VP or the SAILS President can reset a PIN'$p$, $p$'Only the SAILS Treasurer, a SAILS VP, the SAILS Secretary or the SAILS President can reset a PIN'$p$);
-- 4
revoke execute on function public.v2_violation_followup_guard() from public, anon, authenticated;
revoke execute on function public.v2_vphoto_guard() from public, anon, authenticated;

-- Undo: delete from public.v2_role_capabilities where (capability = 'charges.waive' and role = 'president') or (capability = 'members.pin_reset' and role = 'secretary');
--       insert into public.v2_role_capabilities(role, capability) values ('mayor', 'discipline.decide_excuse');
--       grant execute on function public.v2_violation_followup_guard(), public.v2_vphoto_guard() to public, anon, authenticated;
--       (and restore the three notes and the three error messages shown above)
