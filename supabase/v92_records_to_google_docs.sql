-- v92: every Secretary record (minutes, resolutions, letters) becomes a Google Doc in the SAILS President's linked Drive,
-- and the Doc is refreshed when the record changes or moves through review and approval. Confidential records are never copied.
alter table public.v2_office_records
  add column if not exists gdoc_id text,
  add column if not exists gdoc_hash text,
  add column if not exists gdoc_synced_at timestamptz,
  add column if not exists gdoc_error text;

create or replace function public.v2__drive_record_push() returns trigger
language plpgsql security definer set search_path = '' as $$
declare s text;
begin
  if new.confidential then return new; end if;
  select convert_from(value, 'UTF8') into s from public.v2_secrets where key = 'push_hook';
  if s is null then return new; end if;
  begin
    perform net.http_post(url := 'https://gxwgkbplscsduscoeoph.supabase.co/functions/v1/drive-sync',
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-hook-secret', s),
      body := jsonb_build_object('action', 'record', 'id', new.id));
  exception when others then null; end;
  return new;
end $$;
revoke all on function public.v2__drive_record_push() from public, anon, authenticated;

drop trigger if exists v2_office_gdoc on public.v2_office_records;
create trigger v2_office_gdoc
  after insert or update of title, body, on_date, party, status, items, link, confidential, flow, flow_note, classification, reviewed_at, approved_at, published_at
  on public.v2_office_records
  for each row when (new.kind in ('minutes', 'resolution', 'letter_in', 'letter_out'))
  execute function public.v2__drive_record_push();
