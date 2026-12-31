-- v126: alert the Class Treasurer when a collection opens or stops.
-- APPLIED 31 Dec 2026 (owner approved v126). Rolled-back trial passed first.
-- Owner (30 Dec 2026) picked the collection follow-ups. This is the database part: when the SAILS Treasurer opens a collection, the people seated as the
-- treasurer of that class get a notification (history + push, through the existing v2__directive_push helper). Stopping or closing it sends a "stopped" alert.
-- The other follow-ups (open for all classes at once, "who collected" report) are app-only.
create function public.v2_charge_open_notify() returns trigger language plpgsql security definer set search_path = '' as $f$
declare u record; cn text;
begin
  if auth.uid() is null then return new; end if;   -- SQL editor / maintenance
  if tg_op = 'INSERT' and not new.collecting then return new; end if;
  if tg_op = 'UPDATE' and new.collecting is not distinct from old.collecting then return new; end if;
  select name into cn from public.v2_units where id = new.unit_id;
  for u in select distinct s.user_id from public.v2_seat_holders s where s.unit_id = new.unit_id and s.seat = 'treasurer' and s.status in ('active', 'acting') and s.user_id is not null loop
    perform public.v2__directive_push(u.user_id,
      case when new.collecting then 'Collection open: ' || new.title else 'Collection stopped: ' || new.title end,
      case when new.collecting then 'The SAILS Treasurer opened "' || new.title || '" for ' || coalesce(cn, 'your class') || '. Collect P' || trim(to_char(new.amount, 'FM999,999,990.00')) || ' per student on the Desk.'
           else 'The SAILS Treasurer stopped collecting for "' || new.title || '". Do not record more payments until it is opened again.' end);
  end loop;
  return new;
end $f$;
revoke execute on function public.v2_charge_open_notify() from public, anon, authenticated;
create trigger z_charge_open_notify after insert or update on public.v2_charges for each row execute function public.v2_charge_open_notify();
-- Undo: drop trigger z_charge_open_notify on public.v2_charges; drop function public.v2_charge_open_notify();
