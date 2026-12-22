-- Before/after and equivalence check for v109 (Finance on capabilities). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception, so
-- nothing is saved. Read the result from the error text.
--  1. EQUIVALENCE: v2_can(capability) against the old rule written as SQL, for every real account, a temporary account for each role that has none, one with
--     no role; plain, and with the VP Internal or the General Marshal named as deputy.
--  2. BEFORE/AFTER functions: the finance functions are called with harmless arguments (each attempt is undone). "blocked" = stopped at its own permission check.
--     Seeded class requests (funds and other) and a seeded fund request let the checks that come after a row lookup be reached.
--  3. BEFORE/AFTER reads: rows each account sees in 15 finance tables. 4. BEFORE/AFTER writes: insert/update/delete probes under row security.
-- Expected differences: accounts with no role (and the stale PIO) on the functions listed in the header of v109 (now blocked). Anything else is a bug.
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table eqres(who text, cap text, got boolean, want boolean);
create temp table seedinfo(ask_f uuid, ask_o uuid, fr uuid, unit uuid, n_ask int, n_fr int);
do $s$
declare r text; uid uuid; un uuid; af uuid := gen_random_uuid(); ao uuid := gen_random_uuid(); fr uuid := gen_random_uuid(); na int := 0; nf int := 0; mid uuid;
begin
  insert into acct select user_id, role, full_name, false from public.v2_profiles where role <> 'pending';
  foreach r in array array['mayor','vp_internal','vp_external','secretary','treasurer','class_treasurer','class_secretary','auditor','marshall','pio','general_marshal','dept_marshal','sails_president'] loop
    if not exists (select 1 from acct where role = r) then
      uid := gen_random_uuid();
      perform set_config('request.jwt.claim.sub', '', true);
      insert into auth.users(id, email) values (uid, 'zz-test-' || r || '@invalid.example');
      insert into public.v2_profiles(user_id, email, full_name, role) values (uid, 'zz-test-' || r || '@invalid.example', 'ZZ Test ' || r, 'pending') on conflict (user_id) do nothing;
      update public.v2_profiles set role = r where user_id = uid;
      insert into acct values (uid, r, 'ZZ Test ' || r, true);
    end if;
  end loop;
  uid := gen_random_uuid();
  perform set_config('request.jwt.claim.sub', '', true);
  insert into auth.users(id, email) values (uid, 'zz-test-norole@invalid.example');
  delete from public.v2_profiles where user_id = uid;
  insert into acct values (uid, null, 'ZZ no role', true);
  select id, unit_id into mid, un from public.v2_members where status = 'active' limit 1;
  begin insert into public.v2_class_asks(id, from_id, kind, title) values (af, gen_random_uuid(), 'funds', 'zz seed funds'); na := na + 1; exception when others then raise notice 'seed ask funds failed: %', sqlerrm; end;
  begin insert into public.v2_class_asks(id, from_id, kind, title) values (ao, gen_random_uuid(), 'other', 'zz seed other'); na := na + 1; exception when others then raise notice 'seed ask other failed: %', sqlerrm; end;
  begin insert into public.v2_fund_requests(id, member_id, requester_name, title) values (fr, mid, 'zz', 'zz seed'); nf := nf + 1; exception when others then raise notice 'seed fund request failed: %', sqlerrm; end;
  begin insert into public.v2_record_requests(member_id, requester_name, title, to_role) values (mid, 'zz', 'zz treasurer request', 'treasurer'); exception when others then raise notice 'seed treasurer request failed: %', sqlerrm; end;
  insert into seedinfo values (af, ao, fr, un, na, nf);
end $s$;


create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  raise exception 'OK';
exception when others then
  if sqlerrm = 'OK' then return 'passed'; end if;
  if sqlerrm like 'Only %' or sqlerrm = 'Not allowed' then return 'blocked'; end if;
  return 'passed';
end $f$;
create function pg_temp.rd(p_tbl text) returns text language plpgsql as $f$
declare n bigint;
begin
  execute 'set local role authenticated';
  execute 'select count(*) from public.' || p_tbl into n;
  raise exception 'ROWS:%', n;
exception when others then
  if sqlerrm like 'ROWS:%' then return substr(sqlerrm, 6); end if;
  return 'err:' || left(sqlerrm, 60);
end $f$;
create function pg_temp.wprobe(p_sql text) returns text language plpgsql as $f$
declare n bigint;
begin
  execute 'set local role authenticated';
  execute p_sql;
  get diagnostics n = row_count;
  raise exception 'ROWS:%', n;
exception when others then
  if sqlerrm like 'ROWS:%' then return 'rows=' || substr(sqlerrm, 6); end if;
  if sqlerrm like '%row-level security%' then return 'rls'; end if;
  return 'err:' || left(sqlerrm, 60);
end $f$;

