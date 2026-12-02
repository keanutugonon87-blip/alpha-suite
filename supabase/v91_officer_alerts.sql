-- v91: officer alerts. "Send me a test" and "is this device registered?" for the signed-in officer.
create or replace function public.v2_push_mine() returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.v2_push_subs where user_id = auth.uid() $$;
revoke all on function public.v2_push_mine() from public, anon;
grant execute on function public.v2_push_mine() to authenticated;

create or replace function public.v2_push_test() returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  if not public.v2_is_staff() then raise exception 'Officers only'; end if;
  select count(*)::int into n from public.v2_push_subs where user_id = auth.uid();
  if n = 0 then return 0; end if;
  perform public.v2__directive_push(auth.uid(), '🔔 Alert test', 'If you felt a buzz or saw this, alerts work on this phone.');
  return n;
end $$;
revoke all on function public.v2_push_test() from public, anon;
grant execute on function public.v2_push_test() to authenticated;
