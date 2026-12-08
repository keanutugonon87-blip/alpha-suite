-- v100 (APPLIED live 8 Dec 2026): follow-up on a violation (blueprint 6.8): a note, up to 3 evidence photos, who must clear it and by when.
--  * note: what the Marshal saw (300 letters). Any officer who can edit the violation can write it.
--  * assigned_to / due_on: who must clear it and the date. Only the Class Mayor, the SAILS General Marshal, the SAILS VP Internal
--    and the SAILS President can set or change them, only while the violation is still open, and the name is always read from the officer's
--    profile (it cannot be typed in). The due date cannot be in the past.
--  * evidence photos live in their own table so the violation list stays small. They are add-only: nobody can edit or delete one
--    (they disappear only if the whole violation is deleted). Each shows who added it and when. Photos are left out of the audit trail.
-- Nothing about scanning or approving changes. Safe to run again. UNDO is at the bottom.

alter table public.v2_violations add column if not exists note text check (note is null or char_length(note) <= 300);
alter table public.v2_violations add column if not exists assigned_to uuid;
alter table public.v2_violations add column if not exists assigned_name text;
alter table public.v2_violations add column if not exists due_on date;

create or replace function public.v2__violation_assigner() returns boolean
language sql stable security definer set search_path = '' as $$
  select public.v2_is_president() or coalesce(public.v2_role(), '') in ('mayor', 'general_marshal', 'vp_internal') $$;
revoke execute on function public.v2__violation_assigner() from public, anon, authenticated;

create or replace function public.v2_violation_followup_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nm text; ins boolean := tg_op = 'INSERT';
begin
  if auth.uid() is null then return new; end if;
  if (ins and new.assigned_to is null and new.due_on is null) or (not ins and new.assigned_to is not distinct from old.assigned_to and new.due_on is not distinct from old.due_on) then
    new.assigned_name := case when ins then null else old.assigned_name end;
    return new;
  end if;
  if not public.v2__violation_assigner() then raise exception 'Only the Class Mayor, SAILS General Marshal, SAILS VP Internal or SAILS President sets who must clear a violation and by when'; end if;
  if not ins and old.status in ('resolved', 'rejected') then raise exception 'This violation is already closed'; end if;
  if new.assigned_to is not null then
    select full_name into nm from public.v2_profiles where user_id = new.assigned_to;
    if nm is null then raise exception 'Choose an officer from the list'; end if;
    new.assigned_name := nm;
  else
    new.assigned_name := null;
  end if;
  if new.due_on is not null and (ins or new.due_on is distinct from old.due_on) and new.due_on < (now() at time zone 'Asia/Manila')::date then raise exception 'Choose a due date from today on'; end if;
  return new;
end $$;
drop trigger if exists v2_violation_followup_guard on public.v2_violations;
create trigger v2_violation_followup_guard before insert or update on public.v2_violations for each row execute function public.v2_violation_followup_guard();

create table if not exists public.v2_violation_photos (
  id uuid primary key default gen_random_uuid(),
  violation_id uuid not null references public.v2_violations(id) on delete cascade,
  photo text not null check (photo ~ '^data:image/(jpeg|png|webp);base64,' and length(photo) <= 450000),
  added_by uuid,
  added_by_name text,
  created_at timestamptz not null default now()
);
create index if not exists v2_violation_photos_v on public.v2_violation_photos(violation_id, created_at);
alter table public.v2_violation_photos enable row level security;
drop policy if exists vphotos_read on public.v2_violation_photos;
create policy vphotos_read on public.v2_violation_photos for select to authenticated
  using (exists (select 1 from public.v2_violations v where v.id = violation_id));
drop policy if exists vphotos_add on public.v2_violation_photos;
create policy vphotos_add on public.v2_violation_photos for insert to authenticated
  with check (exists (select 1 from public.v2_violations v where v.id = violation_id)
    and (public.v2_has_role('mayor', 'vice_mayor', 'marshall', 'sails') or coalesce(public.v2_role(), '') in ('general_marshal', 'dept_marshal')));
revoke all on public.v2_violation_photos from public, anon, authenticated;
grant select, insert on public.v2_violation_photos to authenticated;

create or replace function public.v2_vphoto_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.v2_violation_photos where violation_id = new.violation_id) >= 3 then raise exception 'At most 3 evidence photos for one violation'; end if;
  new.added_by := auth.uid();
  new.added_by_name := public.v2__who();
  return new;
end $$;
drop trigger if exists v2_vphoto_guard on public.v2_violation_photos;
create trigger v2_vphoto_guard before insert on public.v2_violation_photos for each row execute function public.v2_vphoto_guard();
drop trigger if exists v2_vphotos_audit on public.v2_violation_photos;
create trigger v2_vphotos_audit after insert on public.v2_violation_photos for each row execute function public.v2_audit_trigger();

-- UNDO (deletes every evidence photo and every note, responsible person and due date):
-- drop table if exists public.v2_violation_photos;
-- drop trigger if exists v2_violation_followup_guard on public.v2_violations;
-- drop function if exists public.v2_violation_followup_guard(), public.v2__violation_assigner(), public.v2_vphoto_guard();
-- alter table public.v2_violations drop column if exists note, drop column if exists assigned_to, drop column if exists assigned_name, drop column if exists due_on;