create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; t text; si seedinfo;
begin
  select * into si from seedinfo;
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    insert into res values (p, a.user_id, 'fn: fbr submit', pg_temp.try($q$select public.v2_fbr_submit(gen_random_uuid(), 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: fbr decide', pg_temp.try($q$select public.v2_fbr_decide(gen_random_uuid(), true, 'zz', 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: fbr file', pg_temp.try($q$select public.v2_fbr_file(gen_random_uuid(), 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: fbr release', pg_temp.try($q$select public.v2_fbr_release(gen_random_uuid(), 1, 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: fbr delete', pg_temp.try($q$select public.v2_fbr_delete(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: liq submit', pg_temp.try($q$select public.v2_liq_submit(gen_random_uuid(), 0, 'zz', 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: liq decide', pg_temp.try($q$select public.v2_liq_decide(gen_random_uuid(), true, 'zz', 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: liq file', pg_temp.try($q$select public.v2_liq_file(gen_random_uuid(), 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: liq audit', pg_temp.try($q$select public.v2_liq_audit(gen_random_uuid(), '{}'::jsonb, 'zz', 'zz', 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: liq delete', pg_temp.try($q$select public.v2_liq_delete(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: fund answer', pg_temp.try($q$select public.v2_fund_answer(gen_random_uuid(), true, 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: fund verify', pg_temp.try($q$select public.v2_fund_verify(gen_random_uuid(), true, 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: fund witness', pg_temp.try($q$select public.v2_fund_witness(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: funds overview', pg_temp.try($q$select public.v2_funds_overview()$q$));
    insert into res values (p, a.user_id, 'fn: entry ack', pg_temp.try($q$select public.v2_entry_ack('{}'::uuid[])$q$));
    insert into res values (p, a.user_id, 'fn: class ask', pg_temp.try($q$select public.v2_class_ask('funds', 'zz', 'zz', 1)$q$));
    insert into res values (p, a.user_id, 'fn: class ask release', pg_temp.try($q$select public.v2_class_ask_release(gen_random_uuid(), 1)$q$));
    insert into res values (p, a.user_id, 'fn: class report build', pg_temp.try($q$select public.v2_class_report_build()$q$));
    insert into res values (p, a.user_id, 'fn: class report review', pg_temp.try($q$select public.v2_class_report_review(gen_random_uuid(), 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: treq ask', pg_temp.try($q$select public.v2_treq_ask('scan', 'zz', null)$q$));
    insert into res values (p, a.user_id, 'fn: treq decide', pg_temp.try($q$select public.v2_treq_decide(gen_random_uuid(), true, 'zz', 1)$q$));
    insert into res values (p, a.user_id, 'fn: treq revoke', pg_temp.try($q$select public.v2_treq_revoke(gen_random_uuid(), 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: batch create', pg_temp.try($q$select public.v2_batch_create('{}'::uuid[], 0, 'zz', null)$q$));
    insert into res values (p, a.user_id, 'fn: batch verify', pg_temp.try($q$select public.v2_batch_verify(gen_random_uuid(), 0, 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: batch sign', pg_temp.try($q$select public.v2_batch_sign(gen_random_uuid(), 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: batch return', pg_temp.try($q$select public.v2_batch_return(gen_random_uuid(), 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: waive charge', pg_temp.try($q$select public.v2_waive_charge(gen_random_uuid(), gen_random_uuid(), 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: unwaive charge', pg_temp.try($q$select public.v2_unwaive_charge(gen_random_uuid(), gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: approve entry', pg_temp.try($q$select public.v2_approve_entry(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: confirm collections', pg_temp.try($q$select public.v2_confirm_collections('{}'::uuid[])$q$));
    insert into res values (p, a.user_id, 'fn: handover', pg_temp.try($q$select public.v2_handover()$q$));
    insert into res values (p, a.user_id, 'fn: unconfirmed', pg_temp.try($q$select public.v2_unconfirmed()$q$));
    insert into res values (p, a.user_id, 'fn: progress figures', pg_temp.try($q$select public.v2_progress_figures('zz')$q$));
    insert into res values (p, a.user_id, 'fn: budget vs actual', pg_temp.try($q$select public.v2_budget_vs_actual()$q$));
    insert into res values (p, a.user_id, 'fn: close month', pg_temp.try($q$select public.v2_close_month('2000-01', null)$q$));
    insert into res values (p, a.user_id, 'fn: close period', pg_temp.try($q$select public.v2_close_period('zz', null)$q$));
    insert into res values (p, a.user_id, 'fn: reopen month', pg_temp.try($q$select public.v2_reopen_month('2000-01', 'zz', null)$q$));
    insert into res values (p, a.user_id, 'fn: verify month', pg_temp.try($q$select public.v2_verify_month('2000-01', 0, 'zz', null)$q$));
    insert into res values (p, a.user_id, 'fn: send reminder', pg_temp.try($q$select public.v2_send_reminder(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: reminder roster', pg_temp.try($q$select public.v2_reminder_roster(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: reminder status', pg_temp.try($q$select public.v2_reminder_status(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: proc figures', pg_temp.try($q$select public.v2_proc_figures('zz')$q$));
    insert into res values (p, a.user_id, 'fn: proc post', pg_temp.try($q$select public.v2_proc_post('zz', 'zz', 'zz', 1, 1, 0, 0, current_date, 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: proc delete', pg_temp.try($q$select public.v2_proc_delete(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: set setting', pg_temp.try($q$select public.v2_set_setting('pay_note', 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: record answer treasurer', pg_temp.try($q$select public.v2_record_answer((select id from public.v2_record_requests where to_role = 'treasurer' and status = 'open' limit 1), true, null)$q$));
    insert into res values (p, a.user_id, 'fn: class ask decide (funds, seeded)', pg_temp.try(format($q$select public.v2_class_ask_decide(%L, true, 'zz')$q$, si.ask_f)));
    insert into res values (p, a.user_id, 'fn: class ask decide (other, seeded)', pg_temp.try(format($q$select public.v2_class_ask_decide(%L, true, 'zz')$q$, si.ask_o)));
    insert into res values (p, a.user_id, 'fn: statement (SAILS-wide)', pg_temp.try($q$select public.v2_statement(null, current_date - 5, current_date)$q$));
    insert into res values (p, a.user_id, 'fn: statement (own section)', pg_temp.try(format($q$select public.v2_statement(%L, current_date - 5, current_date)$q$, si.unit)));
    insert into res values (p, a.user_id, 'fn: set setting (expense_second_approval)', pg_temp.try($q$select public.v2_set_setting('expense_second_approval', '500')$q$));
    insert into res values (p, a.user_id, 'fn: set setting (auto_nudge)', pg_temp.try($q$select public.v2_set_setting('auto_nudge', 'off')$q$));
    insert into res values (p, a.user_id, 'fn: fund witness (seeded)', pg_temp.try(format($q$select public.v2_fund_witness(%L)$q$, si.fr)));
    insert into res values (p, a.user_id, 'write: budgets insert', pg_temp.wprobe($q$insert into public.v2_budgets default values$q$));
    insert into res values (p, a.user_id, 'write: budgets update', pg_temp.wprobe($q$update public.v2_budgets set fund = fund$q$));
    insert into res values (p, a.user_id, 'write: budgets delete', pg_temp.wprobe($q$delete from public.v2_budgets where true$q$));
    insert into res values (p, a.user_id, 'write: budget request insert', pg_temp.wprobe($q$insert into public.v2_budget_requests(title, fund, status) values ('zz', 'zz', 'draft')$q$));
    insert into res values (p, a.user_id, 'write: budget request update', pg_temp.wprobe($q$update public.v2_budget_requests set title = title$q$));
    insert into res values (p, a.user_id, 'write: budget request delete', pg_temp.wprobe($q$delete from public.v2_budget_requests where true$q$));
    insert into res values (p, a.user_id, 'write: charges insert', pg_temp.wprobe($q$insert into public.v2_charges default values$q$));
    insert into res values (p, a.user_id, 'write: charges update', pg_temp.wprobe($q$update public.v2_charges set id = id$q$));
    insert into res values (p, a.user_id, 'write: charges delete', pg_temp.wprobe($q$delete from public.v2_charges where true$q$));
    insert into res values (p, a.user_id, 'write: entries insert', pg_temp.wprobe($q$insert into public.v2_entries default values$q$));
    insert into res values (p, a.user_id, 'write: entries update', pg_temp.wprobe($q$update public.v2_entries set id = id$q$));
    insert into res values (p, a.user_id, 'write: promises insert', pg_temp.wprobe($q$insert into public.v2_promises default values$q$));
    insert into res values (p, a.user_id, 'write: promises update', pg_temp.wprobe($q$update public.v2_promises set id = id$q$));
    insert into res values (p, a.user_id, 'write: promises delete', pg_temp.wprobe($q$delete from public.v2_promises where true$q$));
    insert into res values (p, a.user_id, 'write: class ask photo insert', pg_temp.wprobe($q$insert into public.v2_class_ask_photos default values$q$));
    insert into res values (p, a.user_id, 'write: procurement photo insert', pg_temp.wprobe($q$insert into public.v2_procurement_photos default values$q$));
    insert into res values (p, a.user_id, 'write: procurement photo delete', pg_temp.wprobe($q$delete from public.v2_procurement_photos where true$q$));
    for t in select unnest(array['v2_batches','v2_budget_requests','v2_budgets','v2_charges','v2_class_ask_photos','v2_class_asks','v2_class_reports','v2_entries','v2_fund_requests','v2_procurement','v2_procurement_photos','v2_promises','v2_record_requests','v2_reminders','v2_treasury_requests']) loop insert into res values (p, a.user_id, 'read: ' || t, pg_temp.rd(t)); end loop;
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
end $f$;
create function pg_temp.deputy_run(p_phase text, p_who text) returns void language plpgsql as $f$
declare jid uuid := (select user_id from acct where role = 'sails_president' and not temp limit 1);
begin
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_set((select user_id from acct where role = p_who and not temp limit 1), current_date, current_date + 3);
  perform pg_temp.snap(p_phase);
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_revoke();
end $f$;

select pg_temp.snap('before');
select pg_temp.deputy_run('before_dep_vpi', 'vp_internal');
select pg_temp.deputy_run('before_dep_gm', 'general_marshal');
-- ---- copy of supabase/v109_finance_capabilities.sql ----
-- v109: Phase 2b, module 5 (Finance: budgets, budget requests, liquidation, fund transparency, receipts, class requests and reports, permission requests,
-- cash batches, charges, promises, entries and approvals, collections, month close, reminders, procurement, finance settings, statements) moves onto the
-- capability layer. DRAFT, NOT APPLIED. Written 22 Dec 2026 from the live definitions. The capability list is the one in docs/PHASE2B_REMAINING_MODULES.md
-- (module 5) that the owner approved on 19 Dec 2026, plus THREE additions the plan did not list (marked below), because the live code has a check the plan table
-- missed:
--   entries.second_approve   (mayor, vp_internal, vp_external, secretary, treasurer)  the FIRST gate of v2_approve_entry (who may open the approval step at all)
--   finance.statement_all    (president, vp_internal, vp_external, treasurer, auditor) the SAILS-wide statement in v2_statement
--   finance.statement_section (class_treasurer, mayor)                                  the own-section statement in v2_statement
-- Intent: nobody gains or loses anything, EXCEPT accounts whose role resolves to nothing (a student-linked account idle over 30 days such as the PIO, or a
-- signed-in account with no role). These functions skipped their check for them because the old test came out NULL instead of false; they are now refused:
--   v2_approve_entry, v2_batch_return, v2_budget_vs_actual, v2_class_ask_release, v2_class_report_review, v2_funds_overview, v2_fund_witness (a no-role
--   account could witness as the VP Internal), v2_proc_figures, v2_proc_post (as VP Internal check was <>), v2_proc_delete, v2_progress_figures, v2_unconfirmed,
--   v2_statement (a no-role account could read the SAILS-wide statement), and the `<>` forms in v2_class_ask, v2_class_report_build, v2_confirm_collections,
--   v2_entry_ack, v2_handover.
-- Left as it is on purpose (row scope or behaviour, not who may act): v2__unit_ok / v2__act_unit section limits; the "prepared by you" check in
-- v2_fbr_decide; the status limits in the budget request policies; the Class Mayor / Class Treasurer own-section part of batches_read and treq_read; the
-- "a different officer must approve" and receipt-photo rules in v2_approve_entry; the Treasurer-expenses-wait-for-the-Mayor rule in v2_entries_before; the
-- Class Treasurer refusal line in v2_liq_submit; month-close arithmetic; the other settings in v2_set_setting (President / VP / Secretary-PIO branches);
-- set_write_* on v2_settings. The Class Mayor still keeps month.close, charges.waive and promises.manage inside the own section, copied as they are today
-- (whether a Class Mayor should still close months is the open question for the Class Treasurer / Auditor review).
-- HOW THE FUNCTIONS ARE CHANGED: each function is read from the live database and patched by replacing ONE permission line (the old text is quoted below and
-- must be found the stated number of times, or the whole migration stops). The rest of every body is therefore exactly what is live. Undo: the same calls with
-- old and new swapped are at the end, commented out; the old policies are listed there too.
-- Check: supabase/tests/finance_matrix.sql

-- 1. The capabilities ------------------------------------------------------------------------------------------------
insert into public.v2_capabilities(code, module, label, note) values
  ('budget.manage', 'budget', 'Write the fund budgets', 'treasurer, sails_president'),
  ('budget_request.prepare', 'budget_request', 'Prepare, send and delete own draft budget requests', 'treasurer'),
  ('budget_request.decide', 'budget_request', 'Approve or return a budget request', 'president'),
  ('budget_request.file', 'budget_request', 'File an approved budget request', 'secretary'),
  ('budget_request.release_cash', 'budget_request', 'Record cash released for a budget request', 'treasurer'),
  ('budget_request.delete', 'budget_request', 'Delete a filed or approved budget request', 'sails_president'),
  ('liquidation.prepare', 'liquidation', 'Prepare a liquidation report', 'treasurer'),
  ('liquidation.decide', 'liquidation', 'Approve or return a liquidation report', 'president'),
  ('liquidation.file', 'liquidation', 'File a liquidation report', 'secretary'),
  ('liquidation.audit', 'liquidation', 'Sign the audit of a liquidation report', 'auditor'),
  ('liquidation.delete', 'liquidation', 'Delete a liquidation report', 'sails_president'),
  ('funds_request.view', 'funds_request', 'See fund transparency requests', 'treasurer, auditor, secretary, vp_internal, sails_president'),
  ('funds_request.answer', 'funds_request', 'Answer a fund transparency request', 'treasurer'),
  ('funds_request.verify', 'funds_request', 'Verify a fund transparency answer', 'auditor'),
  ('funds_request.witness', 'funds_request', 'Witness a fund transparency answer', 'secretary, vp_internal'),
  ('funds.overview', 'funds', 'See the funds overview', 'president, vp_internal, vp_external'),
  ('receipts.issue', 'receipts', 'Issue official receipts', 'treasurer'),
  ('receipts.view_requests', 'receipts', 'See receipt and supporting-document requests', 'treasurer, auditor'),
  ('receipts.answer_request', 'receipts', 'Answer a receipt or supporting-document request', 'treasurer'),
  ('classask.send', 'classask', 'Send a request up (Class Mayor)', 'mayor'),
  ('classask.decide_funds', 'classask', 'Decide a class request for funds', 'treasurer, president'),
  ('classask.decide_other', 'classask', 'Decide any other class request', 'vp_internal, president'),
  ('classask.release', 'classask', 'Record the amount released for a class request', 'treasurer, president'),
  ('classask.view_all', 'classask', 'See all class requests and their photos; add photos', 'vp_internal, president'),
  ('classask.view_funds', 'classask', 'See class requests for funds', 'treasurer'),
  ('classreport.write', 'classreport', 'Write the class report', 'mayor'),
  ('classreport.review', 'classreport', 'Review class reports', 'vp_internal, president'),
  ('treq.ask', 'treq', 'Ask the SAILS Treasurer for a permission', 'class_treasurer'),
  ('treq.decide', 'treq', 'Decide or take back a permission request', 'treasurer'),
  ('treq.view_all', 'treq', 'See all permission requests', 'president, treasurer, auditor, vp_internal'),
  ('batch.submit', 'batch', 'Submit a cash batch', 'class_treasurer'),
  ('batch.verify', 'batch', 'Verify a cash batch', 'treasurer'),
  ('batch.countersign', 'batch', 'Countersign a cash batch', 'vp_internal'),
  ('batch.return', 'batch', 'Send a cash batch back', 'treasurer, vp_internal'),
  ('batch.view_all', 'batch', 'See all cash batches', 'president, vp_internal, treasurer, auditor'),
  ('charges.record', 'charges', 'Add and change charges', 'treasurer, class_treasurer'),
  ('charges.delete', 'charges', 'Delete charges', 'mayor, treasurer, class_treasurer'),
  ('charges.waive', 'charges', 'Excuse a student from a charge', 'mayor, vp_internal, vp_external'),
  ('charges.unwaive', 'charges', 'Undo an excuse', 'mayor'),
  ('promises.manage', 'promises', 'Manage payment promises', 'mayor, treasurer, class_treasurer'),
  ('entries.record', 'entries', 'Record money entries', 'class_treasurer'),
  ('entries.update', 'entries', 'Change money entries', 'mayor, treasurer, class_treasurer'),
  ('entries.approve', 'entries', 'Approve a money entry (Class Mayor)', 'mayor'),
  ('entries.second_approve', 'entries', 'Approve a large expense as the second officer, or open the approval step', 'mayor, vp_internal, vp_external, secretary, treasurer'),
  ('collections.confirm', 'collections', 'Confirm collections', 'treasurer'),
  ('collections.handover', 'collections', 'Hand over collections', 'class_treasurer'),
  ('collections.view_unconfirmed', 'collections', 'See unconfirmed collections', 'mayor, class_treasurer, treasurer, auditor, president'),
  ('finance.progress', 'finance', 'See collection progress figures', 'mayor, class_treasurer, treasurer, vp_internal, president'),
  ('finance.budget_vs_actual', 'finance', 'See budget against actual spending', 'president, vp_internal, vp_external, treasurer, auditor, mayor, class_treasurer'),
  ('finance.statement_all', 'finance', 'See the SAILS-wide statement of account', 'president, vp_internal, vp_external, treasurer, auditor'),
  ('finance.statement_section', 'finance', 'See the statement of account of own section', 'class_treasurer, mayor'),
  ('month.close', 'month', 'Close and reopen a month or a period', 'mayor'),
  ('month.verify', 'month', 'Verify a month', 'auditor, vp_internal, vp_external, treasurer, class_treasurer, mayor'),
  ('reminders.send', 'reminders', 'Send payment reminders and see the roster', 'mayor, vp_internal, vp_external, treasurer, class_treasurer, auditor'),
  ('procurement.view', 'procurement', 'See procurement updates', 'president, vp_internal, vp_external, secretary, treasurer'),
  ('procurement.post', 'procurement', 'Post procurement updates and photos', 'vp_internal'),
  ('procurement.remove', 'procurement', 'Take a procurement update down', 'vp_internal, president'),
  ('settings.finance', 'settings', 'Change the finance settings (pay note, second approval, auto nudge)', 'treasurer, sails_president');

insert into public.v2_role_capabilities(role, capability) values
  ('treasurer','budget.manage'), ('sails_president','budget.manage'), ('treasurer','budget_request.prepare'), ('president','budget_request.decide'),
  ('secretary','budget_request.file'), ('treasurer','budget_request.release_cash'), ('sails_president','budget_request.delete'),
  ('treasurer','liquidation.prepare'), ('president','liquidation.decide'), ('secretary','liquidation.file'), ('auditor','liquidation.audit'),
  ('sails_president','liquidation.delete'), ('treasurer','funds_request.view'), ('auditor','funds_request.view'), ('secretary','funds_request.view'),
  ('vp_internal','funds_request.view'), ('sails_president','funds_request.view'), ('treasurer','funds_request.answer'),
  ('auditor','funds_request.verify'), ('secretary','funds_request.witness'), ('vp_internal','funds_request.witness'), ('president','funds.overview'),
  ('vp_internal','funds.overview'), ('vp_external','funds.overview'), ('treasurer','receipts.issue'), ('treasurer','receipts.view_requests'),
  ('auditor','receipts.view_requests'), ('treasurer','receipts.answer_request'), ('mayor','classask.send'), ('treasurer','classask.decide_funds'),
  ('president','classask.decide_funds'), ('vp_internal','classask.decide_other'), ('president','classask.decide_other'),
  ('treasurer','classask.release'), ('president','classask.release'), ('vp_internal','classask.view_all'), ('president','classask.view_all'),
  ('treasurer','classask.view_funds'), ('mayor','classreport.write'), ('vp_internal','classreport.review'), ('president','classreport.review'),
  ('class_treasurer','treq.ask'), ('treasurer','treq.decide'), ('president','treq.view_all'), ('treasurer','treq.view_all'),
  ('auditor','treq.view_all'), ('vp_internal','treq.view_all'), ('class_treasurer','batch.submit'), ('treasurer','batch.verify'),
  ('vp_internal','batch.countersign'), ('treasurer','batch.return'), ('vp_internal','batch.return'), ('president','batch.view_all'),
  ('vp_internal','batch.view_all'), ('treasurer','batch.view_all'), ('auditor','batch.view_all'), ('treasurer','charges.record'),
  ('class_treasurer','charges.record'), ('mayor','charges.delete'), ('treasurer','charges.delete'), ('class_treasurer','charges.delete'),
  ('mayor','charges.waive'), ('vp_internal','charges.waive'), ('vp_external','charges.waive'), ('mayor','charges.unwaive'),
  ('mayor','promises.manage'), ('treasurer','promises.manage'), ('class_treasurer','promises.manage'), ('class_treasurer','entries.record'),
  ('mayor','entries.update'), ('treasurer','entries.update'), ('class_treasurer','entries.update'), ('mayor','entries.approve'),
  ('mayor','entries.second_approve'), ('vp_internal','entries.second_approve'), ('vp_external','entries.second_approve'),
  ('secretary','entries.second_approve'), ('treasurer','entries.second_approve'), ('treasurer','collections.confirm'),
  ('class_treasurer','collections.handover'), ('mayor','collections.view_unconfirmed'), ('class_treasurer','collections.view_unconfirmed'),
  ('treasurer','collections.view_unconfirmed'), ('auditor','collections.view_unconfirmed'), ('president','collections.view_unconfirmed'),
  ('mayor','finance.progress'), ('class_treasurer','finance.progress'), ('treasurer','finance.progress'), ('vp_internal','finance.progress'),
  ('president','finance.progress'), ('president','finance.budget_vs_actual'), ('vp_internal','finance.budget_vs_actual'),
  ('vp_external','finance.budget_vs_actual'), ('treasurer','finance.budget_vs_actual'), ('auditor','finance.budget_vs_actual'),
  ('mayor','finance.budget_vs_actual'), ('class_treasurer','finance.budget_vs_actual'), ('president','finance.statement_all'),
  ('vp_internal','finance.statement_all'), ('vp_external','finance.statement_all'), ('treasurer','finance.statement_all'),
  ('auditor','finance.statement_all'), ('class_treasurer','finance.statement_section'), ('mayor','finance.statement_section'), ('mayor','month.close'),
  ('auditor','month.verify'), ('vp_internal','month.verify'), ('vp_external','month.verify'), ('treasurer','month.verify'),
  ('class_treasurer','month.verify'), ('mayor','month.verify'), ('mayor','reminders.send'), ('vp_internal','reminders.send'),
  ('vp_external','reminders.send'), ('treasurer','reminders.send'), ('class_treasurer','reminders.send'), ('auditor','reminders.send'),
  ('president','procurement.view'), ('vp_internal','procurement.view'), ('vp_external','procurement.view'), ('secretary','procurement.view'),
  ('treasurer','procurement.view'), ('vp_internal','procurement.post'), ('vp_internal','procurement.remove'), ('president','procurement.remove'),
  ('treasurer','settings.finance'), ('sails_president','settings.finance');

-- 2. Policies (same command; only the role part of the condition changes; USING and WITH CHECK both set where the policy has both) ----------------------
alter policy batches_read on public.v2_batches using (public.v2_can('batch.view_all') or (public.v2_role() = any (array['class_treasurer', 'mayor']) and public.v2__unit_ok(unit_id)));
alter policy fbr_delete on public.v2_budget_requests using (public.v2_can('budget_request.prepare') and status = any (array['draft', 'returned']));
alter policy fbr_insert on public.v2_budget_requests with check (public.v2_can('budget_request.prepare') and status = 'draft');
alter policy fbr_update on public.v2_budget_requests using (public.v2_can('budget_request.prepare') and status = any (array['draft', 'returned'])) with check (public.v2_can('budget_request.prepare') and status = any (array['draft', 'returned']));
alter policy budgets_all on public.v2_budgets using (public.v2_can('budget.manage')) with check (public.v2_can('budget.manage'));
alter policy charges_write_del on public.v2_charges using (public.v2_can('charges.delete') and public.v2__unit_ok(unit_id));
alter policy charges_write_ins on public.v2_charges with check (public.v2_can('charges.record') and public.v2__unit_ok(unit_id));
alter policy charges_write_upd on public.v2_charges using (public.v2_can('charges.record') and public.v2__unit_ok(unit_id)) with check (public.v2_can('charges.record') and public.v2__unit_ok(unit_id));
alter policy caphotos_ins on public.v2_class_ask_photos with check (by_id = (select auth.uid()) and public.v2_can('classask.view_all'));
alter policy caphotos_read on public.v2_class_ask_photos using (exists (select 1 from public.v2_class_asks a where a.id = v2_class_ask_photos.ask_id and (a.from_id = (select auth.uid()) or public.v2_can('classask.view_all') or (a.kind = 'funds' and public.v2_can('classask.view_funds')))));
alter policy casks_read on public.v2_class_asks using (from_id = auth.uid() or public.v2_can('classask.view_all') or (kind = 'funds' and public.v2_can('classask.view_funds')));
alter policy creport_read on public.v2_class_reports using (mayor_id = auth.uid() or public.v2_can('classreport.review'));
alter policy entries_insert on public.v2_entries with check (public.v2_can('entries.record') and public.v2__unit_ok(unit_id));
alter policy entries_update on public.v2_entries using (public.v2_can('entries.update') and public.v2__unit_ok(unit_id)) with check (public.v2_can('entries.update') and public.v2__unit_ok(unit_id));
alter policy fund_requests_read on public.v2_fund_requests using (public.v2_can('funds_request.view'));
alter policy proc_read on public.v2_procurement using (public.v2_can('procurement.view'));
alter policy procphotos_del on public.v2_procurement_photos using (public.v2_can('procurement.post'));
alter policy procphotos_ins on public.v2_procurement_photos with check (public.v2_can('procurement.post'));
alter policy procphotos_read on public.v2_procurement_photos using (public.v2_can('procurement.view'));
alter policy promises_all on public.v2_promises using (public.v2_can('promises.manage') and public.v2__unit_ok(unit_id)) with check (public.v2_can('promises.manage') and public.v2__unit_ok(unit_id));
alter policy record_requests_read on public.v2_record_requests using ((to_role = 'secretary' and public.v2_can('records.requests_view')) or (to_role = 'treasurer' and public.v2_can('receipts.view_requests')));
alter policy v2_reminders_read on public.v2_reminders using (public.v2_can('reminders.send') and public.v2__unit_ok((select c.unit_id from public.v2_charges c where c.id = v2_reminders.charge_id)));
alter policy treq_read on public.v2_treasury_requests using (public.v2_can('treq.view_all') or (public.v2_role() = any (array['class_treasurer', 'mayor']) and public.v2__unit_ok(unit_id)));

-- 3. Functions (one permission line each; see the header) -----------------------------------------------------------------
create function pg_temp.patchfn(p_name text, p_old text, p_new text, p_count int default 1) returns void language plpgsql as $f$
declare o oid; def text; n int;
begin
  if (select count(*) from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace where ns.nspname = 'public' and p.proname = p_name) <> 1 then
    raise exception 'patchfn %: expected exactly one function of that name', p_name;
  end if;
  select p.oid into o from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace where ns.nspname = 'public' and p.proname = p_name;
  def := replace(pg_get_functiondef(o), E'\r\n', E'\n');
  n := (length(def) - length(replace(def, p_old, ''))) / length(p_old);
  if n <> p_count then raise exception 'patchfn %: expected % occurrence(s) of the old text, found %', p_name, p_count, n; end if;
  execute replace(def, p_old, p_new);
end $f$;

select pg_temp.patchfn('v2_fbr_submit',
  $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer sends a budget request'$p$,
  $p$if not public.v2_can('budget_request.prepare') then raise exception 'Only the SAILS Treasurer sends a budget request'$p$);
select pg_temp.patchfn('v2_fbr_decide',
  $p$if not public.v2_is_president() then raise exception 'Only the SAILS President approves a budget request'$p$,
  $p$if not public.v2_can('budget_request.decide') then raise exception 'Only the SAILS President approves a budget request'$p$);
select pg_temp.patchfn('v2_fbr_file',
  $p$if public.v2_role() is distinct from 'secretary' then raise exception 'Only the SAILS Secretary files a budget request'$p$,
  $p$if not public.v2_can('budget_request.file') then raise exception 'Only the SAILS Secretary files a budget request'$p$);
select pg_temp.patchfn('v2_fbr_release',
  $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer records released cash'$p$,
  $p$if not public.v2_can('budget_request.release_cash') then raise exception 'Only the SAILS Treasurer records released cash'$p$);
select pg_temp.patchfn('v2_fbr_delete',
  $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can delete a filed or approved request'$p$,
  $p$if not public.v2_can('budget_request.delete') then raise exception 'Only the SAILS President can delete a filed or approved request'$p$);
select pg_temp.patchfn('v2_liq_submit',
  $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer prepares a liquidation report'$p$,
  $p$if not public.v2_can('liquidation.prepare') then raise exception 'Only the SAILS Treasurer prepares a liquidation report'$p$);
select pg_temp.patchfn('v2_liq_decide',
  $p$if not public.v2_is_president() then raise exception 'Only the SAILS President approves a liquidation report'$p$,
  $p$if not public.v2_can('liquidation.decide') then raise exception 'Only the SAILS President approves a liquidation report'$p$);
select pg_temp.patchfn('v2_liq_file',
  $p$if public.v2_role() is distinct from 'secretary' then raise exception 'Only the SAILS Secretary files a liquidation report'$p$,
  $p$if not public.v2_can('liquidation.file') then raise exception 'Only the SAILS Secretary files a liquidation report'$p$);
select pg_temp.patchfn('v2_liq_audit',
  $p$if not public.v2_has_role('auditor') then raise exception 'Only the Auditor signs the audit report'$p$,
  $p$if not public.v2_can('liquidation.audit') then raise exception 'Only the Auditor signs the audit report'$p$);
select pg_temp.patchfn('v2_liq_delete',
  $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can delete a liquidation report'$p$,
  $p$if not public.v2_can('liquidation.delete') then raise exception 'Only the SAILS President can delete a liquidation report'$p$);
select pg_temp.patchfn('v2_fund_answer',
  $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer answers fund transparency requests'$p$,
  $p$if not public.v2_can('funds_request.answer') then raise exception 'Only the SAILS Treasurer answers fund transparency requests'$p$);
select pg_temp.patchfn('v2_fund_verify',
  $p$if public.v2_role() is distinct from 'auditor' then raise exception 'Only the SAILS Auditor verifies fund transparency answers'$p$,
  $p$if not public.v2_can('funds_request.verify') then raise exception 'Only the SAILS Auditor verifies fund transparency answers'$p$);
select pg_temp.patchfn('v2_fund_witness',
  $p$if me not in ('secretary', 'vp_internal') then raise exception 'Only the SAILS Secretary and the SAILS VP Internal witness fund transparency answers'$p$,
  $p$if not public.v2_can('funds_request.witness') then raise exception 'Only the SAILS Secretary and the SAILS VP Internal witness fund transparency answers'$p$);
select pg_temp.patchfn('v2_funds_overview',
  $p$if not (public.v2_is_president() or public.v2_role() in ('vp_internal', 'vp_external')) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('funds.overview') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_entry_ack',
  $p$if public.v2_role() <> 'treasurer' then raise exception 'Only the SAILS Treasurer issues official receipts'$p$,
  $p$if not public.v2_can('receipts.issue') then raise exception 'Only the SAILS Treasurer issues official receipts'$p$);
select pg_temp.patchfn('v2_record_answer',
  $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer answers receipt and supporting document requests'$p$,
  $p$if not public.v2_can('receipts.answer_request') then raise exception 'Only the SAILS Treasurer answers receipt and supporting document requests'$p$);
select pg_temp.patchfn('v2_class_ask',
  $p$if public.v2_role() <> 'mayor' then raise exception 'Only the Class Mayor sends a request up'$p$,
  $p$if not public.v2_can('classask.send') then raise exception 'Only the Class Mayor sends a request up'$p$);
select pg_temp.patchfn('v2_class_ask_decide',
  $p$if not public.v2_is_president() and public.v2_role() is distinct from (case when a.kind = 'funds' then 'treasurer' else 'vp_internal' end) then raise exception$p$,
  $p$if not public.v2_can(case when a.kind = 'funds' then 'classask.decide_funds' else 'classask.decide_other' end) then raise exception$p$);
select pg_temp.patchfn('v2_class_ask_release',
  $p$if not (public.v2_role() = 'treasurer' or public.v2_is_president()) then raise exception 'Only the SAILS Treasurer records the amount released'$p$,
  $p$if not public.v2_can('classask.release') then raise exception 'Only the SAILS Treasurer records the amount released'$p$);
select pg_temp.patchfn('v2_class_report_build',
  $p$if public.v2_role() <> 'mayor' then raise exception 'Only the Class Mayor writes this report'$p$,
  $p$if not public.v2_can('classreport.write') then raise exception 'Only the Class Mayor writes this report'$p$);
select pg_temp.patchfn('v2_class_report_review',
  $p$if public.v2_role() <> 'vp_internal' and not public.v2_is_president() then raise exception 'Only the VP Internal reviews class reports'$p$,
  $p$if not public.v2_can('classreport.review') then raise exception 'Only the VP Internal reviews class reports'$p$);
select pg_temp.patchfn('v2_treq_ask',
  $p$if public.v2_role() is distinct from 'class_treasurer' then raise exception 'Only the Class Treasurer sends this request'$p$,
  $p$if not public.v2_can('treq.ask') then raise exception 'Only the Class Treasurer sends this request'$p$);
select pg_temp.patchfn('v2_treq_decide',
  $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer decides this request'$p$,
  $p$if not public.v2_can('treq.decide') then raise exception 'Only the SAILS Treasurer decides this request'$p$);
select pg_temp.patchfn('v2_treq_revoke',
  $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer takes a permission back'$p$,
  $p$if not public.v2_can('treq.decide') then raise exception 'Only the SAILS Treasurer takes a permission back'$p$);
select pg_temp.patchfn('v2_batch_create',
  $p$if public.v2_role() is distinct from 'class_treasurer' then raise exception 'Only the Class Treasurer submits a cash batch'$p$,
  $p$if not public.v2_can('batch.submit') then raise exception 'Only the Class Treasurer submits a cash batch'$p$);
select pg_temp.patchfn('v2_batch_verify',
  $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer verifies a batch'$p$,
  $p$if not public.v2_can('batch.verify') then raise exception 'Only the SAILS Treasurer verifies a batch'$p$);
select pg_temp.patchfn('v2_batch_sign',
  $p$if public.v2_role() is distinct from 'vp_internal' then raise exception 'Only the SAILS VP Internal countersigns a batch'$p$,
  $p$if not public.v2_can('batch.countersign') then raise exception 'Only the SAILS VP Internal countersigns a batch'$p$);
select pg_temp.patchfn('v2_batch_return',
  $p$if public.v2_role() not in ('treasurer', 'vp_internal') then raise exception 'Only the SAILS Treasurer or the SAILS VP Internal sends a batch back'$p$,
  $p$if not public.v2_can('batch.return') then raise exception 'Only the SAILS Treasurer or the SAILS VP Internal sends a batch back'$p$);
select pg_temp.patchfn('v2_waive_charge',
  $p$if not public.v2_has_role('mayor', 'vice_mayor') then raise exception 'Only the Mayor or Vice Mayor can excuse a student'$p$,
  $p$if not public.v2_can('charges.waive') then raise exception 'Only the Mayor or Vice Mayor can excuse a student'$p$);
select pg_temp.patchfn('v2_unwaive_charge',
  $p$if not public.v2_has_role('mayor') then raise exception 'Only the Mayor can undo an excuse'$p$,
  $p$if not public.v2_can('charges.unwaive') then raise exception 'Only the Mayor can undo an excuse'$p$);
select pg_temp.patchfn('v2_approve_entry',
  $p$if r not in ('mayor', 'vp_internal', 'vp_external', 'secretary', 'treasurer') then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('entries.second_approve') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_approve_entry',
  $p$elsif r <> 'mayor' then raise exception 'Only the Mayor can approve this entry'$p$,
  $p$elsif not public.v2_can('entries.approve') then raise exception 'Only the Mayor can approve this entry'$p$);
select pg_temp.patchfn('v2_entries_before',
  $p$elsif r is distinct from 'mayor' then raise exception 'Only the Mayor can approve entries'$p$,
  $p$elsif not public.v2_can('entries.approve') then raise exception 'Only the Mayor can approve entries'$p$);
select pg_temp.patchfn('v2_confirm_collections',
  $p$if public.v2_role() <> 'treasurer' then raise exception 'Only the SAILS Treasurer confirms collections'$p$,
  $p$if not public.v2_can('collections.confirm') then raise exception 'Only the SAILS Treasurer confirms collections'$p$);
select pg_temp.patchfn('v2_handover',
  $p$if public.v2_role() <> 'class_treasurer' then raise exception 'Only the Class Treasurer hands over collections'$p$,
  $p$if not public.v2_can('collections.handover') then raise exception 'Only the Class Treasurer hands over collections'$p$);
select pg_temp.patchfn('v2_unconfirmed',
  $p$if public.v2_role() not in ('mayor', 'class_treasurer', 'treasurer', 'auditor') and not public.v2_is_president() then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('collections.view_unconfirmed') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_progress_figures',
  $p$if public.v2_role() not in ('mayor', 'class_treasurer', 'treasurer', 'vp_internal') and not public.v2_is_president() then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('finance.progress') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_budget_vs_actual',
  $p$if not (public.v2_is_president() or public.v2_role() in ('vp_internal', 'vp_external', 'treasurer', 'auditor', 'mayor', 'class_treasurer')) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('finance.budget_vs_actual') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_close_month',
  $p$if not public.v2_has_role('mayor') then raise exception 'Only the Mayor can close a month'$p$,
  $p$if not public.v2_can('month.close') then raise exception 'Only the Mayor can close a month'$p$);
select pg_temp.patchfn('v2_close_period',
  $p$if not public.v2_has_role('mayor') then raise exception 'Only the Mayor can close a period'$p$,
  $p$if not public.v2_can('month.close') then raise exception 'Only the Mayor can close a period'$p$);
select pg_temp.patchfn('v2_reopen_month',
  $p$if not public.v2_has_role('mayor') then raise exception 'Only the Mayor can reopen a month'$p$,
  $p$if not public.v2_can('month.close') then raise exception 'Only the Mayor can reopen a month'$p$);
select pg_temp.patchfn('v2_verify_month',
  $p$if not public.v2_has_role('auditor', 'vice_mayor', 'treasurer', 'mayor') then raise exception 'Only the Auditor, Vice Mayor, Treasurer or Mayor can verify a month'$p$,
  $p$if not public.v2_can('month.verify') then raise exception 'Only the Auditor, Vice Mayor, Treasurer or Mayor can verify a month'$p$);
select pg_temp.patchfn('v2_send_reminder',
  $p$if not public.v2_has_role('mayor', 'vice_mayor', 'treasurer', 'auditor') then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('reminders.send') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_reminder_roster',
  $p$if not public.v2_has_role('mayor', 'vice_mayor', 'treasurer', 'auditor') then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('reminders.send') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_reminder_status',
  $p$if not public.v2_has_role('mayor', 'vice_mayor', 'treasurer', 'auditor') then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('reminders.send') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_proc_figures',
  $p$if not (public.v2_is_president() or public.v2_role() in ('vp_internal', 'vp_external', 'secretary', 'treasurer')) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('procurement.view') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_proc_post',
  $p$if public.v2_role() <> 'vp_internal' then raise exception 'Only the SAILS VP Internal sends procurement updates'$p$,
  $p$if not public.v2_can('procurement.post') then raise exception 'Only the SAILS VP Internal sends procurement updates'$p$);
select pg_temp.patchfn('v2_proc_delete',
  $p$if public.v2_role() <> 'vp_internal' and not public.v2_is_president() then raise exception 'Only the SAILS VP Internal takes an update down'$p$,
  $p$if not public.v2_can('procurement.remove') then raise exception 'Only the SAILS VP Internal takes an update down'$p$);
select pg_temp.patchfn('v2_set_setting',
  $p$if not (public.v2_role() = 'treasurer' or public.v2_is_real_president()) then raise exception 'Only the SAILS Treasurer or the President can change this'$p$,
  $p$if not public.v2_can('settings.finance') then raise exception 'Only the SAILS Treasurer or the President can change this'$p$, 3);
select pg_temp.patchfn('v2_statement',
  $p$declare glob boolean := public.v2_is_president() or public.v2_role() in ('vp_internal', 'vp_external', 'treasurer', 'auditor');$p$,
  $p$declare glob boolean := public.v2_can('finance.statement_all');$p$);
select pg_temp.patchfn('v2_statement',
  $p$if not (glob or (public.v2_role() in ('class_treasurer', 'mayor') and public.v2__unit_ok(p_unit))) then$p$,
  $p$if not (glob or (public.v2_can('finance.statement_section') and public.v2__unit_ok(p_unit))) then$p$);

-- 4. Undo (commented) ------------------------------------------------------------------------------------------------------
-- delete from public.v2_role_capabilities where capability in (select code from public.v2_capabilities where code in ('budget.manage', 'budget_request.prepare', 'budget_request.decide', 'budget_request.file', 'budget_request.release_cash', 'budget_request.delete', 'liquidation.prepare', 'liquidation.decide', 'liquidation.file', 'liquidation.audit', 'liquidation.delete', 'funds_request.view', 'funds_request.answer', 'funds_request.verify', 'funds_request.witness', 'funds.overview', 'receipts.issue', 'receipts.view_requests', 'receipts.answer_request', 'classask.send', 'classask.decide_funds', 'classask.decide_other', 'classask.release', 'classask.view_all', 'classask.view_funds', 'classreport.write', 'classreport.review', 'treq.ask', 'treq.decide', 'treq.view_all', 'batch.submit', 'batch.verify', 'batch.countersign', 'batch.return', 'batch.view_all', 'charges.record', 'charges.delete', 'charges.waive', 'charges.unwaive', 'promises.manage', 'entries.record', 'entries.update', 'entries.approve', 'entries.second_approve', 'collections.confirm', 'collections.handover', 'collections.view_unconfirmed', 'finance.progress', 'finance.budget_vs_actual', 'finance.statement_all', 'finance.statement_section', 'month.close', 'month.verify', 'reminders.send', 'procurement.view', 'procurement.post', 'procurement.remove', 'settings.finance'));
-- delete from public.v2_capabilities where code in ('budget.manage', 'budget_request.prepare', 'budget_request.decide', 'budget_request.file', 'budget_request.release_cash', 'budget_request.delete', 'liquidation.prepare', 'liquidation.decide', 'liquidation.file', 'liquidation.audit', 'liquidation.delete', 'funds_request.view', 'funds_request.answer', 'funds_request.verify', 'funds_request.witness', 'funds.overview', 'receipts.issue', 'receipts.view_requests', 'receipts.answer_request', 'classask.send', 'classask.decide_funds', 'classask.decide_other', 'classask.release', 'classask.view_all', 'classask.view_funds', 'classreport.write', 'classreport.review', 'treq.ask', 'treq.decide', 'treq.view_all', 'batch.submit', 'batch.verify', 'batch.countersign', 'batch.return', 'batch.view_all', 'charges.record', 'charges.delete', 'charges.waive', 'charges.unwaive', 'promises.manage', 'entries.record', 'entries.update', 'entries.approve', 'entries.second_approve', 'collections.confirm', 'collections.handover', 'collections.view_unconfirmed', 'finance.progress', 'finance.budget_vs_actual', 'finance.statement_all', 'finance.statement_section', 'month.close', 'month.verify', 'reminders.send', 'procurement.view', 'procurement.post', 'procurement.remove', 'settings.finance');
-- Functions (needs the patchfn helper from section 3 created first):
-- select pg_temp.patchfn('v2_fbr_submit', $p$if not public.v2_can('budget_request.prepare') then raise exception 'Only the SAILS Treasurer sends a budget request'$p$, $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer sends a budget request'$p$);
-- select pg_temp.patchfn('v2_fbr_decide', $p$if not public.v2_can('budget_request.decide') then raise exception 'Only the SAILS President approves a budget request'$p$, $p$if not public.v2_is_president() then raise exception 'Only the SAILS President approves a budget request'$p$);
-- select pg_temp.patchfn('v2_fbr_file', $p$if not public.v2_can('budget_request.file') then raise exception 'Only the SAILS Secretary files a budget request'$p$, $p$if public.v2_role() is distinct from 'secretary' then raise exception 'Only the SAILS Secretary files a budget request'$p$);
-- select pg_temp.patchfn('v2_fbr_release', $p$if not public.v2_can('budget_request.release_cash') then raise exception 'Only the SAILS Treasurer records released cash'$p$, $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer records released cash'$p$);
-- select pg_temp.patchfn('v2_fbr_delete', $p$if not public.v2_can('budget_request.delete') then raise exception 'Only the SAILS President can delete a filed or approved request'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can delete a filed or approved request'$p$);
-- select pg_temp.patchfn('v2_liq_submit', $p$if not public.v2_can('liquidation.prepare') then raise exception 'Only the SAILS Treasurer prepares a liquidation report'$p$, $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer prepares a liquidation report'$p$);
-- select pg_temp.patchfn('v2_liq_decide', $p$if not public.v2_can('liquidation.decide') then raise exception 'Only the SAILS President approves a liquidation report'$p$, $p$if not public.v2_is_president() then raise exception 'Only the SAILS President approves a liquidation report'$p$);
-- select pg_temp.patchfn('v2_liq_file', $p$if not public.v2_can('liquidation.file') then raise exception 'Only the SAILS Secretary files a liquidation report'$p$, $p$if public.v2_role() is distinct from 'secretary' then raise exception 'Only the SAILS Secretary files a liquidation report'$p$);
-- select pg_temp.patchfn('v2_liq_audit', $p$if not public.v2_can('liquidation.audit') then raise exception 'Only the Auditor signs the audit report'$p$, $p$if not public.v2_has_role('auditor') then raise exception 'Only the Auditor signs the audit report'$p$);
-- select pg_temp.patchfn('v2_liq_delete', $p$if not public.v2_can('liquidation.delete') then raise exception 'Only the SAILS President can delete a liquidation report'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can delete a liquidation report'$p$);
-- select pg_temp.patchfn('v2_fund_answer', $p$if not public.v2_can('funds_request.answer') then raise exception 'Only the SAILS Treasurer answers fund transparency requests'$p$, $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer answers fund transparency requests'$p$);
-- select pg_temp.patchfn('v2_fund_verify', $p$if not public.v2_can('funds_request.verify') then raise exception 'Only the SAILS Auditor verifies fund transparency answers'$p$, $p$if public.v2_role() is distinct from 'auditor' then raise exception 'Only the SAILS Auditor verifies fund transparency answers'$p$);
-- select pg_temp.patchfn('v2_fund_witness', $p$if not public.v2_can('funds_request.witness') then raise exception 'Only the SAILS Secretary and the SAILS VP Internal witness fund transparency answers'$p$, $p$if me not in ('secretary', 'vp_internal') then raise exception 'Only the SAILS Secretary and the SAILS VP Internal witness fund transparency answers'$p$);
-- select pg_temp.patchfn('v2_funds_overview', $p$if not public.v2_can('funds.overview') then raise exception 'Not allowed'$p$, $p$if not (public.v2_is_president() or public.v2_role() in ('vp_internal', 'vp_external')) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_entry_ack', $p$if not public.v2_can('receipts.issue') then raise exception 'Only the SAILS Treasurer issues official receipts'$p$, $p$if public.v2_role() <> 'treasurer' then raise exception 'Only the SAILS Treasurer issues official receipts'$p$);
-- select pg_temp.patchfn('v2_record_answer', $p$if not public.v2_can('receipts.answer_request') then raise exception 'Only the SAILS Treasurer answers receipt and supporting document requests'$p$, $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer answers receipt and supporting document requests'$p$);
-- select pg_temp.patchfn('v2_class_ask', $p$if not public.v2_can('classask.send') then raise exception 'Only the Class Mayor sends a request up'$p$, $p$if public.v2_role() <> 'mayor' then raise exception 'Only the Class Mayor sends a request up'$p$);
-- select pg_temp.patchfn('v2_class_ask_decide', $p$if not public.v2_can(case when a.kind = 'funds' then 'classask.decide_funds' else 'classask.decide_other' end) then raise exception$p$, $p$if not public.v2_is_president() and public.v2_role() is distinct from (case when a.kind = 'funds' then 'treasurer' else 'vp_internal' end) then raise exception$p$);
-- select pg_temp.patchfn('v2_class_ask_release', $p$if not public.v2_can('classask.release') then raise exception 'Only the SAILS Treasurer records the amount released'$p$, $p$if not (public.v2_role() = 'treasurer' or public.v2_is_president()) then raise exception 'Only the SAILS Treasurer records the amount released'$p$);
-- select pg_temp.patchfn('v2_class_report_build', $p$if not public.v2_can('classreport.write') then raise exception 'Only the Class Mayor writes this report'$p$, $p$if public.v2_role() <> 'mayor' then raise exception 'Only the Class Mayor writes this report'$p$);
-- select pg_temp.patchfn('v2_class_report_review', $p$if not public.v2_can('classreport.review') then raise exception 'Only the VP Internal reviews class reports'$p$, $p$if public.v2_role() <> 'vp_internal' and not public.v2_is_president() then raise exception 'Only the VP Internal reviews class reports'$p$);
-- select pg_temp.patchfn('v2_treq_ask', $p$if not public.v2_can('treq.ask') then raise exception 'Only the Class Treasurer sends this request'$p$, $p$if public.v2_role() is distinct from 'class_treasurer' then raise exception 'Only the Class Treasurer sends this request'$p$);
-- select pg_temp.patchfn('v2_treq_decide', $p$if not public.v2_can('treq.decide') then raise exception 'Only the SAILS Treasurer decides this request'$p$, $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer decides this request'$p$);
-- select pg_temp.patchfn('v2_treq_revoke', $p$if not public.v2_can('treq.decide') then raise exception 'Only the SAILS Treasurer takes a permission back'$p$, $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer takes a permission back'$p$);
-- select pg_temp.patchfn('v2_batch_create', $p$if not public.v2_can('batch.submit') then raise exception 'Only the Class Treasurer submits a cash batch'$p$, $p$if public.v2_role() is distinct from 'class_treasurer' then raise exception 'Only the Class Treasurer submits a cash batch'$p$);
-- select pg_temp.patchfn('v2_batch_verify', $p$if not public.v2_can('batch.verify') then raise exception 'Only the SAILS Treasurer verifies a batch'$p$, $p$if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer verifies a batch'$p$);
-- select pg_temp.patchfn('v2_batch_sign', $p$if not public.v2_can('batch.countersign') then raise exception 'Only the SAILS VP Internal countersigns a batch'$p$, $p$if public.v2_role() is distinct from 'vp_internal' then raise exception 'Only the SAILS VP Internal countersigns a batch'$p$);
-- select pg_temp.patchfn('v2_batch_return', $p$if not public.v2_can('batch.return') then raise exception 'Only the SAILS Treasurer or the SAILS VP Internal sends a batch back'$p$, $p$if public.v2_role() not in ('treasurer', 'vp_internal') then raise exception 'Only the SAILS Treasurer or the SAILS VP Internal sends a batch back'$p$);
-- select pg_temp.patchfn('v2_waive_charge', $p$if not public.v2_can('charges.waive') then raise exception 'Only the Mayor or Vice Mayor can excuse a student'$p$, $p$if not public.v2_has_role('mayor', 'vice_mayor') then raise exception 'Only the Mayor or Vice Mayor can excuse a student'$p$);
-- select pg_temp.patchfn('v2_unwaive_charge', $p$if not public.v2_can('charges.unwaive') then raise exception 'Only the Mayor can undo an excuse'$p$, $p$if not public.v2_has_role('mayor') then raise exception 'Only the Mayor can undo an excuse'$p$);
-- select pg_temp.patchfn('v2_approve_entry', $p$if not public.v2_can('entries.second_approve') then raise exception 'Not allowed'$p$, $p$if r not in ('mayor', 'vp_internal', 'vp_external', 'secretary', 'treasurer') then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_approve_entry', $p$elsif not public.v2_can('entries.approve') then raise exception 'Only the Mayor can approve this entry'$p$, $p$elsif r <> 'mayor' then raise exception 'Only the Mayor can approve this entry'$p$);
-- select pg_temp.patchfn('v2_entries_before', $p$elsif not public.v2_can('entries.approve') then raise exception 'Only the Mayor can approve entries'$p$, $p$elsif r is distinct from 'mayor' then raise exception 'Only the Mayor can approve entries'$p$);
-- select pg_temp.patchfn('v2_confirm_collections', $p$if not public.v2_can('collections.confirm') then raise exception 'Only the SAILS Treasurer confirms collections'$p$, $p$if public.v2_role() <> 'treasurer' then raise exception 'Only the SAILS Treasurer confirms collections'$p$);
-- select pg_temp.patchfn('v2_handover', $p$if not public.v2_can('collections.handover') then raise exception 'Only the Class Treasurer hands over collections'$p$, $p$if public.v2_role() <> 'class_treasurer' then raise exception 'Only the Class Treasurer hands over collections'$p$);
-- select pg_temp.patchfn('v2_unconfirmed', $p$if not public.v2_can('collections.view_unconfirmed') then raise exception 'Not allowed'$p$, $p$if public.v2_role() not in ('mayor', 'class_treasurer', 'treasurer', 'auditor') and not public.v2_is_president() then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_progress_figures', $p$if not public.v2_can('finance.progress') then raise exception 'Not allowed'$p$, $p$if public.v2_role() not in ('mayor', 'class_treasurer', 'treasurer', 'vp_internal') and not public.v2_is_president() then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_budget_vs_actual', $p$if not public.v2_can('finance.budget_vs_actual') then raise exception 'Not allowed'$p$, $p$if not (public.v2_is_president() or public.v2_role() in ('vp_internal', 'vp_external', 'treasurer', 'auditor', 'mayor', 'class_treasurer')) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_close_month', $p$if not public.v2_can('month.close') then raise exception 'Only the Mayor can close a month'$p$, $p$if not public.v2_has_role('mayor') then raise exception 'Only the Mayor can close a month'$p$);
-- select pg_temp.patchfn('v2_close_period', $p$if not public.v2_can('month.close') then raise exception 'Only the Mayor can close a period'$p$, $p$if not public.v2_has_role('mayor') then raise exception 'Only the Mayor can close a period'$p$);
-- select pg_temp.patchfn('v2_reopen_month', $p$if not public.v2_can('month.close') then raise exception 'Only the Mayor can reopen a month'$p$, $p$if not public.v2_has_role('mayor') then raise exception 'Only the Mayor can reopen a month'$p$);
-- select pg_temp.patchfn('v2_verify_month', $p$if not public.v2_can('month.verify') then raise exception 'Only the Auditor, Vice Mayor, Treasurer or Mayor can verify a month'$p$, $p$if not public.v2_has_role('auditor', 'vice_mayor', 'treasurer', 'mayor') then raise exception 'Only the Auditor, Vice Mayor, Treasurer or Mayor can verify a month'$p$);
-- select pg_temp.patchfn('v2_send_reminder', $p$if not public.v2_can('reminders.send') then raise exception 'Not allowed'$p$, $p$if not public.v2_has_role('mayor', 'vice_mayor', 'treasurer', 'auditor') then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_reminder_roster', $p$if not public.v2_can('reminders.send') then raise exception 'Not allowed'$p$, $p$if not public.v2_has_role('mayor', 'vice_mayor', 'treasurer', 'auditor') then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_reminder_status', $p$if not public.v2_can('reminders.send') then raise exception 'Not allowed'$p$, $p$if not public.v2_has_role('mayor', 'vice_mayor', 'treasurer', 'auditor') then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_proc_figures', $p$if not public.v2_can('procurement.view') then raise exception 'Not allowed'$p$, $p$if not (public.v2_is_president() or public.v2_role() in ('vp_internal', 'vp_external', 'secretary', 'treasurer')) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_proc_post', $p$if not public.v2_can('procurement.post') then raise exception 'Only the SAILS VP Internal sends procurement updates'$p$, $p$if public.v2_role() <> 'vp_internal' then raise exception 'Only the SAILS VP Internal sends procurement updates'$p$);
-- select pg_temp.patchfn('v2_proc_delete', $p$if not public.v2_can('procurement.remove') then raise exception 'Only the SAILS VP Internal takes an update down'$p$, $p$if public.v2_role() <> 'vp_internal' and not public.v2_is_president() then raise exception 'Only the SAILS VP Internal takes an update down'$p$);
-- select pg_temp.patchfn('v2_set_setting', $p$if not public.v2_can('settings.finance') then raise exception 'Only the SAILS Treasurer or the President can change this'$p$, $p$if not (public.v2_role() = 'treasurer' or public.v2_is_real_president()) then raise exception 'Only the SAILS Treasurer or the President can change this'$p$, 3);
-- select pg_temp.patchfn('v2_statement', $p$declare glob boolean := public.v2_can('finance.statement_all');$p$, $p$declare glob boolean := public.v2_is_president() or public.v2_role() in ('vp_internal', 'vp_external', 'treasurer', 'auditor');$p$);
-- select pg_temp.patchfn('v2_statement', $p$if not (glob or (public.v2_can('finance.statement_section') and public.v2__unit_ok(p_unit))) then$p$, $p$if not (glob or (public.v2_role() in ('class_treasurer', 'mayor') and public.v2__unit_ok(p_unit))) then$p$);
-- Old policies (as read from the live database on 22 Dec 2026):
-- alter policy batches_read on public.v2_batches using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal'::text, 'treasurer'::text, 'auditor'::text])) OR ((v2_role() = ANY (ARRAY['class_treasurer'::text, 'mayor'::text])) AND v2__unit_ok(unit_id)))) ;
-- alter policy fbr_delete on public.v2_budget_requests using (((v2_role() = 'treasurer'::text) AND (status = ANY (ARRAY['draft'::text, 'returned'::text])))) ;
-- alter policy fbr_insert on public.v2_budget_requests with check (((v2_role() = 'treasurer'::text) AND (status = 'draft'::text)));
-- alter policy fbr_update on public.v2_budget_requests using (((v2_role() = 'treasurer'::text) AND (status = ANY (ARRAY['draft'::text, 'returned'::text])))) with check (((v2_role() = 'treasurer'::text) AND (status = ANY (ARRAY['draft'::text, 'returned'::text]))));
-- alter policy budgets_all on public.v2_budgets using (((v2_role() = 'treasurer'::text) OR v2_is_real_president())) with check (((v2_role() = 'treasurer'::text) OR v2_is_real_president()));
-- alter policy charges_write_del on public.v2_charges using ((v2_has_role(VARIADIC ARRAY['mayor'::text, 'treasurer'::text]) AND v2__unit_ok(unit_id))) ;
-- alter policy charges_write_ins on public.v2_charges with check ((v2_has_role(VARIADIC ARRAY['treasurer'::text]) AND v2__unit_ok(unit_id)));
-- alter policy charges_write_upd on public.v2_charges using ((v2_has_role(VARIADIC ARRAY['treasurer'::text]) AND v2__unit_ok(unit_id))) with check ((v2_has_role(VARIADIC ARRAY['treasurer'::text]) AND v2__unit_ok(unit_id)));
-- alter policy caphotos_ins on public.v2_class_ask_photos with check (((by_id = ( SELECT auth.uid() AS uid)) AND ((v2_role() = 'vp_internal'::text) OR v2_is_president())));
-- alter policy caphotos_read on public.v2_class_ask_photos using ((EXISTS ( SELECT 1 FROM v2_class_asks a WHERE ((a.id = v2_class_ask_photos.ask_id) AND ((a.from_id = ( SELECT auth.uid() AS uid)) OR (v2_role() = 'vp_internal'::text) OR v2_is_president() OR ((a.kind = 'funds'::text) AND (v2_role() = 'treasurer'::text))))))) ;
-- alter policy casks_read on public.v2_class_asks using (((from_id = auth.uid()) OR (v2_role() = 'vp_internal'::text) OR v2_is_president() OR ((kind = 'funds'::text) AND (v2_role() = 'treasurer'::text)))) ;
-- alter policy creport_read on public.v2_class_reports using (((mayor_id = auth.uid()) OR (v2_role() = 'vp_internal'::text) OR v2_is_president())) ;
-- alter policy entries_insert on public.v2_entries with check (((v2_role() = 'class_treasurer'::text) AND v2__unit_ok(unit_id)));
-- alter policy entries_update on public.v2_entries using ((v2_has_role(VARIADIC ARRAY['mayor'::text, 'treasurer'::text]) AND v2__unit_ok(unit_id))) with check ((v2_has_role(VARIADIC ARRAY['mayor'::text, 'treasurer'::text]) AND v2__unit_ok(unit_id)));
-- alter policy fund_requests_read on public.v2_fund_requests using ((v2_role() = ANY (ARRAY['treasurer'::text, 'auditor'::text, 'secretary'::text, 'vp_internal'::text, 'sails_president'::text]))) ;
-- alter policy proc_read on public.v2_procurement using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal'::text, 'vp_external'::text, 'secretary'::text, 'treasurer'::text])))) ;
-- alter policy procphotos_del on public.v2_procurement_photos using ((v2_role() = 'vp_internal'::text)) ;
-- alter policy procphotos_ins on public.v2_procurement_photos with check ((v2_role() = 'vp_internal'::text));
-- alter policy procphotos_read on public.v2_procurement_photos using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal'::text, 'vp_external'::text, 'secretary'::text, 'treasurer'::text])))) ;
-- alter policy promises_all on public.v2_promises using ((v2_has_role(VARIADIC ARRAY['mayor'::text, 'treasurer'::text]) AND v2__unit_ok(unit_id))) with check ((v2_has_role(VARIADIC ARRAY['mayor'::text, 'treasurer'::text]) AND v2__unit_ok(unit_id)));
-- alter policy record_requests_read on public.v2_record_requests using ((((to_role = 'secretary'::text) AND v2_can('records.requests_view'::text)) OR ((to_role = 'treasurer'::text) AND (v2_role() = ANY (ARRAY['treasurer'::text, 'auditor'::text]))))) ;
-- alter policy v2_reminders_read on public.v2_reminders using ((v2_has_role(VARIADIC ARRAY['mayor'::text, 'vice_mayor'::text, 'treasurer'::text, 'auditor'::text]) AND v2__unit_ok(( SELECT c.unit_id FROM v2_charges c WHERE (c.id = v2_reminders.charge_id))))) ;
-- alter policy treq_read on public.v2_treasury_requests using ((v2_is_president() OR (v2_role() = ANY (ARRAY['treasurer'::text, 'auditor'::text, 'vp_internal'::text])) OR ((v2_role() = ANY (ARRAY['class_treasurer'::text, 'mayor'::text])) AND v2__unit_ok(unit_id)))) ;

-- ---- end copy ----
select pg_temp.snap('after');
select pg_temp.deputy_run('after_dep_vpi', 'vp_internal');
select pg_temp.deputy_run('after_dep_gm', 'general_marshal');
create temp table eqdef(cap text, old_rule text);
insert into eqdef values
  ($q$budget.manage$q$, $q$public.v2_role() = 'treasurer' or public.v2_is_real_president()$q$),
  ($q$budget_request.prepare$q$, $q$public.v2_role() = 'treasurer'$q$),
  ($q$budget_request.decide$q$, $q$public.v2_is_president()$q$),
  ($q$budget_request.file$q$, $q$public.v2_role() = 'secretary'$q$),
  ($q$budget_request.release_cash$q$, $q$public.v2_role() = 'treasurer'$q$),
  ($q$budget_request.delete$q$, $q$public.v2_is_real_president()$q$),
  ($q$liquidation.prepare$q$, $q$public.v2_role() = 'treasurer'$q$),
  ($q$liquidation.decide$q$, $q$public.v2_is_president()$q$),
  ($q$liquidation.file$q$, $q$public.v2_role() = 'secretary'$q$),
  ($q$liquidation.audit$q$, $q$public.v2_has_role('auditor')$q$),
  ($q$liquidation.delete$q$, $q$public.v2_is_real_president()$q$),
  ($q$funds_request.view$q$, $q$public.v2_role() = any (array['treasurer','auditor','secretary','vp_internal','sails_president'])$q$),
  ($q$funds_request.answer$q$, $q$public.v2_role() = 'treasurer'$q$),
  ($q$funds_request.verify$q$, $q$public.v2_role() = 'auditor'$q$),
  ($q$funds_request.witness$q$, $q$public.v2_role() in ('secretary','vp_internal')$q$),
  ($q$funds.overview$q$, $q$public.v2_is_president() or public.v2_role() in ('vp_internal','vp_external')$q$),
  ($q$receipts.issue$q$, $q$public.v2_role() = 'treasurer'$q$),
  ($q$receipts.view_requests$q$, $q$public.v2_role() = any (array['treasurer','auditor'])$q$),
  ($q$receipts.answer_request$q$, $q$public.v2_role() = 'treasurer'$q$),
  ($q$classask.send$q$, $q$public.v2_role() = 'mayor'$q$),
  ($q$classask.decide_funds$q$, $q$public.v2_is_president() or public.v2_role() = 'treasurer'$q$),
  ($q$classask.decide_other$q$, $q$public.v2_is_president() or public.v2_role() = 'vp_internal'$q$),
  ($q$classask.release$q$, $q$public.v2_role() = 'treasurer' or public.v2_is_president()$q$),
  ($q$classask.view_all$q$, $q$public.v2_role() = 'vp_internal' or public.v2_is_president()$q$),
  ($q$classask.view_funds$q$, $q$public.v2_role() = 'treasurer'$q$),
  ($q$classreport.write$q$, $q$public.v2_role() = 'mayor'$q$),
  ($q$classreport.review$q$, $q$public.v2_role() = 'vp_internal' or public.v2_is_president()$q$),
  ($q$treq.ask$q$, $q$public.v2_role() = 'class_treasurer'$q$),
  ($q$treq.decide$q$, $q$public.v2_role() = 'treasurer'$q$),
  ($q$treq.view_all$q$, $q$public.v2_is_president() or public.v2_role() = any (array['treasurer','auditor','vp_internal'])$q$),
  ($q$batch.submit$q$, $q$public.v2_role() = 'class_treasurer'$q$),
  ($q$batch.verify$q$, $q$public.v2_role() = 'treasurer'$q$),
  ($q$batch.countersign$q$, $q$public.v2_role() = 'vp_internal'$q$),
  ($q$batch.return$q$, $q$public.v2_role() in ('treasurer','vp_internal')$q$),
  ($q$batch.view_all$q$, $q$public.v2_is_president() or public.v2_role() = any (array['vp_internal','treasurer','auditor'])$q$),
  ($q$charges.record$q$, $q$public.v2_has_role('treasurer')$q$),
  ($q$charges.delete$q$, $q$public.v2_has_role('mayor','treasurer')$q$),
  ($q$charges.waive$q$, $q$public.v2_has_role('mayor','vice_mayor')$q$),
  ($q$charges.unwaive$q$, $q$public.v2_has_role('mayor')$q$),
  ($q$promises.manage$q$, $q$public.v2_has_role('mayor','treasurer')$q$),
  ($q$entries.record$q$, $q$public.v2_role() = 'class_treasurer'$q$),
  ($q$entries.update$q$, $q$public.v2_has_role('mayor','treasurer')$q$),
  ($q$entries.approve$q$, $q$public.v2_role() = 'mayor'$q$),
  ($q$entries.second_approve$q$, $q$public.v2_role() in ('mayor','vp_internal','vp_external','secretary','treasurer')$q$),
  ($q$collections.confirm$q$, $q$public.v2_role() = 'treasurer'$q$),
  ($q$collections.handover$q$, $q$public.v2_role() = 'class_treasurer'$q$),
  ($q$collections.view_unconfirmed$q$, $q$public.v2_role() in ('mayor','class_treasurer','treasurer','auditor') or public.v2_is_president()$q$),
  ($q$finance.progress$q$, $q$public.v2_role() in ('mayor','class_treasurer','treasurer','vp_internal') or public.v2_is_president()$q$),
  ($q$finance.budget_vs_actual$q$, $q$public.v2_is_president() or public.v2_role() in ('vp_internal','vp_external','treasurer','auditor','mayor','class_treasurer')$q$),
  ($q$finance.statement_all$q$, $q$public.v2_is_president() or public.v2_role() in ('vp_internal','vp_external','treasurer','auditor')$q$),
  ($q$finance.statement_section$q$, $q$public.v2_role() in ('class_treasurer','mayor')$q$),
  ($q$month.close$q$, $q$public.v2_has_role('mayor')$q$),
  ($q$month.verify$q$, $q$public.v2_has_role('auditor','vice_mayor','treasurer','mayor')$q$),
  ($q$reminders.send$q$, $q$public.v2_has_role('mayor','vice_mayor','treasurer','auditor')$q$),
  ($q$procurement.view$q$, $q$public.v2_is_president() or public.v2_role() in ('vp_internal','vp_external','secretary','treasurer')$q$),
  ($q$procurement.post$q$, $q$public.v2_role() = 'vp_internal'$q$),
  ($q$procurement.remove$q$, $q$public.v2_role() = 'vp_internal' or public.v2_is_president()$q$),
  ($q$settings.finance$q$, $q$public.v2_role() = 'treasurer' or public.v2_is_real_president()$q$);
create function pg_temp.equiv(p_dep text) returns void language plpgsql as $f$
declare a record; d record; jid uuid := (select user_id from acct where role = 'sails_president' and not temp limit 1); got boolean; want boolean; tag text := coalesce('deputy ' || p_dep || ': ', '');
begin
  if p_dep is not null then
    perform set_config('request.jwt.claim.sub', jid::text, true);
    perform public.v2_deputy_set((select user_id from acct where role = p_dep and not temp limit 1), current_date, current_date + 3);
  end if;
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    for d in select * from eqdef loop
      got := coalesce(public.v2_can(d.cap), false);
      execute 'select coalesce((' || d.old_rule || '), false)' into want;
      insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', d.cap, got, want);
    end loop;
  end loop;
  if p_dep is not null then
    perform set_config('request.jwt.claim.sub', jid::text, true);
    perform public.v2_deputy_revoke();
  end if;
end $f$;

select pg_temp.equiv(null);
select pg_temp.equiv('vp_internal');
select pg_temp.equiv('general_marshal');
do $c$
declare diffs text; neq int; teq int; ncomp int; nd int;
begin
  select count(*), count(*) filter (where got is distinct from want) into teq, neq from eqres;
  select string_agg(format('%s | %s: v2_can=%s old rule=%s', cap, who, got, want), E'\n') into diffs from eqres where got is distinct from want;
  select count(*) into ncomp from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') where b.phase like 'before%';
  select count(*) into nd from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') where b.phase like 'before%' and b.outcome is distinct from c.outcome;
  raise exception E'SEEDS: asks=%, fund request=%\n'
    'EQUIVALENCE: % comparisons, % differ\n%\n\nBEFORE -> AFTER: % comparisons, % differ\n%',
    (select n_ask from seedinfo), (select n_fr from seedinfo), teq, neq, coalesce(diffs, '(none)'), ncomp, nd,
    coalesce((select string_agg(format('[%s] %s (%s) %s: %s -> %s', b.phase, coalesce(a.role, 'no role'), a.label, b.probe, b.outcome, c.outcome), E'\n' order by b.phase, a.role nulls first, a.label, b.probe)
      from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') join acct a on a.user_id = b.user_id
      where b.phase like 'before%' and b.outcome is distinct from c.outcome), '(none)');
end $c$;
