-- v127: records retention for former students (Philippine Data Privacy Act, RA 10173).
-- Trial: PASSED (rolled back, all checks) on 31 Dec 2026. NOT APPLIED YET (needs the owner's "Approve v127").
-- Owner (30 Dec 2026): keep a student's records 2 years after they leave, then review. The President is reminded 6 and 3 months before to print hard copies of ALL records
-- (financial statements, students' statements of account, other records) and document it. Nothing is deleted automatically: the President approves each batch.
-- Covers student details and the photos a student sent (ticket photos, excuse images). Money, receipts and violation evidence are NOT removed here.
--  1. v2_members: left_on (set when status becomes inactive) and anonymized_at.
--  2. capability retention.manage (the real SAILS President only).
--  3. v2_retention_log: printed / anonymized / reminder entries (President can read; written only by the functions below).
--  4. v2_retention_overview(): who is due and who is coming up in the next 6 months, plus the log.
--  5. v2_retention_log_printed(documents, note): documents that hard copies were printed.
--  5b. v2_ticket_msg_lock(): one narrow exception so the photo of a ticket message can be blanked by the retention approval (nothing else about a message can change).
--  6. v2_retention_anonymize(members, note): President-approved batch. Needs a "printed" entry from the last 12 months and members that are inactive and past 24 months.
--     Replaces the name and student number, removes PIN, login history, push devices, sign-in account, access record, record requests, and photos the student sent.
--  7. v2_retention_remind() + cron job alpha28-retention-remind (daily 08:00 Manila): reminds the President at 6 months and 3 months before the first review date.
alter table public.v2_members add column left_on date, add column anonymized_at timestamptz;
update public.v2_members set left_on = (updated_at at time zone 'Asia/Manila')::date where status = 'inactive' and left_on is null;

create function public.v2_member_left_on() returns trigger language plpgsql set search_path = '' as $f$
begin
  if new.status = 'inactive' then
    if new.left_on is null then new.left_on := (now() at time zone 'Asia/Manila')::date; end if;
  else
    new.left_on := null;
  end if;
  return new;
end $f$;
create trigger v2_member_left_on_t before insert or update of status on public.v2_members for each row execute function public.v2_member_left_on();

insert into public.v2_capabilities(code, module, label, note)
  select 'retention.manage', module, 'See and approve the records retention review', 'sails_president (the real SAILS President only)' from public.v2_capabilities where code = 'settings.write';
insert into public.v2_role_capabilities(role, capability) values ('sails_president', 'retention.manage');

create table public.v2_retention_log (
  id uuid primary key default gen_random_uuid(),
  at timestamptz not null default now(),
  kind text not null check (kind in ('printed', 'anonymized', 'reminder')),
  by_name text, documents text[], member_count int, member_ids uuid[], stage int, note text
);
alter table public.v2_retention_log enable row level security;
revoke all on public.v2_retention_log from anon, authenticated;
grant select on public.v2_retention_log to authenticated;
create policy retlog_read on public.v2_retention_log for select to authenticated using (public.v2_can('retention.manage'));

create function public.v2__retention_months() returns int language sql stable security definer set search_path = '' as
$f$ select coalesce(nullif(public.v2__setting('retention_months'), '')::int, 24) $f$;
revoke execute on function public.v2__retention_months() from public, anon, authenticated;

create function public.v2_retention_overview() returns jsonb language plpgsql stable security definer set search_path = '' as $f$
declare m int := public.v2__retention_months(); today date := (now() at time zone 'Asia/Manila')::date; d jsonb; u jsonb; l jsonb;
begin
  if not public.v2_can('retention.manage') then raise exception 'Only the SAILS President can see the records retention review'; end if;
  select coalesce(jsonb_agg(x order by x.review_on, x.name), '[]') into d from (
    select mm.id, mm.full_name as name, mm.student_no, un.name as class, mm.left_on, (mm.left_on + make_interval(months => m))::date as review_on
    from public.v2_members mm left join public.v2_units un on un.id = mm.unit_id
    where mm.status = 'inactive' and mm.anonymized_at is null and mm.left_on is not null and mm.left_on + make_interval(months => m) <= today) x;
  select coalesce(jsonb_agg(x order by x.review_on, x.name), '[]') into u from (
    select mm.id, mm.full_name as name, mm.student_no, un.name as class, mm.left_on, (mm.left_on + make_interval(months => m))::date as review_on
    from public.v2_members mm left join public.v2_units un on un.id = mm.unit_id
    where mm.status = 'inactive' and mm.anonymized_at is null and mm.left_on is not null
      and mm.left_on + make_interval(months => m) > today and mm.left_on + make_interval(months => m) <= today + interval '6 months') x;
  select coalesce(jsonb_agg(to_jsonb(g) order by g.at desc), '[]') into l from (select id, at, kind, by_name, documents, member_count, stage, note from public.v2_retention_log order by at desc limit 30) g;
  return jsonb_build_object('months', m, 'today', today, 'due', d, 'upcoming', u, 'log', l,
    'last_printed', (select max(at) from public.v2_retention_log where kind = 'printed'));
end $f$;
revoke execute on function public.v2_retention_overview() from public, anon;
grant execute on function public.v2_retention_overview() to authenticated;

create function public.v2_retention_log_printed(p_documents text[], p_note text default null) returns void language plpgsql security definer set search_path = '' as $f$
declare nm text := public.v2__who();
begin
  if not public.v2_can('retention.manage') then raise exception 'Only the SAILS President can log printed records'; end if;
  if p_documents is null or cardinality(p_documents) = 0 then raise exception 'Tick what was printed'; end if;
  insert into public.v2_retention_log(kind, by_name, documents, note) values ('printed', nm, p_documents, nullif(btrim(coalesce(p_note, '')), ''));
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id) values (auth.uid(), nm, 'RETENTION_PRINTED', 'v2_retention_log', array_to_string(p_documents, ','));
end $f$;
revoke execute on function public.v2_retention_log_printed(text[], text) from public, anon;
grant execute on function public.v2_retention_log_printed(text[], text) to authenticated;

-- Ticket messages are locked by v2_ticket_msg_lock (no update, no direct delete). Retention must be able to blank the PHOTO of a former student's message and nothing else.
-- The lock now allows one narrow case: the real President, inside v2_retention_anonymize (which sets app.retention for that transaction), changing photo to null with every other column unchanged.
create or replace function public.v2_ticket_msg_lock() returns trigger language plpgsql set search_path = '' as $f$
begin
  if tg_op = 'UPDATE' and coalesce(current_setting('app.retention', true), '') = '1' and public.v2_can('retention.manage')
     and new.photo is null and (to_jsonb(new) - 'photo') = (to_jsonb(old) - 'photo') then
    return new;
  end if;
  if tg_op = 'UPDATE' or pg_trigger_depth() = 1 then raise exception 'Ticket messages cannot be changed or deleted'; end if;
  return old;
end $f$;

create function public.v2_retention_anonymize(p_members uuid[], p_note text) returns int language plpgsql security definer set search_path = '' as $f$
declare nm text := public.v2__who(); m int := public.v2__retention_months(); today date := (now() at time zone 'Asia/Manila')::date; n int; bad int; acct_ids uuid[];
begin
  if not public.v2_can('retention.manage') then raise exception 'Only the SAILS President can approve removing records'; end if;
  if p_members is null or cardinality(p_members) = 0 then raise exception 'Choose the students'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'Add a note about this approval'; end if;
  if not exists (select 1 from public.v2_retention_log where kind = 'printed' and at > now() - interval '12 months') then
    raise exception 'Log the printed hard copies first (Records retention > Hard copies). Nothing is removed before that';
  end if;
  select count(*) into bad from unnest(p_members) x(id) where not exists (
    select 1 from public.v2_members mm where mm.id = x.id and mm.status = 'inactive' and mm.anonymized_at is null and mm.left_on is not null and mm.left_on + make_interval(months => m) <= today);
  if bad > 0 then raise exception '% of the chosen students are not due for review yet', bad; end if;
  select array_agg(user_id) into acct_ids from public.v2_member_accounts where member_id = any(p_members);
  perform set_config('app.retention', '1', true);
  update public.v2_ticket_messages set photo = null where ticket_id in (select id from public.v2_tickets where member_id = any(p_members));
  perform set_config('app.retention', '', true);
  update public.v2_tickets set photo = null where member_id = any(p_members);
  update public.v2_violations set excuse_image = null where member_id = any(p_members);
  delete from public.v2_member_pins where member_id = any(p_members);
  delete from public.v2_login_log where member_id = any(p_members);
  delete from public.v2_push_subs where member_id = any(p_members);
  delete from public.v2_access where member_id = any(p_members);
  delete from public.v2_record_requests where member_id = any(p_members);
  delete from public.v2_member_accounts where member_id = any(p_members);
  if acct_ids is not null then delete from auth.users where id = any(acct_ids); end if;
  update public.v2_members set full_name = 'Former student ' || substr(id::text, 1, 4), student_no = 'ANON-' || substr(id::text, 1, 8), section = null,
    token_revoked = true, token_version = token_version + 1, anonymized_at = now() where id = any(p_members);
  get diagnostics n = row_count;
  insert into public.v2_retention_log(kind, by_name, member_count, member_ids, note) values ('anonymized', nm, n, p_members, btrim(p_note));
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id) values (auth.uid(), nm, 'RETENTION_ANONYMIZED', 'v2_members', n::text || ' students');
  return n;
