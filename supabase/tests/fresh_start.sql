-- Rolled-back test for v132 (fresh start). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception; nothing is saved.
-- Shows row counts before and after, leftover links to deleted records, and whether the officers' logins and every unit's open period are still in place.
begin;
create temp table cnt(phase text, tbl text, n bigint);
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare t text;
begin
  foreach t in array array['v2_entries','v2_charges','v2_periods','v2_budget_requests','v2_liquidations','v2_treasury_requests','v2_record_requests','v2_members','v2_member_accounts','v2_member_pins','v2_violations','v2_escalations','v2_login_log','v2_tickets','students','transactions','dues_instances','shared_data','v2_profiles','v2_officers','v2_seat_holders','v2_audit','v2_units','v2_settings','v2_directives','v2_notifications'] loop
    insert into cnt select p, t, (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from public.%I', t), false, true, '')))[1]::text::bigint;
  end loop;
end $f$;
select pg_temp.snap('before');
create schema backup_20270102;
revoke all on schema backup_20270102 from public, anon, authenticated;
do $b$
declare t text;
begin
  foreach t in array array['v2_entries','v2_charges','v2_periods','v2_month_close','v2_budget_requests','v2_liquidations','v2_fbr_releases','v2_treasury_requests','v2_desk_receipts','v2_batches','v2_fund_requests','v2_waivers','v2_reminders','v2_record_requests','v2_procurement','v2_procurement_photos','v2_members','v2_violations','v2_violation_photos','v2_promises','v2_tickets','v2_ticket_messages','v2_member_accounts','v2_member_pins','v2_access','v2_event_scans','v2_inspection_checks','v2_login_log','v2_push_subs','v2_escalations','students','transactions','dues_config','dues_instances','dues_overrides','one_time_dues','one_time_dues_targets','shared_data'] loop
    execute format('create table backup_20270102.%I as table public.%I', t, t);
  end loop;
  execute 'revoke all on all tables in schema backup_20270102 from public, anon, authenticated';
end $b$;

set local session_replication_role = replica;

create temp table keep_member on commit drop as
  select id from public.v2_members where student_no = 'DEMO-0001'
  union select member_id from public.v2_member_accounts where kind = 'officer';

-- money
delete from public.v2_entries;
delete from public.v2_fbr_releases;
delete from public.v2_liquidations;
delete from public.v2_budget_requests;
delete from public.v2_reminders;
delete from public.v2_waivers;
delete from public.v2_charges;
delete from public.v2_treasury_requests;
delete from public.v2_desk_receipts;
delete from public.v2_batches;
delete from public.v2_fund_requests;
delete from public.v2_record_requests;
delete from public.v2_procurement_photos;
delete from public.v2_procurement;
delete from public.v2_month_close;
delete from public.v2_periods where status = 'closed';                   -- old closed collection periods
update public.v2_periods set name = 'First period', opening_balance = 0, closing_balance = null, collections_total = null, expenses_total = null, liquidation_notes = '{}', opened_at = now() where status = 'open';

-- students and their records
delete from public.v2_violation_photos;
delete from public.v2_violations;
delete from public.v2_escalations;
delete from public.v2_ticket_messages;
delete from public.v2_tickets;
delete from public.v2_promises;
delete from public.v2_event_scans;
delete from public.v2_inspection_checks;
delete from public.v2_login_log;
delete from public.v2_push_subs where member_id is not null and member_id not in (select id from keep_member);
delete from public.v2_access where member_id not in (select id from keep_member);
delete from public.v2_member_pins where member_id not in (select id from keep_member);
delete from public.v2_member_accounts where member_id not in (select id from keep_member);
delete from public.v2_members where id not in (select id from keep_member);

-- legacy (pre-v2) copies
delete from public.transactions;
delete from public.dues_instances;
delete from public.dues_overrides;
delete from public.one_time_dues_targets;
delete from public.one_time_dues;
delete from public.students;
delete from public.shared_data where key in ('roster', 'ledger') or key like 'treasury\_%';

select pg_temp.snap('after');
do $o$
declare msg text; orphans text; okr text; per text;
begin
  select string_agg(format('%-22s before %5s  after %5s', b.tbl, b.n, a.n), E'\n' order by b.tbl) into msg from cnt b join cnt a on a.tbl = b.tbl and a.phase = 'after' where b.phase = 'before';
  select concat_ws(', ',
    (select 'entries->members ' || count(*) from public.v2_entries e where e.member_id is not null and not exists (select 1 from public.v2_members m where m.id = e.member_id)),
    (select 'member_accounts->members ' || count(*) from public.v2_member_accounts x where not exists (select 1 from public.v2_members m where m.id = x.member_id)),
    (select 'pins->members ' || count(*) from public.v2_member_pins x where not exists (select 1 from public.v2_members m where m.id = x.member_id)),
    (select 'login_log->members ' || count(*) from public.v2_login_log x where x.member_id is not null and not exists (select 1 from public.v2_members m where m.id = x.member_id))) into orphans;
  select string_agg(m.full_name || ' (' || m.student_no || ')', '; ') into okr from public.v2_members m;
  select 'units ' || (select count(*) from public.v2_units) || ', open periods ' || (select count(*) from public.v2_periods where status = 'open') || ', units without an open period ' || (select count(*) from public.v2_units u where u.kind = 'section' and not exists (select 1 from public.v2_periods p where p.unit_id = u.id and p.status = 'open')) into per;
  raise exception E'TRIAL RESULT (rolled back)\n%\nLeftover links: %\nStudents kept: %\n%\nBackup schema tables: %', msg, orphans, okr, per, (select count(*) from information_schema.tables where table_schema = 'backup_20270102');
end $o$;
rollback;
