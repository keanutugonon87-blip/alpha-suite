-- v124: the Class Mayor has no money powers.
-- APPLIED 30 Dec 2026 (owner: "approve v124"; the first attempt timed out at the connector prompt and saved nothing, applied on the second); verified read-only on the live database.
-- Owner (30 Dec 2026, option A): class money is not the Mayor's job. SAILS facilitates the money; the Class Treasurer only collects when the SAILS Treasurer directs it.
-- Removed from the Class Mayor (role 'mayor'): charges.delete, entries.update, entries.approve, entries.second_approve, month.verify.
-- Unchanged: the Mayor still reads the finance screens (finance.*, collections.view_unconfirmed) and keeps every non-money power.
-- Nothing in the database is waiting on the Mayor: 0 pending entries, no month checks.
-- Known gap, decided by the owner later: entries.approve (small expenses under the second-approval limit) now has no holder, so a small expense recorded by a
--   treasurer would wait for an approver nobody holds. Large expenses still go to a second officer (VPs, Secretary, SAILS Treasurer) and are unaffected.
delete from public.v2_role_capabilities where role = 'mayor' and capability in ('charges.delete', 'entries.update', 'entries.approve', 'entries.second_approve', 'month.verify');
update public.v2_capabilities set note = 'class_treasurer, treasurer' where code = 'charges.delete';
update public.v2_capabilities set note = 'class_treasurer, treasurer' where code = 'entries.update';
update public.v2_capabilities set note = '(no holder)' where code = 'entries.approve';
update public.v2_capabilities set note = 'secretary, treasurer, vp_internal, vp_external' where code = 'entries.second_approve';
update public.v2_capabilities set note = 'auditor, class_treasurer, treasurer, vp_internal, vp_external' where code = 'month.verify';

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
select pg_temp.patchfn('v2_approve_entry', $p$'Only the Mayor can approve this entry'$p$, $p$'This entry needs an approver that is not set up yet. Ask the SAILS President'$p$);
select pg_temp.patchfn('v2_verify_month', $p$'Only the Auditor, Vice Mayor, Treasurer or Mayor can verify a month'$p$, $p$'Only the Auditor, a SAILS VP or a Treasurer can verify a month'$p$);

-- Undo: insert into public.v2_role_capabilities(role, capability) values ('mayor','charges.delete'),('mayor','entries.update'),('mayor','entries.approve'),('mayor','entries.second_approve'),('mayor','month.verify');
--       (and restore the five notes and the two error messages shown above)