end $f$;
revoke execute on function public.v2_retention_anonymize(uuid[], text) from public, anon;
grant execute on function public.v2_retention_anonymize(uuid[], text) to authenticated;

create function public.v2_retention_remind() returns void language plpgsql security definer set search_path = '' as $f$
declare m int := public.v2__retention_months(); today date := (now() at time zone 'Asia/Manila')::date; stg int; c int; first_on date; u record;
begin
  select count(*), min((left_on + make_interval(months => m))::date) into c, first_on from public.v2_members
    where status = 'inactive' and anonymized_at is null and left_on is not null and left_on + make_interval(months => m) <= today + interval '6 months';
  if c = 0 then return; end if;
  stg := case when first_on <= today + interval '3 months' then 3 else 6 end;
  if exists (select 1 from public.v2_retention_log where kind = 'reminder' and stage = stg and at > now() - interval '60 days') then return; end if;
  for u in select user_id from public.v2_profiles where role = 'sails_president' and suspended_at is null loop
    perform public.v2__directive_push(u.user_id, 'Records retention: print the hard copies',
      c || ' former student' || case when c = 1 then ' reaches' else 's reach' end || ' the ' || (m / 12) || '-year review by ' || to_char(first_on, 'Mon DD, YYYY') || '. Print the financial statements, students'' statements of account and other records, then log it in System > Records retention.');
  end loop;
  insert into public.v2_retention_log(kind, stage, member_count, note) values ('reminder', stg, c, 'Reminder ' || stg || ' months before review');
end $f$;
revoke execute on function public.v2_retention_remind() from public, anon, authenticated;
select cron.schedule('alpha28-retention-remind', '0 0 * * *', 'select public.v2_retention_remind()');

-- Undo: select cron.unschedule('alpha28-retention-remind'); drop function public.v2_retention_remind(); drop function public.v2_retention_anonymize(uuid[], text);
--       drop function public.v2_retention_log_printed(text[], text); drop function public.v2_retention_overview(); drop function public.v2__retention_months();
--       drop table public.v2_retention_log; delete from public.v2_role_capabilities where capability = 'retention.manage'; delete from public.v2_capabilities where code = 'retention.manage';
--       drop trigger v2_member_left_on_t on public.v2_members; drop function public.v2_member_left_on(); alter table public.v2_members drop column left_on, drop column anonymized_at;
--       create or replace function public.v2_ticket_msg_lock() returns trigger language plpgsql set search_path = '' as $f$ begin if tg_op = 'UPDATE' or pg_trigger_depth() = 1 then raise exception 'Ticket messages cannot be changed or deleted'; end if; return old; end $f$;
