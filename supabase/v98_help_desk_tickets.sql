-- v98: Help Desk tickets. APPLIED live 7 Dec 2026.
-- A student opens a ticket (category, subject, description, optional photo). The officers who handle that category answer in a thread,
-- take it or hand it to someone, and close it with a resolution note. Only the student who opened it and the officers who handle its category can see it.
--   access      Access or PIN              handled by: VP Internal, Secretary
--   payments    Payments and receipts      handled by: SAILS Treasurer
--   records     Records and documents      handled by: Secretary
--   discipline  Attendance or discipline   handled by: VP Internal
--   website     Website problem            handled by: Secretary, VP Internal
--   other       Something else             handled by: Secretary, VP Internal
-- The President sees every ticket. Students use their QR token (or their signed-in account), like the other student requests.
-- Statuses: open, in_progress (called "In progress"), waiting (called "Waiting for student"), resolved.
-- UNDO is at the bottom.

create sequence if not exists public.v2_ticket_seq;

create table if not exists public.v2_tickets (
  id uuid primary key default gen_random_uuid(),
  ticket_no text unique,
  member_id uuid not null references public.v2_members(id) on delete cascade,
  requester_name text not null,
  category text not null check (category in ('access', 'payments', 'records', 'discipline', 'website', 'other')),
  subject text not null check (char_length(subject) between 3 and 120),
  body text not null check (char_length(body) between 3 and 1000),
  photo text check (photo is null or (photo ~ '^data:image/(jpeg|png|webp);base64,' and length(photo) <= 450000)),   -- named "photo" so the audit trail skips it
  status text not null default 'open' check (status in ('open', 'in_progress', 'waiting', 'resolved')),
  assigned_to uuid,
  assigned_name text,
  resolution_note text check (resolution_note is null or char_length(resolution_note) <= 500),
  last_reply_by text not null default 'student' check (last_reply_by in ('student', 'staff')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  resolved_at timestamptz
);
create index if not exists v2_tickets_member on public.v2_tickets(member_id, created_at desc);
create index if not exists v2_tickets_queue on public.v2_tickets(status, category, updated_at);

create table if not exists public.v2_ticket_messages (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.v2_tickets(id) on delete cascade,
  author text not null check (author in ('student', 'staff')),
  author_name text,
  body text not null default '' check (char_length(body) <= 1000),
  photo text check (photo is null or (photo ~ '^data:image/(jpeg|png|webp);base64,' and length(photo) <= 450000)),
  created_at timestamptz not null default now(),
  check (char_length(btrim(body)) > 0 or photo is not null)
);
create index if not exists v2_ticket_messages_ticket on public.v2_ticket_messages(ticket_id, created_at);

-- which officer roles handle which category (pure function, no data)
create or replace function public.v2_ticket_roles(p_cat text) returns text[]
language sql immutable set search_path = '' as $$
  select case p_cat
    when 'access' then array['vp_internal', 'secretary']
    when 'payments' then array['treasurer']
    when 'records' then array['secretary']
    when 'discipline' then array['vp_internal']
    else array['secretary', 'vp_internal'] end $$;

create or replace function public.v2__ticket_staff(p_cat text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.v2_is_president() or coalesce(public.v2_role(), '') = any (public.v2_ticket_roles(p_cat)) $$;
revoke execute on function public.v2__ticket_staff(text) from public, anon, authenticated;

alter table public.v2_tickets enable row level security;
alter table public.v2_ticket_messages enable row level security;
drop policy if exists tickets_staff_read on public.v2_tickets;
create policy tickets_staff_read on public.v2_tickets for select to authenticated
  using (public.v2_is_president() or coalesce(public.v2_role(), '') = any (public.v2_ticket_roles(category)));
drop policy if exists ticket_msgs_staff_read on public.v2_ticket_messages;
create policy ticket_msgs_staff_read on public.v2_ticket_messages for select to authenticated
  using (exists (select 1 from public.v2_tickets t where t.id = ticket_id and (public.v2_is_president() or coalesce(public.v2_role(), '') = any (public.v2_ticket_roles(t.category)))));
revoke all on public.v2_tickets, public.v2_ticket_messages from public, anon, authenticated;
grant select on public.v2_tickets, public.v2_ticket_messages to authenticated;   -- all changes go through the functions below

drop trigger if exists v2_tickets_audit on public.v2_tickets;
create trigger v2_tickets_audit after insert or update or delete on public.v2_tickets for each row execute function public.v2_audit_trigger();

-- messages are never edited or deleted (they go only when the whole ticket goes)
create or replace function public.v2_ticket_msg_lock() returns trigger language plpgsql set search_path = '' as $$
begin if tg_op = 'UPDATE' or pg_trigger_depth() = 1 then raise exception 'Ticket messages cannot be changed or deleted'; end if; return old; end $$;   -- depth 1 = a direct change; a ticket delete reaches here at depth 2
drop trigger if exists v2_ticket_msg_lock on public.v2_ticket_messages;
create trigger v2_ticket_msg_lock before update or delete on public.v2_ticket_messages for each row execute function public.v2_ticket_msg_lock();

-- ---------- student side ----------
create or replace function public.v2_ticket_open(p_category text, p_subject text, p_body text, p_image text default null, p_token text default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare mid uuid := public.v2__req_member(p_token); nm text; tid uuid; sub text := btrim(coalesce(p_subject, '')); bod text := btrim(coalesce(p_body, ''));
begin
  if mid is null then raise exception 'Sign in as a student to open a ticket'; end if;
  if p_category not in ('access', 'payments', 'records', 'discipline', 'website', 'other') then raise exception 'Choose what the ticket is about'; end if;
  if char_length(sub) < 3 then raise exception 'Give the ticket a short subject'; end if;
  if char_length(bod) < 3 then raise exception 'Describe the problem'; end if;
  if p_image is not null and (p_image !~ '^data:image/(jpeg|png|webp);base64,' or length(p_image) > 450000) then raise exception 'The photo must be a JPEG, PNG or WebP picture that is not too large'; end if;
  if (select count(*) from public.v2_tickets where member_id = mid and status <> 'resolved') >= 5 then raise exception 'You already have 5 open tickets. Wait for an answer first.'; end if;
  if (select count(*) from public.v2_tickets where member_id = mid and created_at > now() - interval '1 day') >= 3 then raise exception 'You opened 3 tickets today. Please try again tomorrow.'; end if;
  select full_name into nm from public.v2_members where id = mid;
  insert into public.v2_tickets (ticket_no, member_id, requester_name, category, subject, body, photo)
    values ('HD-' || to_char(now() at time zone 'Asia/Manila', 'YYYY') || '-' || lpad(nextval('public.v2_ticket_seq')::text, 3, '0'), mid, coalesce(nm, ''), p_category, left(sub, 120), left(bod, 1000), p_image)
    returning id into tid;
  return tid;
end $$;

create or replace function public.v2_my_tickets(p_token text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare mid uuid;
begin
  begin mid := public.v2__req_member(p_token); exception when others then return '[]'::jsonb; end;
  if mid is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'ticket_no', t.ticket_no, 'category', t.category, 'subject', t.subject, 'status', t.status, 'assigned_name', t.assigned_name,
      'last_reply_by', t.last_reply_by, 'created_at', t.created_at, 'updated_at', t.updated_at, 'resolved_at', t.resolved_at) order by t.created_at desc)
    from (select * from public.v2_tickets where member_id = mid order by created_at desc limit 30) t), '[]'::jsonb);
