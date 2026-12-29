-- v121: notification centre (history of what was pushed to each person, with read and unread). APPLIED 29 Dec 2026 (owner: "Approve V121").
-- Owner answers 29 Dec 2026: notification centre only (no global search or academic-year chip this round); everything that already sends a push appears;
-- keep everything for now (no clean-up job; any deletion rule would be its own approved migration).
-- Today a push is fire-and-forget: if the phone missed it, it is gone. About 40 functions send pushes through one helper, v2__directive_push(user, title, body).
-- This makes that helper also write one row per push to v2_notifications, first and quietly (a failure here never blocks the push or the action that caused it).
-- Each person reads only their own rows. They cannot add, edit or delete rows; marking read goes through v2_notifications_mark_read().
-- Nothing existing is changed apart from that one helper gaining the history insert. The push itself is exactly as before.
-- Undo: restore v2__directive_push from supabase/v36_directives.sql (or the definition before this file), then
--       drop function public.v2_notifications_mark_read(uuid[]); drop table public.v2_notifications;

create table public.v2_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  body text,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index v2_notifications_user_idx on public.v2_notifications (user_id, created_at desc);
alter table public.v2_notifications enable row level security;
revoke all on public.v2_notifications from public, anon, authenticated;
grant select on public.v2_notifications to authenticated;
grant all on public.v2_notifications to service_role;
create policy notif_read on public.v2_notifications for select to authenticated using (user_id = auth.uid());

create or replace function public.v2__directive_push(p_user uuid, p_title text, p_body text) returns void language plpgsql security definer set search_path = '' as $f$
declare s text;
begin
  begin
    if p_user is not null then
      insert into public.v2_notifications(user_id, title, body) values (p_user, left(coalesce(nullif(btrim(p_title), ''), 'Notification'), 200), left(p_body, 1000));
    end if;
  exception when others then null; end;
  select convert_from(value, 'UTF8') into s from public.v2_secrets where key = 'push_hook';
  if s is null then return; end if;
  begin
    perform net.http_post(url := 'https://gxwgkbplscsduscoeoph.supabase.co/functions/v1/notify-announcement',
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-hook-secret', s),
      body := jsonb_build_object('kind', 'duty', 'items', jsonb_build_array(jsonb_build_object('user_id', p_user, 'title', p_title, 'body', p_body))));
  exception when others then null; end;
end $f$;

create function public.v2_notifications_mark_read(p_ids uuid[] default null) returns integer language plpgsql security definer set search_path = '' as $f$
declare n integer;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  update public.v2_notifications set read_at = now() where user_id = auth.uid() and read_at is null and (p_ids is null or id = any (p_ids));
  get diagnostics n = row_count;
  return n;
end $f$;
revoke all on function public.v2_notifications_mark_read(uuid[]) from public, anon;
grant execute on function public.v2_notifications_mark_read(uuid[]) to authenticated, service_role;

do $r$ begin alter publication supabase_realtime add table public.v2_notifications; exception when others then null; end $r$;
