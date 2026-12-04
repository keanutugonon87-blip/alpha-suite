-- v93: Google Docs becomes the place the Secretary types minutes, resolutions and letters.
-- The app makes the Doc, shares it with the Secretary's Google account, and pulls what she types back into the record
-- (title and text) while it is a draft or returned. Once it is sent for approval the record is locked and the Doc is a copy.
alter table public.v2_office_records
  add column if not exists gdoc_flow text,
  add column if not exists gdoc_modified text;

create or replace function public.v2_run_gdoc_pull() returns void
language plpgsql security definer set search_path = '' as $$
declare s text;
begin
  if not exists (select 1 from public.v2_office_records where gdoc_id is not null and flow in ('draft', 'returned')) then return; end if;
  select convert_from(value, 'UTF8') into s from public.v2_secrets where key = 'push_hook';
  if s is null then return; end if;
  perform net.http_post(url := 'https://gxwgkbplscsduscoeoph.supabase.co/functions/v1/drive-sync',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-hook-secret', s), body := '{"action":"pull"}'::jsonb);
end $$;
revoke all on function public.v2_run_gdoc_pull() from public, anon, authenticated;
select cron.schedule('alpha28-gdoc-pull', '*/2 * * * *', $$select public.v2_run_gdoc_pull()$$);
