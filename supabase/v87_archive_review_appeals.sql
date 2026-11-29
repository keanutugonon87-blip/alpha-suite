-- v87: the Archives chain follows the Line of Authority (needs v86).
--   SAILS Secretary writes -> SAILS VP Internal reviews -> SAILS President gives the final decision and publishes.
--   Either reviewer can return a document to the Secretary with a reason. The President can take a published document down.
--   A Class Secretary can read published documents and send an appeal when something is wrong; the SAILS Secretary, VP Internal and President see it.
-- Safe to run again.
alter table public.v2_archive drop constraint if exists v2_archive_status_check;
alter table public.v2_archive add constraint v2_archive_status_check check (status in ('draft', 'review', 'pending', 'published', 'returned'));
alter table public.v2_archive add column if not exists vpi_name text;
alter table public.v2_archive add column if not exists vpi_at timestamptz;

create or replace function public.v2_archive_submit(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.v2_archive; v record;
begin
  if public.v2_role() <> 'secretary' then raise exception 'Only the SAILS Secretary sends a document for review'; end if;
  select * into a from public.v2_archive where id = p_id for update;
  if a.id is null then raise exception 'Document not found'; end if;
  if a.status not in ('draft', 'returned') then raise exception 'This document was already sent'; end if;
  update public.v2_archive set status = 'review', submitted_at = now(), note = null, vpi_name = null, vpi_at = null, decided_by_name = null, decided_at = null, updated_at = now() where id = p_id;
  for v in select user_id from public.v2_profiles where role = 'vp_internal' loop
    perform public.v2__directive_push(v.user_id, 'An archive document needs your review', a.title);
  end loop;
end $$;

create or replace function public.v2_archive_review(p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.v2_archive; n text := nullif(btrim(coalesce(p_note, '')), ''); who text := public.v2__who(); ok boolean := coalesce(p_ok, false); v record;
begin
  if public.v2_role() <> 'vp_internal' then raise exception 'Only the SAILS VP Internal reviews archive documents'; end if;
  select * into a from public.v2_archive where id = p_id for update;
  if a.id is null then raise exception 'Document not found'; end if;
  if a.status <> 'review' then raise exception 'This document is not waiting for your review'; end if;
  if not ok and n is null then raise exception 'Say what needs to change'; end if;
  if ok then
    update public.v2_archive set status = 'pending', vpi_name = who, vpi_at = now(), note = n, updated_at = now() where id = p_id;
    for v in select user_id from public.v2_profiles where role = 'sails_president' loop
      perform public.v2__directive_push(v.user_id, 'An archive document needs your final decision', a.title);
    end loop;
  else
    update public.v2_archive set status = 'returned', note = left(n, 300), decided_by_name = who, decided_at = now(), updated_at = now() where id = p_id;
    perform public.v2__directive_push(a.created_by, 'Archive document returned', a.title || ' · ' || n);
  end if;
end $$;

create or replace function public.v2_archive_decide(p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.v2_archive; n text := nullif(btrim(coalesce(p_note, '')), ''); who text := public.v2__who(); ok boolean := coalesce(p_ok, false);
begin
  if not public.v2_is_president() then raise exception 'Only the SAILS President decides on archive documents'; end if;
  select * into a from public.v2_archive where id = p_id for update;
  if a.id is null then raise exception 'Document not found'; end if;
  if a.status not in ('pending', 'published') then raise exception 'This document is not waiting for your decision. The VP Internal reviews it first'; end if;
  if a.status = 'published' and ok then raise exception 'This document is already published'; end if;
  if not ok and n is null then raise exception 'Say why'; end if;
  if ok then
    update public.v2_archive set status = 'published', note = n, decided_by_name = who, decided_at = now(), published_at = now(), updated_at = now() where id = p_id;
  else
    update public.v2_archive set status = 'returned', note = left(n, 300), decided_by_name = who, decided_at = now(), published_at = null, updated_at = now() where id = p_id;
  end if;
  perform public.v2__directive_push(a.created_by, case when ok then 'Archive document approved' else 'Archive document returned' end, a.title || coalesce(' · ' || n, ''));
end $$;

-- appeals from a Class Secretary
create table if not exists public.v2_archive_appeals (
  id uuid primary key default gen_random_uuid(),
  archive_id uuid not null references public.v2_archive(id) on delete cascade,
  note text not null check (char_length(note) between 3 and 500),
  by_id uuid default auth.uid(), by_name text,
  status text not null default 'open' check (status in ('open', 'resolved')),
  reply text check (reply is null or char_length(reply) <= 500),
  resolved_by_name text, resolved_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists v2_archive_appeals_idx on public.v2_archive_appeals(archive_id, created_at desc);
alter table public.v2_archive_appeals enable row level security;
revoke all on public.v2_archive_appeals from anon;
revoke insert, update, delete on public.v2_archive_appeals from authenticated;
do $do$ begin
  if not exists (select 1 from pg_policies where tablename = 'v2_archive_appeals' and policyname = 'appeals_read') then
    create policy appeals_read on public.v2_archive_appeals for select to authenticated
      using (by_id = (select auth.uid()) or public.v2_role() in ('secretary', 'vp_internal') or public.v2_is_president());
  end if;
  begin alter publication supabase_realtime add table public.v2_archive_appeals; exception when others then null; end;
end $do$;

create or replace function public.v2_archive_appeal(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.v2_archive; n text := btrim(coalesce(p_note, '')); v record;
begin
  if public.v2_role() <> 'class_secretary' then raise exception 'Only a Class Secretary sends an appeal'; end if;
  if char_length(n) < 3 then raise exception 'Say what is wrong with the document'; end if;
  select * into a from public.v2_archive where id = p_id and status = 'published';
  if a.id is null then raise exception 'Document not found'; end if;
  if (select count(*) from public.v2_archive_appeals where archive_id = p_id and by_id = auth.uid() and status = 'open') >= 2 then raise exception 'You already have open appeals on this document'; end if;
  insert into public.v2_archive_appeals(archive_id, note, by_name) values (p_id, left(n, 500), public.v2__who());
  for v in select user_id from public.v2_profiles where role in ('secretary', 'vp_internal') loop
    perform public.v2__directive_push(v.user_id, 'Appeal on an archive document', a.title || ' · ' || left(n, 120));
  end loop;
end $$;

create or replace function public.v2_archive_appeal_resolve(p_id uuid, p_reply text) returns void
language plpgsql security definer set search_path = '' as $$
declare ap public.v2_archive_appeals; r text := nullif(btrim(coalesce(p_reply, '')), '');
begin
  if not (public.v2_role() in ('secretary', 'vp_internal') or public.v2_is_president()) then raise exception 'Only the SAILS Secretary, VP Internal or President answers an appeal'; end if;
  select * into ap from public.v2_archive_appeals where id = p_id for update;
  if ap.id is null then raise exception 'Appeal not found'; end if;
  if ap.status <> 'open' then raise exception 'This appeal was already answered'; end if;
  if r is null then raise exception 'Write your answer'; end if;
  update public.v2_archive_appeals set status = 'resolved', reply = left(r, 500), resolved_by_name = public.v2__who(), resolved_at = now() where id = p_id;
  perform public.v2__directive_push(ap.by_id, 'Your appeal was answered', left(r, 140));
end $$;

-- the VP Internal must see documents waiting for review and for the President
alter policy archive_read on public.v2_archive using ((status = 'published' and public.v2_is_staff()) or public.v2_role() in ('secretary', 'vp_internal') or public.v2_is_president());
revoke all on function public.v2_archive_review(uuid, boolean, text), public.v2_archive_appeal(uuid, text), public.v2_archive_appeal_resolve(uuid, text) from public, anon;
grant execute on function public.v2_archive_review(uuid, boolean, text), public.v2_archive_appeal(uuid, text), public.v2_archive_appeal_resolve(uuid, text) to authenticated;

do $do$ declare src text;
begin
  select pg_get_functiondef('public.v2_schema_marks()'::regprocedure) into src;
  if src not like '%''v87''%' then
    src := replace(src, E'  return mk;', E'  mk := mk || jsonb_build_object(''v87'', to_regprocedure(''public.v2_archive_review(uuid,boolean,text)'') is not null);\n  return mk;');
    execute src;
  end if;
end $do$;