end $$;

create or replace function public.v2_ticket_thread(p_id uuid, p_token text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare mid uuid := public.v2__req_member(p_token); t public.v2_tickets;
begin
  select * into t from public.v2_tickets where id = p_id and member_id = mid;
  if t.id is null then raise exception 'Ticket not found'; end if;
  return jsonb_build_object('ticket', jsonb_build_object('id', t.id, 'ticket_no', t.ticket_no, 'category', t.category, 'subject', t.subject, 'body', t.body, 'photo', t.photo, 'status', t.status,
      'assigned_name', t.assigned_name, 'resolution_note', t.resolution_note, 'created_at', t.created_at, 'resolved_at', t.resolved_at),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'author', m.author, 'author_name', m.author_name, 'body', m.body, 'photo', m.photo, 'created_at', m.created_at) order by m.created_at, m.id)
      from public.v2_ticket_messages m where m.ticket_id = t.id), '[]'::jsonb));
end $$;

create or replace function public.v2_ticket_reply(p_id uuid, p_body text, p_image text default null, p_token text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare mid uuid := public.v2__req_member(p_token); t public.v2_tickets; bod text := btrim(coalesce(p_body, '')); nm text;
begin
  select * into t from public.v2_tickets where id = p_id and member_id = mid for update;
  if t.id is null then raise exception 'Ticket not found'; end if;
  if char_length(bod) = 0 and p_image is null then raise exception 'Write your reply'; end if;
  if char_length(bod) > 1000 then raise exception 'That reply is too long (1000 letters at most)'; end if;
  if p_image is not null and (p_image !~ '^data:image/(jpeg|png|webp);base64,' or length(p_image) > 450000) then raise exception 'The photo must be a JPEG, PNG or WebP picture that is not too large'; end if;
  if t.status = 'resolved' and t.resolved_at < now() - interval '14 days' then raise exception 'This ticket was closed more than 14 days ago. Please open a new ticket.'; end if;
  if (select count(*) from public.v2_ticket_messages where ticket_id = t.id) >= 60 then raise exception 'This ticket has too many messages. Please open a new ticket.'; end if;
  select full_name into nm from public.v2_members where id = mid;
  insert into public.v2_ticket_messages (ticket_id, author, author_name, body, photo) values (t.id, 'student', nm, left(bod, 1000), p_image);
  update public.v2_tickets set status = case when status in ('waiting', 'resolved') then 'open' else status end, resolved_at = null, last_reply_by = 'student', updated_at = now() where id = t.id;
end $$;

-- ---------- officer side ----------
create or replace function public.v2_ticket_staff_reply(p_id uuid, p_body text, p_status text default null, p_image text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare t public.v2_tickets; bod text := btrim(coalesce(p_body, '')); who text := public.v2__who();
begin
  select * into t from public.v2_tickets where id = p_id for update;
  if t.id is null or not public.v2__ticket_staff(t.category) then raise exception 'Ticket not found'; end if;
  if p_status is not null and p_status not in ('in_progress', 'waiting') then raise exception 'Choose In progress or Waiting for student (use Resolve to close it)'; end if;
  if t.status = 'resolved' and p_status is null then raise exception 'This ticket is resolved. Choose In progress or Waiting for student to reopen it.'; end if;
  if char_length(bod) = 0 and p_image is null then raise exception 'Write your reply'; end if;
  if char_length(bod) > 1000 then raise exception 'That reply is too long (1000 letters at most)'; end if;
  if p_image is not null and (p_image !~ '^data:image/(jpeg|png|webp);base64,' or length(p_image) > 450000) then raise exception 'The photo must be a JPEG, PNG or WebP picture that is not too large'; end if;
  insert into public.v2_ticket_messages (ticket_id, author, author_name, body, photo) values (t.id, 'staff', who, left(bod, 1000), p_image);
  update public.v2_tickets set status = coalesce(p_status, case when status = 'open' then 'in_progress' else status end),
    assigned_to = coalesce(assigned_to, auth.uid()), assigned_name = coalesce(assigned_name, who),
    resolved_at = null, last_reply_by = 'staff', updated_at = now() where id = t.id;
end $$;

create or replace function public.v2_ticket_assign(p_id uuid, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare t public.v2_tickets; pr public.v2_profiles;
begin
  select * into t from public.v2_tickets where id = p_id for update;
  if t.id is null or not public.v2__ticket_staff(t.category) then raise exception 'Ticket not found'; end if;
  select * into pr from public.v2_profiles where user_id = p_user;
  if pr.user_id is null then raise exception 'Choose an officer'; end if;
  if not (coalesce(pr.role, '') = any (public.v2_ticket_roles(t.category)) or pr.role = 'sails_president') then
    raise exception 'That officer does not handle this kind of ticket';
  end if;
  update public.v2_tickets set assigned_to = pr.user_id, assigned_name = pr.full_name, status = case when status = 'open' then 'in_progress' else status end, updated_at = now() where id = t.id;
end $$;

create or replace function public.v2_ticket_resolve(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare t public.v2_tickets; n text := btrim(coalesce(p_note, '')); who text := public.v2__who();
begin
  select * into t from public.v2_tickets where id = p_id for update;
  if t.id is null or not public.v2__ticket_staff(t.category) then raise exception 'Ticket not found'; end if;
  if t.status = 'resolved' then raise exception 'This ticket is already resolved'; end if;
  if char_length(n) < 3 then raise exception 'Write what was done to solve it'; end if;
  if char_length(n) > 500 then raise exception 'The note is too long (500 letters at most)'; end if;
  insert into public.v2_ticket_messages (ticket_id, author, author_name, body) values (t.id, 'staff', who, 'Resolved: ' || n);
  update public.v2_tickets set status = 'resolved', resolution_note = n, resolved_at = now(), last_reply_by = 'staff', assigned_to = coalesce(assigned_to, auth.uid()), assigned_name = coalesce(assigned_name, who), updated_at = now() where id = t.id;
end $$;

-- who may call what
revoke execute on function public.v2_ticket_open(text, text, text, text, text), public.v2_my_tickets(text), public.v2_ticket_thread(uuid, text), public.v2_ticket_reply(uuid, text, text, text) from public;
grant execute on function public.v2_ticket_open(text, text, text, text, text), public.v2_my_tickets(text), public.v2_ticket_thread(uuid, text), public.v2_ticket_reply(uuid, text, text, text) to anon, authenticated;
revoke execute on function public.v2_ticket_staff_reply(uuid, text, text, text), public.v2_ticket_assign(uuid, uuid), public.v2_ticket_resolve(uuid, text) from public, anon;
grant execute on function public.v2_ticket_staff_reply(uuid, text, text, text), public.v2_ticket_assign(uuid, uuid), public.v2_ticket_resolve(uuid, text) to authenticated;

-- UNDO (this deletes every ticket and message):
-- drop function if exists public.v2_ticket_resolve(uuid, text), public.v2_ticket_assign(uuid, uuid), public.v2_ticket_staff_reply(uuid, text, text, text),
--   public.v2_ticket_reply(uuid, text, text, text), public.v2_ticket_thread(uuid, text), public.v2_my_tickets(text), public.v2_ticket_open(text, text, text, text, text),
--   public.v2__ticket_staff(text), public.v2_ticket_roles(text), public.v2_ticket_msg_lock();
-- drop table if exists public.v2_ticket_messages, public.v2_tickets;
-- drop sequence if exists public.v2_ticket_seq;
