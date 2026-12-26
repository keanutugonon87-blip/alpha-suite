-- v116: resetting a student's PIN becomes the work of the SAILS President, VP Internal, VP External and SAILS Treasurer.
-- APPLIED 27 Dec 2026 (owner: "approve v116"; the first attempt timed out at the connector prompt and saved nothing, applied on the second).
-- Owner (27 Dec 2026): the Class Mayor must not reset PINs; it belongs to the SAILS VPs and the SAILS Treasurer. Chosen: President, VP Internal, VP External, SAILS Treasurer.
-- members.pin_reset holders after: sails_president, treasurer, vp_internal, vp_external (Class Mayor and Class Treasurer removed).
-- members.pin_view (see who has a PIN set) is unchanged.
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
-- Undo: delete from public.v2_role_capabilities where capability='members.pin_reset' and role in ('vp_internal','vp_external'); insert into public.v2_role_capabilities(role, capability) values ('mayor','members.pin_reset'),('class_treasurer','members.pin_reset');
