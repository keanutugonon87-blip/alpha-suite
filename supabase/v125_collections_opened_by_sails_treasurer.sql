-- v125: a collection is a charge that the SAILS Treasurer has OPENED. The Class Treasurer only collects on open collections.
-- APPLIED 30 Dec 2026 (owner: "approve v125"); verified read-only on the live database.
-- Owner (30 Dec 2026): "the Class Treasurer only collects once directed by the SAILS Treasurer. The SAILS Treasurer opens the collection, then the Class Treasurers
-- scan the QR codes for it", like the General Marshal opens an inspection. Chosen: a charge with an open/close switch; scan QR with a manual pick as backup;
-- the Class Treasurer loses creating/editing/deleting charges and free-form collections.
--  1. v2_charges gets collecting (default false), opened_at, opened_by_name. Charges that are open today (not closed) stay collectible: backfilled collecting = true.
--  2. New capability collections.open: SAILS Treasurer only. A guard trigger lets only that capability change collecting; closing a charge also stops collecting.
--  3. charges.record and charges.delete: the Class Treasurer is removed (SAILS Treasurer keeps both).
--  4. A guard trigger on v2_entries: a collection (not a fine) must point to a charge of the same class that is open and collecting; otherwise it is refused.
--     Fines (entries with a violation) are not affected. Maintenance runs without a signed-in user are not affected.
alter table public.v2_charges add column collecting boolean not null default false, add column opened_at timestamptz, add column opened_by_name text;
update public.v2_charges set collecting = true, opened_at = now(), opened_by_name = 'Open before v125' where not closed;

insert into public.v2_capabilities(code, module, label, note)
  select 'collections.open', module, 'Open or stop a collection', 'treasurer (the SAILS Treasurer only)' from public.v2_capabilities where code = 'collections.confirm';
insert into public.v2_role_capabilities(role, capability) values ('treasurer', 'collections.open');
delete from public.v2_role_capabilities where role = 'class_treasurer' and capability in ('charges.record', 'charges.delete');
update public.v2_capabilities set note = 'treasurer (the SAILS Treasurer only)' where code in ('charges.record', 'charges.delete');

create function public.v2_charge_open_guard() returns trigger language plpgsql security definer set search_path = '' as $f$
declare ins boolean := tg_op = 'INSERT';
begin
  if auth.uid() is null then return new; end if;   -- SQL editor / maintenance
  if new.closed then new.collecting := false; end if;   -- closing a charge ends collecting
  if (ins and new.collecting) or (not ins and new.collecting is distinct from old.collecting) then
    if not public.v2_can('collections.open') then raise exception 'Only the SAILS Treasurer opens or stops a collection'; end if;
    if new.collecting then new.opened_at := now(); new.opened_by_name := public.v2__who(); end if;
  end if;
  return new;
end $f$;
revoke execute on function public.v2_charge_open_guard() from public, anon, authenticated;
create trigger a1_charge_open_guard before insert or update on public.v2_charges for each row execute function public.v2_charge_open_guard();

create function public.v2_entry_open_collection_guard() returns trigger language plpgsql security definer set search_path = '' as $f$
begin
  if auth.uid() is null or new.kind is distinct from 'collection' or new.violation_id is not null then return new; end if;
  if new.charge_id is null or not exists (select 1 from public.v2_charges c where c.id = new.charge_id and c.unit_id = new.unit_id and c.collecting and not c.closed) then
    raise exception 'The SAILS Treasurer has not opened this collection. Ask in Requests to the Treasurer';
  end if;
  return new;
end $f$;
revoke execute on function public.v2_entry_open_collection_guard() from public, anon, authenticated;
create trigger ab_entry_open_collection_guard before insert on public.v2_entries for each row execute function public.v2_entry_open_collection_guard();

-- Undo: drop trigger ab_entry_open_collection_guard on public.v2_entries; drop function public.v2_entry_open_collection_guard();
--       drop trigger a1_charge_open_guard on public.v2_charges; drop function public.v2_charge_open_guard();
--       insert into public.v2_role_capabilities(role, capability) values ('class_treasurer','charges.record'),('class_treasurer','charges.delete');
--       delete from public.v2_role_capabilities where capability = 'collections.open'; delete from public.v2_capabilities where code = 'collections.open';
--       alter table public.v2_charges drop column collecting, drop column opened_at, drop column opened_by_name;  (and restore the two notes)
