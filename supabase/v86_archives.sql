-- v86: Archives. The SAILS Secretary writes the official minutes and other non-confidential documents,
-- the SAILS President approves them, and an approved document shows to every student in Records.
-- Draft -> sent for approval -> published (or returned with a reason). The President can take a published document down.
-- Officers read published documents; drafts are seen only by the Secretary and the President. Safe to run again.

create table if not exists public.v2_archive (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('cbl', 'membership', 'election', 'minutes', 'resolution', 'plan', 'accomplishment', 'financial', 'inventory', 'other')),
  title text not null check (char_length(title) between 2 and 120),
  ref_no text check (ref_no is null or char_length(ref_no) <= 40),
  on_date date not null default ((now() at time zone 'Asia/Manila')::date),
  body text check (body is null or char_length(body) <= 6000),
  link text check (link is null or char_length(link) <= 300),
  status text not null default 'draft' check (status in ('draft', 'pending', 'published', 'returned')),
  note text check (note is null or char_length(note) <= 300),
  created_by uuid default auth.uid(), created_by_name text,
  submitted_at timestamptz,
  decided_by_name text, decided_at timestamptz,
  published_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (body is not null or link is not null)
);
create index if not exists v2_archive_idx on public.v2_archive(status, on_date desc);
create unique index if not exists v2_archive_ref_idx on public.v2_archive(ref_no) where ref_no is not null;
alter table public.v2_archive enable row level security;
revoke all on public.v2_archive from anon;
revoke insert, update, delete on public.v2_archive from authenticated;
do $do$ begin
  if not exists (select 1 from pg_policies where tablename = 'v2_archive' and policyname = 'archive_read') then
    create policy archive_read on public.v2_archive for select to authenticated
      using ((status = 'published' and public.v2_is_staff()) or public.v2_role() = 'secretary' or public.v2_is_president());
  end if;
end $do$;
do $do$ begin
  if not exists (select 1 from pg_trigger where tgname = 'v2_archive_audit') then
    create trigger v2_archive_audit after insert or delete or update on public.v2_archive for each row execute function public.v2_audit_trigger();
  end if;
  begin alter publication supabase_realtime add table public.v2_archive; exception when others then null; end;
end $do$;

