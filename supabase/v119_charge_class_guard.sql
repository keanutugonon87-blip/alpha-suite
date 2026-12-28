-- v119: a charge must name its class, only a real class section is allowed, and the class cannot change once money has been collected or an excuse recorded.
-- APPLIED 28 Dec 2026 (owner: "approve v119"; the first attempt timed out at the connector prompt and saved nothing, applied on the second). Verified live read-only: trigger a0_charge_class_guard before aa_fill_unit, function present, not executable by anon or signed-in users directly, 2 charges untouched, 149 capabilities, 349 role rows.
-- Trial (rolled back) in supabase/tests/charge_class_guard.sql.
-- Trial result (28 Dec 2026, live database, real row-level security, rolled back): SAILS Treasurer with no class refused; with 1-Bravo or 1-Alpha saved under that class; the SAILS department row and an unknown id refused;
--   class change allowed on a charge with no collections; refused on "Siglakas" (21 collections) and on a charge with an excuse; closing and amount edits still work; a Class Treasurer with no class given lands in the own class,
--   is refused for another class; the Mayor still cannot add charges; the 2 existing charges are untouched.
-- Why: the SAILS Treasurer already may add, change and close charges for any class (charges.record, v2__unit_ok is true for SAILS officers; tested). But a charge saved without a class
--   silently went to the class of the person's own seat (1-Alpha for the SAILS Treasurer), and the class of a charge could be edited after students had paid. That would move money between classes.
-- Rules after this:
--   1. SAILS officers (anyone with the SAILS-wide view) must say which class a new charge is for. Class officers are unchanged: their own class is filled in.
--   2. The class must be a class section (not the SAILS department row, not an unknown id).
--   3. The class of a charge cannot be changed once it has any collection or excuse (entries or waivers). Close it and make a new one instead.
-- Not changed: who may record or delete charges (charges.record, charges.delete), RLS policies, v2_balances (it already matches charges to students by class).
-- Existing charges are not touched (the rules apply to new writes only).

create or replace function public.v2_charge_class_guard() returns trigger language plpgsql security definer set search_path = '' as $f$
begin
  if tg_op = 'INSERT' and new.unit_id is null and auth.uid() is not null and public.v2__global_view() then
    raise exception 'Choose the class this charge is for';
  end if;
  if new.unit_id is not null and (tg_op = 'INSERT' or new.unit_id is distinct from old.unit_id)
     and not exists (select 1 from public.v2_units u where u.id = new.unit_id and u.kind = 'section') then
    raise exception 'A charge belongs to a class section';
  end if;
  if tg_op = 'UPDATE' and new.unit_id is distinct from old.unit_id
     and (exists (select 1 from public.v2_entries e where e.charge_id = old.id) or exists (select 1 from public.v2_waivers w where w.charge_id = old.id)) then
    raise exception 'This charge already has collections or excuses, so its class cannot be changed. Close it and make a new charge for the other class';
  end if;
  return new;
end $f$;

revoke all on function public.v2_charge_class_guard() from public, anon, authenticated;

-- "a0_" sorts before the existing "aa_fill_unit", so it sees the class exactly as the app sent it
drop trigger if exists a0_charge_class_guard on public.v2_charges;
create trigger a0_charge_class_guard before insert or update of unit_id on public.v2_charges for each row execute function public.v2_charge_class_guard();

-- Undo: drop trigger a0_charge_class_guard on public.v2_charges; drop function public.v2_charge_class_guard();
