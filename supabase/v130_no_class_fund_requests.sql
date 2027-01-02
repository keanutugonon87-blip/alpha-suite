-- v130: a Class Mayor can no longer send a "funds" request up.
-- APPLIED 2 Jan 2027 (owner approved v130). Rolled-back trial passed first.
-- Owner (1 Jan 2027): remove the Mayor fund requests and the Class Mayor's ability to request funds. The app already lost the button, the tab and the help entry.
-- This closes the same door in the database, so nobody can still send one by calling it directly. No "funds" request exists today (checked: only 2 activity requests), so nothing is lost.
-- Activity and other requests keep working and still go to the SAILS VP Internal. The old capabilities classask.view_funds / decide_funds / release stay as they are (they match nothing now).
create or replace function public.v2_class_ask(p_kind text, p_title text, p_details text, p_amount numeric) returns uuid language plpgsql security definer set search_path = '' as $f$
declare rid uuid; v record;
begin
  if not public.v2_can('classask.send') then raise exception 'Only the Class Mayor sends a request up'; end if;
  if p_kind = 'funds' then raise exception 'A Class Mayor does not request funds'; end if;
  insert into public.v2_class_asks(from_name, kind, title, details, amount)
  values (public.v2__who(), case when p_kind = 'activity' then p_kind else 'other' end, btrim(p_title), nullif(btrim(coalesce(p_details, '')), ''), p_amount) returning id into rid;
  for v in select user_id from public.v2_profiles where role = 'vp_internal' loop
    perform public.v2__directive_push(v.user_id, 'Request from the Class Mayor', btrim(p_title));
  end loop;
  return rid;
end $f$;
-- Undo: re-create the function from supabase/v46_class_mayor_line.sql (the version that accepts 'funds' and notifies the SAILS Treasurer).
