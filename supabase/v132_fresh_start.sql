-- v132: fresh start. Removes the old money records and the old student records; keeps staff accounts, roles, the class structure, settings and the audit trail.
-- APPLIED 2 Jan 2027 (owner approved v132). Rolled-back trial passed first. Result: 3 students kept (Demo Student, Keanu Tugonon, Joash Manozo), 0 entries, 0 charges, 0 violations, 12 open periods; full copy in schema backup_20270102 (38 tables).
-- Owner (2 Jan 2027): "remove all old records like students name and money, make the system good as new". Chosen scope: money and students. Backup first. Keep the demo accounts.
--
-- REMOVED: every money entry, charge, budget request, liquidation, release, treasury request, statement request, cash batch, desk receipt, waiver, reminder,
--          the old class-period history, all students except the ones named below, their discipline ledger (violations, photos), promises, tickets, PINs, student logins,
--          push subscriptions, event scans, inspection checks, login log and the escalations built on them, plus the legacy (pre-v2) students, transactions and dues tables
--          and the legacy roster / ledger / treasury copies in shared_data.
-- KEPT:    staff accounts and roles, SAILS and class units, seats, capabilities, settings, officers' profiles, directives, notifications, the audit trail (v2_audit), help content,
--          the Demo Student, and every student who is linked to an officer account (Keanu Tugonon, Joash Manozo) so their logins keep working.
-- BACKUP:  a full copy of every table touched is saved first in the schema backup_20270102 (not readable from the app, only by the database owner). To undo, copy the rows back.
-- Triggers are switched off for this one transaction only, because the money guards (locked months, no delete of approved entries) would otherwise refuse the clean-up.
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
