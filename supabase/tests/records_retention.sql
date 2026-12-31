-- Rolled-back test for v127 (records retention). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception; nothing is saved.
-- Uses a fake former student, fake accounts and temp users only. Real students are never touched.
begin;
create temp table tres(n serial, step text, result text);
create temp table cast_(label text, id uuid);
create temp table snap0 as select (select count(*) from public.v2_members) members, (select count(*) from public.v2_role_capabilities) role_rows, (select count(*) from public.v2_capabilities) caps, (select count(*) from public.v2_members where status='inactive') inactive_real, (select string_agg(id::text||':'||full_name, ',' order by id) from public.v2_members) names;
-- v127: records retention for former students (Philippine Data Privacy Act, RA 10173).
-- NOT APPLIED YET (needs the owner's "Approve v127").
-- Owner (30 Dec 2026): keep a student's records 2 years after they leave, then review. The President is reminded 6 and 3 months before to print hard copies of ALL records
-- (financial statements, students' statements of account, other records) and document it. Nothing is deleted automatically: the President approves each batch.
-- Covers student details and the photos a student sent (ticket photos, excuse images). Money, receipts and violation evidence are NOT removed here.
--  1. v2_members: left_on (set when status becomes inactive) and anonymized_at.
--  2. capability retention.manage (the real SAILS President only).
--  3. v2_retention_log: printed / anonymized / reminder entries (President can read; written only by the functions below).
--  4. v2_retention_overview(): who is due and who is coming up in the next 6 months, plus the log.
--  5. v2_retention_log_printed(documents, note): documents that hard copies were printed.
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

-- ===== setup after v127 =====
create function pg_temp.val_as(p_uid uuid, p_sql text) returns text language plpgsql as $f$
declare v text;
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  execute p_sql into v;
  raise exception 'VAL:%', coalesce(v, '<null>');
exception when others then
  if sqlerrm like 'VAL:%' then return substr(sqlerrm, 5); end if;
  return 'blocked: ' || left(sqlerrm, 110);
end $f$;
create function pg_temp.note(s text, r text) returns void language sql as $f$ insert into tres(step, result) values (s, r) $f$;

do $s$
declare pres uuid := gen_random_uuid(); may uuid := gen_random_uuid(); tre uuid := gen_random_uuid(); mu uuid := gen_random_uuid();
  un uuid; a uuid; b uuid; c uuid; d uuid; t uuid; tk uuid;
begin
  perform set_config('request.jwt.claim.sub', '', true);
  insert into auth.users(id, email) values (pres, 'zz-test-pres@invalid.example'), (may, 'zz-test-may@invalid.example'), (tre, 'zz-test-tre@invalid.example'), (mu, 'zz-test-student@invalid.example');
  insert into public.v2_profiles(user_id, email, full_name, role) values (pres, 'zz-test-pres@invalid.example', 'ZZ Test President', 'pending'), (may, 'zz-test-may@invalid.example', 'ZZ Test Mayor', 'pending'), (tre, 'zz-test-tre@invalid.example', 'ZZ Test Treasurer', 'pending') on conflict (user_id) do nothing;
  update public.v2_profiles set role = 'sails_president' where user_id = pres;
  update public.v2_profiles set role = 'mayor' where user_id = may;
  update public.v2_profiles set role = 'treasurer' where user_id = tre;
  insert into cast_ values ('pres', pres), ('mayor', may), ('treasurer', tre), ('studentuser', mu);
  -- keep real presidents out of the reminder test (nothing is sent to them even though it rolls back)
  update public.v2_profiles set suspended_at = now() where role = 'sails_president' and user_id <> pres;
  select id into un from public.v2_units limit 1;
  insert into public.v2_members(unit_id, full_name, student_no, status) values (un, 'ZZ Former A (due)', 'ZZ-A', 'inactive') returning id into a;
  insert into public.v2_members(unit_id, full_name, student_no, status) values (un, 'ZZ Former B (left recently)', 'ZZ-B', 'inactive') returning id into b;
  insert into public.v2_members(unit_id, full_name, student_no, status) values (un, 'ZZ Former C (soon)', 'ZZ-C', 'inactive') returning id into c;
  insert into public.v2_members(unit_id, full_name, student_no, status) values (un, 'ZZ Active D', 'ZZ-D', 'active') returning id into d;
  update public.v2_members set left_on = (current_date - interval '30 months')::date where id = a;
  update public.v2_members set left_on = (current_date - interval '10 months')::date where id = b;
  update public.v2_members set left_on = (current_date - interval '20 months')::date where id = c;
  insert into cast_ values ('A', a), ('B', b), ('C', c), ('D', d);
  -- A's data (and a copy on B so we can see B is not touched)
  insert into public.v2_member_pins(member_id, pin_hash) values (a, 'x'), (b, 'x');
  insert into public.v2_member_accounts(member_id, user_id) values (a, mu);
  insert into public.v2_tickets(member_id, requester_name, category, subject, body, photo) values (a, 'ZZ A', 'other', 'zzz', 'zzz', 'data:image/png;base64,AAAA') returning id into t;
  insert into public.v2_tickets(member_id, requester_name, category, subject, body, photo) values (b, 'ZZ B', 'other', 'zzz', 'zzz', 'data:image/png;base64,BBBB');
  insert into public.v2_ticket_messages(ticket_id, author, body, photo) values (t, 'student', 'zzz', 'data:image/png;base64,CCCC');
  insert into public.v2_violations(member_id, unit_id, excuse_image) values (a, un, 'data:image/png;base64,DDDD'), (b, un, 'data:image/png;base64,EEEE');
  insert into public.v2_login_log(member_id, event) values (a, 'login'), (b, 'login');
  insert into public.v2_push_subs(member_id, endpoint, p256dh, auth) values (a, 'https://zz-a.example', 'k', 'k'), (b, 'https://zz-b.example', 'k', 'k');
  insert into public.v2_access(member_id) values (a), (b);
  insert into public.v2_record_requests(member_id, requester_name, title) values (a, 'ZZ A', 'zzz'), (b, 'ZZ B', 'zzz');
end $s$;

-- ===== tests =====
select pg_temp.note('01 pre-existing inactive members got left_on (live backfill)', (select count(*) filter (where left_on is not null)::text || ' of ' || count(*)::text from public.v2_members where status = 'inactive' and student_no not like 'ZZ-%'));
do $x$ declare v date; begin update public.v2_members set status='inactive' where student_no='ZZ-D' returning left_on into v; insert into tres(step,result) values ('02 trigger: set D inactive -> left_on today', (v = (now() at time zone 'Asia/Manila')::date)::text);
 update public.v2_members set status='active' where student_no='ZZ-D' returning left_on into v; insert into tres(step,result) values ('03 trigger: set D active again -> left_on cleared', (v is null)::text); end $x$;
select pg_temp.note('04 capability rows for retention.manage', (select string_agg(role, ',') from public.v2_role_capabilities where capability = 'retention.manage'));
select pg_temp.note('05 overview as President: due names', pg_temp.val_as((select id from cast_ where label='pres'), $q$select string_agg(x->>'name', ',') from jsonb_array_elements(public.v2_retention_overview()->'due') x where x->>'name' like 'ZZ%'$q$));
select pg_temp.note('06 overview as President: upcoming names (ZZ only)', pg_temp.val_as((select id from cast_ where label='pres'), $q$select string_agg(x->>'name', ',') from jsonb_array_elements(public.v2_retention_overview()->'upcoming') x where x->>'name' like 'ZZ%'$q$));
select pg_temp.note('07 overview as Class Mayor', pg_temp.val_as((select id from cast_ where label='mayor'), $q$select public.v2_retention_overview()::text$q$));
select pg_temp.note('08 overview as SAILS Treasurer', pg_temp.val_as((select id from cast_ where label='treasurer'), $q$select public.v2_retention_overview()::text$q$));
select pg_temp.note('09 anonymize before printing logged (President)', pg_temp.val_as((select id from cast_ where label='pres'), format($q$select public.v2_retention_anonymize(array[%L]::uuid[], 'zz batch')$q$, (select id from cast_ where label='A'))));
select pg_temp.note('10 log printed as Class Mayor', pg_temp.val_as((select id from cast_ where label='mayor'), $q$select 'ok' from (select public.v2_retention_log_printed(array['Financial statements'], 'zz')) z$q$));
select pg_temp.note('11 log printed with nothing ticked (President)', pg_temp.val_as((select id from cast_ where label='pres'), $q$select 'ok' from (select public.v2_retention_log_printed(array[]::text[], 'zz')) z$q$));
create function pg_temp.pres_do(p_sql text) returns text language sql as $f$ select pg_temp.val_as((select id from cast_ where label='pres'), p_sql) $f$;
select pg_temp.note('12 log printed (President)', (select case when r like 'blocked%' then r else 'allowed (rolled back)' end from (select pg_temp.pres_do($q$select 'ok' from (select public.v2_retention_log_printed(array['Financial statements','Students statements of account','Student records'], 'zz test')) z$q$) r) z));
-- val_as rolls its work back, so write the log row once for real inside the test (as the function would)
insert into public.v2_retention_log(kind, by_name, documents, note) values ('printed', 'ZZ Test President', array['Financial statements','Students statements of account'], 'zz test');
select pg_temp.note('13 printed log visible to President', pg_temp.pres_do($q$select count(*)::text from public.v2_retention_log where kind = 'printed'$q$));
select pg_temp.note('14 retention log visible to Class Mayor (should be 0 rows)', pg_temp.val_as((select id from cast_ where label='mayor'), $q$select count(*)::text from public.v2_retention_log$q$));
select pg_temp.note('15 write to log directly as President', pg_temp.val_as((select id from cast_ where label='pres'), $q$insert into public.v2_retention_log(kind) values ('printed')$q$));
select pg_temp.note('16 anonymize as Class Mayor', pg_temp.val_as((select id from cast_ where label='mayor'), format($q$select public.v2_retention_anonymize(array[%L]::uuid[], 'zz batch')::text$q$, (select id from cast_ where label='A'))));
select pg_temp.note('17 anonymize C (not due yet)', pg_temp.pres_do(format($q$select public.v2_retention_anonymize(array[%L]::uuid[], 'zz batch')::text$q$, (select id from cast_ where label='C'))));
select pg_temp.note('18 anonymize B (left 10 months ago)', pg_temp.pres_do(format($q$select public.v2_retention_anonymize(array[%L]::uuid[], 'zz batch')::text$q$, (select id from cast_ where label='B'))));
select pg_temp.note('19 anonymize D (active student)', pg_temp.pres_do(format($q$select public.v2_retention_anonymize(array[%L]::uuid[], 'zz batch')::text$q$, (select id from cast_ where label='D'))));
select pg_temp.note('20 anonymize A + C together (C not due: whole batch refused)', pg_temp.pres_do(format($q$select public.v2_retention_anonymize(array[%L,%L]::uuid[], 'zz batch')::text$q$, (select id from cast_ where label='A'), (select id from cast_ where label='C'))));
select pg_temp.note('21 anonymize A without a note', pg_temp.pres_do(format($q$select public.v2_retention_anonymize(array[%L]::uuid[], '')::text$q$, (select id from cast_ where label='A'))));
select pg_temp.note('22 B/C/D untouched after refusals', (select string_agg(full_name || '=' || coalesce(anonymized_at::text, 'kept'), '; ' order by student_no) from public.v2_members where student_no in ('ZZ-B','ZZ-C','ZZ-D')));
-- the real approval: run inside the test (not through val_as) so we can inspect the result afterwards
do $x$ declare pres uuid := (select id from cast_ where label='pres'); may uuid := (select id from cast_ where label='mayor'); r text; begin
  -- the flag alone, as the Class Mayor: still refused
  begin perform set_config('request.jwt.claim.sub', may::text, true); perform set_config('request.jwt.claims', json_build_object('sub', may, 'role', 'authenticated')::text, true); perform set_config('app.retention', '1', true);
    update public.v2_ticket_messages set photo = null where ticket_id in (select id from public.v2_tickets where requester_name = 'ZZ A'); r := 'NOT BLOCKED';
  exception when others then r := 'blocked: ' || left(sqlerrm, 70); end;
  insert into tres(step, result) values ('22a flag + Class Mayor edits a ticket message photo', r);
  -- the flag as President but changing the text, not just the photo: refused
  begin perform set_config('request.jwt.claim.sub', pres::text, true); perform set_config('request.jwt.claims', json_build_object('sub', pres, 'role', 'authenticated')::text, true); perform set_config('app.retention', '1', true);
    update public.v2_ticket_messages set photo = null, body = 'changed' where ticket_id in (select id from public.v2_tickets where requester_name = 'ZZ A'); r := 'NOT BLOCKED';
  exception when others then r := 'blocked: ' || left(sqlerrm, 70); end;
  insert into tres(step, result) values ('22b flag + President changes the message text', r);
  -- no flag, President blanks the photo directly: refused
  begin perform set_config('app.retention', '', true);
    update public.v2_ticket_messages set photo = null where ticket_id in (select id from public.v2_tickets where requester_name = 'ZZ A'); r := 'NOT BLOCKED';
  exception when others then r := 'blocked: ' || left(sqlerrm, 70); end;
  insert into tres(step, result) values ('22c President edits a message photo outside the approval', r);
  perform set_config('app.retention', '', true); perform set_config('request.jwt.claim.sub', '', true); perform set_config('request.jwt.claims', '', true);
end $x$;
do $s$
declare pres uuid := (select id from cast_ where label='pres'); a uuid := (select id from cast_ where label='A'); n int;
begin
  perform set_config('request.jwt.claim.sub', pres::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', pres, 'role', 'authenticated')::text, true);
  select public.v2_retention_anonymize(array[a], 'zz approved batch') into n;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  insert into tres(step, result) values ('23 anonymize A as President (batch of 1) returned', n::text);
exception when others then
  perform set_config('request.jwt.claim.sub', '', true);
  insert into tres(step, result) values ('23 anonymize A as President FAILED', left(sqlerrm, 200));
end $s$;
select pg_temp.note('24 A renamed / anonymized', (select full_name || ' | ' || student_no || ' | section=' || coalesce(section, 'null') || ' | anonymized=' || (anonymized_at is not null)::text || ' | revoked=' || token_revoked::text from public.v2_members where student_no like 'ANON-%' and id = (select id from cast_ where label='A')));
select pg_temp.note('25 A leftovers (pin, account, login, push, access, requests)', (select concat_ws(', ', 'pins=' || (select count(*) from public.v2_member_pins where member_id = x.id), 'accounts=' || (select count(*) from public.v2_member_accounts where member_id = x.id), 'login=' || (select count(*) from public.v2_login_log where member_id = x.id), 'push=' || (select count(*) from public.v2_push_subs where member_id = x.id), 'access=' || (select count(*) from public.v2_access where member_id = x.id), 'requests=' || (select count(*) from public.v2_record_requests where member_id = x.id)) from (select id from cast_ where label='A') x));
select pg_temp.note('26 A sign-in account removed', (select case when exists (select 1 from auth.users where id = (select id from cast_ where label='studentuser')) then 'STILL THERE' else 'removed' end));
select pg_temp.note('27 A photos (ticket, message, excuse image)', (select 'ticket=' || coalesce((select photo from public.v2_tickets where member_id = x.id), 'null') || ', message=' || coalesce((select string_agg(coalesce(photo,'null'), ',') from public.v2_ticket_messages where ticket_id in (select id from public.v2_tickets where member_id = x.id)), 'n/a') || ', excuse=' || coalesce((select excuse_image from public.v2_violations where member_id = x.id), 'null') from (select id from cast_ where label='A') x));
select pg_temp.note('28 A ticket/violation rows still kept (money, evidence untouched)', (select (select count(*) from public.v2_tickets where member_id = x.id)::text || ' ticket, ' || (select count(*) from public.v2_violations where member_id = x.id)::text || ' violation' from (select id from cast_ where label='A') x));
select pg_temp.note('29 B kept everything', (select 'pins=' || (select count(*) from public.v2_member_pins where member_id = x.id) || ', login=' || (select count(*) from public.v2_login_log where member_id = x.id) || ', push=' || (select count(*) from public.v2_push_subs where member_id = x.id) || ', access=' || (select count(*) from public.v2_access where member_id = x.id) || ', requests=' || (select count(*) from public.v2_record_requests where member_id = x.id) || ', ticket photo=' || coalesce((select photo from public.v2_tickets where member_id = x.id), 'null') || ', excuse=' || coalesce((select excuse_image from public.v2_violations where member_id = x.id), 'null') from (select id from cast_ where label='B') x));
select pg_temp.note('30 A again (already anonymized)', pg_temp.pres_do(format($q$select public.v2_retention_anonymize(array[%L]::uuid[], 'zz again')::text$q$, (select id from cast_ where label='A'))));
select pg_temp.note('31 log shows anonymized entry', (select count(*)::text || ' entry, members=' || coalesce(max(member_count), 0)::text from public.v2_retention_log where kind = 'anonymized'));
select pg_temp.note('32 audit entry written', (select count(*)::text from public.v2_audit where action in ('RETENTION_ANONYMIZED') and at > now() - interval '5 minutes'));
select pg_temp.note('33 overview due list now (ZZ)', pg_temp.pres_do($q$select coalesce(string_agg(x->>'name', ','), '<none>') from jsonb_array_elements(public.v2_retention_overview()->'due') x where x->>'name' like 'ZZ%'$q$));
-- reminders
do $x$ begin perform public.v2_retention_remind(); insert into tres(step,result) values ('34 remind (1st run)', (select count(*)::text || ' reminder row, stage ' || coalesce(max(stage)::text,'-') from public.v2_retention_log where kind='reminder')); end $x$;
select pg_temp.note('35 remind: notification to the temp President', (select count(*)::text from public.v2_notifications where user_id = (select id from cast_ where label='pres') and title like 'Records retention%'));
do $x$ begin perform public.v2_retention_remind(); insert into tres(step,result) values ('36 remind (2nd run same day): no duplicate', (select count(*)::text || ' reminder row' from public.v2_retention_log where kind='reminder')); end $x$;
-- stage 3: pull C closer
update public.v2_members set left_on = (current_date - interval '22 months')::date where student_no = 'ZZ-C';
delete from public.v2_retention_log where kind = 'reminder';
do $x$ begin perform public.v2_retention_remind(); insert into tres(step,result) values ('37 remind with C 2 months away -> stage 3', (select 'stage ' || coalesce(max(stage)::text,'-') from public.v2_retention_log where kind='reminder')); end $x$;
select pg_temp.note('38 cron job registered', (select count(*)::text || ' job: ' || coalesce(max(schedule), '-') || ' ' || coalesce(max(command), '') from cron.job where jobname = 'alpha28-retention-remind'));
select pg_temp.note('39 anon/authenticated cannot run reminder/anonymize internals', (select 'remind(auth)=' || has_function_privilege('authenticated', 'public.v2_retention_remind()', 'execute')::text || ', months(auth)=' || has_function_privilege('authenticated', 'public.v2__retention_months()', 'execute')::text || ', anonymize(anon)=' || has_function_privilege('anon', 'public.v2_retention_anonymize(uuid[],text)', 'execute')::text || ', overview(anon)=' || has_function_privilege('anon', 'public.v2_retention_overview()', 'execute')::text));
select pg_temp.note('40 real data untouched: members / role rows / caps (before -> after, ZZ rows excluded)', (select (s.members)::text || ' -> ' || (select count(*) from public.v2_members where student_no not like 'ZZ-%' and student_no not like 'ANON-%')::text || ' members; role rows ' || s.role_rows || ' -> ' || (select count(*) from public.v2_role_capabilities)::text || '; caps ' || s.caps || ' -> ' || (select count(*) from public.v2_capabilities)::text || '; real anonymized=' || (select count(*) from public.v2_members where anonymized_at is not null and student_no not like 'ANON-%' )::text from snap0 s));
select pg_temp.note('41 real names unchanged', (select (string_agg(id::text||':'||full_name, ',' order by id) = (select names from snap0))::text from public.v2_members where student_no not like 'ZZ-%' and student_no not like 'ANON-%'));
do $r$ declare t text; begin select string_agg(lpad(n::text, 2, '0') || ' ' || step || ' => ' || coalesce(result, 'NULL'), E'\n' order by n) into t from tres; raise exception E'ROLLED BACK. RESULTS:\n%', t; end $r$;
