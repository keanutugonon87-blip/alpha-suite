-- v115: closing and reopening months and periods, and excusing (waiving) charges, become the SAILS Treasurer's work.
-- NOT YET APPLIED (drafted 26 Dec 2026). Apply only on the owner's explicit "Approve v115".
-- Owner answers 26 Dec 2026: the SAILS Treasurer (role 'treasurer') is the one who opens/closes/reopens months and periods and waives; the Class Treasurer follows.
-- VPs keep excusing students (owner's selection "VPs keep excusing; Class Mayor loses it").
-- Capability holders after this change: month.close = treasurer; charges.waive = treasurer, vp_internal, vp_external; charges.unwaive = treasurer.
-- month.verify is unchanged (auditor, class_treasurer, mayor, treasurer, both VPs). Entry approvals and charges.delete are unchanged.
-- Not included: creating, editing or closing a charge by the SAILS Treasurer (needs a class picker in the app; today only the Class Treasurer creates charges).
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
-- Undo: delete from public.v2_role_capabilities where role = 'treasurer' and capability in ('month.close','charges.waive','charges.unwaive');
--       insert into public.v2_role_capabilities(role, capability) values ('mayor','month.close'),('mayor','charges.waive'),('mayor','charges.unwaive');
--       (the function messages and capability notes would also need their old text put back)