create or replace function public.v2_archive_save(p_id uuid, p_kind text, p_title text, p_on date, p_body text, p_link text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare a public.v2_archive; rid uuid := p_id; pre text; n int; y text := to_char(now() at time zone 'Asia/Manila', 'YYYY');
  b text := nullif(btrim(coalesce(p_body, '')), ''); l text := nullif(btrim(coalesce(p_link, '')), '');
begin
  if public.v2_role() <> 'secretary' then raise exception 'Only the SAILS Secretary writes archive documents'; end if;
  if p_kind not in ('cbl', 'membership', 'election', 'minutes', 'resolution', 'plan', 'accomplishment', 'financial', 'inventory', 'other') then raise exception 'Choose the kind of document'; end if;
  if char_length(btrim(coalesce(p_title, ''))) < 2 then raise exception 'Give the document a title'; end if;
  if b is null and l is null then raise exception 'Write the text or add a link to the document'; end if;
  if l is not null and l !~* '^https://' then raise exception 'The link must start with https://'; end if;
  if rid is null then
    pre := case p_kind when 'minutes' then 'MIN' when 'resolution' then 'RES' when 'cbl' then 'CBL' when 'membership' then 'MEM' when 'election' then 'ELE' when 'plan' then 'PLN'
                       when 'accomplishment' then 'ACC' when 'financial' then 'FIN' when 'inventory' then 'INV' else 'DOC' end;
    perform pg_advisory_xact_lock(hashtext('archive_ref'));
    select count(*) + 1 into n from public.v2_archive where ref_no like pre || '-' || y || '-%';
    insert into public.v2_archive(kind, title, ref_no, on_date, body, link, created_by_name)
    values (p_kind, left(btrim(p_title), 120), pre || '-' || y || '-' || lpad(n::text, 3, '0'), coalesce(p_on, (now() at time zone 'Asia/Manila')::date), left(b, 6000), l, public.v2__who()) returning id into rid;
  else
    select * into a from public.v2_archive where id = rid for update;
    if a.id is null then raise exception 'Document not found'; end if;
    if a.status not in ('draft', 'returned') then raise exception 'This document was already sent for approval and can no longer be edited'; end if;
    update public.v2_archive set kind = p_kind, title = left(btrim(p_title), 120), on_date = coalesce(p_on, on_date), body = left(b, 6000), link = l, updated_at = now() where id = rid;
  end if;
  return rid;
end $$;

create or replace function public.v2_archive_submit(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.v2_archive; v record;
begin
  if public.v2_role() <> 'secretary' then raise exception 'Only the SAILS Secretary sends a document for approval'; end if;
  select * into a from public.v2_archive where id = p_id for update;
  if a.id is null then raise exception 'Document not found'; end if;
  if a.status not in ('draft', 'returned') then raise exception 'This document was already sent'; end if;
  update public.v2_archive set status = 'pending', submitted_at = now(), note = null, updated_at = now() where id = p_id;
  for v in select user_id from public.v2_profiles where role = 'sails_president' loop
    perform public.v2__directive_push(v.user_id, 'An archive document needs your approval', a.title);
  end loop;
end $$;

create or replace function public.v2_archive_decide(p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.v2_archive; n text := nullif(btrim(coalesce(p_note, '')), ''); who text := public.v2__who(); ok boolean := coalesce(p_ok, false);
begin
  if not public.v2_is_president() then raise exception 'Only the SAILS President approves archive documents'; end if;
  select * into a from public.v2_archive where id = p_id for update;
  if a.id is null then raise exception 'Document not found'; end if;
  if a.status not in ('pending', 'published') then raise exception 'This document is not waiting for approval'; end if;
  if a.status = 'published' and ok then raise exception 'This document is already published'; end if;
  if not ok and n is null then raise exception 'Say what needs to change'; end if;
  if ok then
    update public.v2_archive set status = 'published', note = n, decided_by_name = who, decided_at = now(), published_at = now(), updated_at = now() where id = p_id;
  else
    update public.v2_archive set status = 'returned', note = left(n, 300), decided_by_name = who, decided_at = now(), published_at = null, updated_at = now() where id = p_id;
  end if;
  perform public.v2__directive_push(a.created_by, case when ok then 'Archive document approved' else 'Archive document returned' end, a.title || coalesce(' · ' || n, ''));
end $$;

create or replace function public.v2_archive_delete(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.v2_archive;
begin
  if public.v2_role() <> 'secretary' then raise exception 'Only the SAILS Secretary deletes a draft'; end if;
  select * into a from public.v2_archive where id = p_id for update;
  if a.id is null then raise exception 'Document not found'; end if;
  if a.status not in ('draft', 'returned') then raise exception 'Only a draft can be deleted'; end if;
  delete from public.v2_archive where id = p_id;
end $$;

-- what students see
create or replace function public.v2_public_archive() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v text := public.v2__viewer();
begin
  if v is null then raise exception 'Sign in required' using errcode = '28000'; end if;
  if v = 'guest' then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'ref_no', ref_no, 'title', title, 'on_date', on_date, 'body', body, 'link', link, 'published_at', published_at) order by on_date desc, published_at desc)
    from public.v2_archive where status = 'published'), '[]'::jsonb);
end $$;

revoke all on function public.v2_archive_save(uuid, text, text, date, text, text), public.v2_archive_submit(uuid), public.v2_archive_decide(uuid, boolean, text), public.v2_archive_delete(uuid), public.v2_public_archive() from public, anon;
grant execute on function public.v2_archive_save(uuid, text, text, date, text, text), public.v2_archive_submit(uuid), public.v2_archive_decide(uuid, boolean, text), public.v2_archive_delete(uuid) to authenticated;
grant execute on function public.v2_public_archive() to anon, authenticated;

do $do$ declare src text;
begin
  select pg_get_functiondef('public.v2_schema_marks()'::regprocedure) into src;
  if src not like '%''v86''%' then
    src := replace(src, E'  return mk;', E'  mk := mk || jsonb_build_object(''v86'', to_regclass(''public.v2_archive'') is not null);\n  return mk;');
    execute src;
  end if;
end $do$;
