-- APPLIED live 6 Dec 2026.
-- v96: (1) record cash RELEASED against an approved fund budget request, kept apart from requested / approved / liquidated;
--      (2) a small audit entry every time someone exports a finance report from the website.
-- Nothing here changes an existing table or function. UNDO is at the bottom.

-- 1. Releases: append-only. Each row is one hand-over of cash. Nobody can edit or delete a row (even by mistake);
--    a wrong entry is fixed by a note and a new row, and every insert is also kept in the audit trail.
create table if not exists public.v2_fbr_releases (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.v2_budget_requests(id) on delete restrict,
  amount numeric(12,2) not null check (amount > 0),
  released_on date not null default ((now() at time zone 'Asia/Manila')::date),
  note text check (note is null or char_length(note) <= 300),
  released_by uuid not null default auth.uid(),
  released_by_name text,
  created_at timestamptz not null default now()
);
create index if not exists v2_fbr_releases_request on public.v2_fbr_releases(request_id);
alter table public.v2_fbr_releases enable row level security;
drop policy if exists fbr_rel_read on public.v2_fbr_releases;
create policy fbr_rel_read on public.v2_fbr_releases for select to authenticated using (public.v2_is_staff());
revoke all on public.v2_fbr_releases from public, anon, authenticated;
grant select on public.v2_fbr_releases to authenticated;

create or replace function public.v2_fbr_releases_lock() returns trigger
language plpgsql set search_path = '' as $$
begin raise exception 'Released amounts cannot be changed or deleted. Add a new entry with a note instead.'; end $$;
drop trigger if exists v2_fbr_releases_lock on public.v2_fbr_releases;
create trigger v2_fbr_releases_lock before update or delete on public.v2_fbr_releases for each row execute function public.v2_fbr_releases_lock();
drop trigger if exists v2_fbr_releases_audit on public.v2_fbr_releases;
create trigger v2_fbr_releases_audit after insert on public.v2_fbr_releases for each row execute function public.v2_audit_trigger();

-- Only the SAILS Treasurer records a release, only on an approved or filed request, never more than the approved total in all.
create or replace function public.v2_fbr_release(p_id uuid, p_amount numeric, p_note text default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r public.v2_budget_requests; already numeric; amt numeric := round(coalesce(p_amount, 0), 2); nid uuid;
begin
  if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer records released cash'; end if;
  select * into r from public.v2_budget_requests where id = p_id for update;
  if not found then raise exception 'Request not found'; end if;
  if r.status not in ('approved', 'filed') then raise exception 'Cash can only be released for an approved request'; end if;
  if amt <= 0 then raise exception 'Enter an amount above zero'; end if;
  select coalesce(sum(amount), 0) into already from public.v2_fbr_releases where request_id = p_id;
  if already + amt > r.total then
    raise exception 'That would release % in all, more than the approved %', to_char(already + amt, 'FM999,999,990.00'), to_char(r.total, 'FM999,999,990.00');
  end if;
  insert into public.v2_fbr_releases(request_id, amount, note, released_by, released_by_name)
    values (p_id, amt, nullif(btrim(coalesce(p_note, '')), ''), auth.uid(), (select full_name from public.v2_profiles where user_id = auth.uid()))
    returning id into nid;
  return nid;
end $$;
revoke execute on function public.v2_fbr_release(uuid, numeric, text) from public, anon;
grant execute on function public.v2_fbr_release(uuid, numeric, text) to authenticated;

-- 2. Export log: the website calls this just before it saves a report file.
create or replace function public.v2_log_export(p_what text, p_rows integer) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.v2_is_staff() then raise exception 'Not allowed'; end if;
  perform public.v2__admin_log('export', left(btrim(coalesce(p_what, 'report')), 80) || ' · ' || greatest(coalesce(p_rows, 0), 0) || ' rows');
end $$;
revoke execute on function public.v2_log_export(text, integer) from public, anon;
grant execute on function public.v2_log_export(text, integer) to authenticated;

-- UNDO (only if nothing has been released yet, because release rows can never be deleted):
-- drop function if exists public.v2_log_export(text, integer);
-- drop function if exists public.v2_fbr_release(uuid, numeric, text);
-- drop table if exists public.v2_fbr_releases;
-- drop function if exists public.v2_fbr_releases_lock();
