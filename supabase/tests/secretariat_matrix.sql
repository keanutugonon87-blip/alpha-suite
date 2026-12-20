-- Before/after and equivalence check for v107 (Secretariat on capabilities). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception,
-- so nothing is saved. Read the result from the error text.
--  1. EQUIVALENCE: v2_can(capability) against the old rule written as SQL, for every real account, a temporary account for each role that has none, one
--     with no role; plain, and with the VP Internal or the General Marshal named as deputy.
--  2. BEFORE/AFTER functions: the 34 functions are called with harmless arguments (each attempt is undone). "blocked" = stopped at its own permission check.
--     A seeded SAILS-Secretary request, a seeded SAILS-Treasurer request and (if the table allows) a seeded student-access row let the two "answer" functions and
--     v2_access_decide reach their permission check.
--  3. BEFORE/AFTER reads: rows each account can see in 10 tables. 4. BEFORE/AFTER writes: five insert/update probes under row security.
-- Expected differences: accounts with no role (and the stale PIO) on the 14 functions listed in the header of v107 (now blocked). Anything else is a bug.
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table eqres(who text, cap text, got boolean, want boolean);
do $s$
declare r text; uid uuid; mid uuid;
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
  select id into mid from public.v2_members limit 1;
  begin insert into public.v2_record_requests(member_id, requester_name, title, to_role) values (mid, 'zz', 'zz secretary request', 'secretary'); exception when others then raise notice 'seed secretary request failed: %', sqlerrm; end;
  begin insert into public.v2_record_requests(member_id, requester_name, title, to_role) values (mid, 'zz', 'zz treasurer request', 'treasurer'); exception when others then raise notice 'seed treasurer request failed: %', sqlerrm; end;
  begin if not exists (select 1 from public.v2_access) then insert into public.v2_access(member_id) values (mid); end if; exception when others then raise notice 'seed access failed: %', sqlerrm; end;
  begin insert into public.v2_announcements(title, body) values ('zz seed', 'zz'); exception when others then null; end;
  begin insert into public.v2_faq(question, answer) values ('zz seed', 'zz'); exception when others then null; end;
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
declare a record; t text;
begin
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    insert into res values (p, a.user_id, 'fn: access list', pg_temp.try($q$select public.v2_access_list()$q$));
    insert into res values (p, a.user_id, 'fn: access decide (seeded request)', pg_temp.try($q$select public.v2_access_decide((select member_id from public.v2_access limit 1), true, null)$q$));
    insert into res values (p, a.user_id, 'fn: announce post', pg_temp.try($q$select public.v2_announce_post(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: archive appeal', pg_temp.try($q$select public.v2_archive_appeal(gen_random_uuid(), 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: archive appeal answer', pg_temp.try($q$select public.v2_archive_appeal_resolve(gen_random_uuid(), 'zz')$q$));
    insert into res values (p, a.user_id, 'fn: archive decide', pg_temp.try($q$select public.v2_archive_decide(gen_random_uuid(), true, null)$q$));
    insert into res values (p, a.user_id, 'fn: archive delete', pg_temp.try($q$select public.v2_archive_delete(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: archive history', pg_temp.try($q$select public.v2_archive_history(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: archive review', pg_temp.try($q$select public.v2_archive_review(gen_random_uuid(), true, null)$q$));
    insert into res values (p, a.user_id, 'fn: archive save', pg_temp.try($q$select public.v2_archive_save(null, 'zz', 'zz', null, null, null)$q$));
    insert into res values (p, a.user_id, 'fn: archive submit', pg_temp.try($q$select public.v2_archive_submit(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: calendar conflicts', pg_temp.try($q$select public.v2_coa_conflicts()$q$));
    insert into res values (p, a.user_id, 'fn: calendar decide', pg_temp.try($q$select public.v2_coa_decide(gen_random_uuid(), 'approve', null)$q$));
    insert into res values (p, a.user_id, 'fn: calendar save', pg_temp.try($q$select public.v2_coa_save(null, 'zz', null, null, null, null, null, null, null)$q$));
    insert into res values (p, a.user_id, 'fn: calendar submit', pg_temp.try($q$select public.v2_coa_submit(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: record approve', pg_temp.try($q$select public.v2_doc_approve(gen_random_uuid(), true, null)$q$));
    insert into res values (p, a.user_id, 'fn: record classify', pg_temp.try($q$select public.v2_doc_classify(gen_random_uuid(), 'public')$q$));
    insert into res values (p, a.user_id, 'fn: record delete', pg_temp.try($q$select public.v2_doc_delete(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: record file add', pg_temp.try($q$select public.v2_doc_file_add(gen_random_uuid(), 'zz', 'zz', 1, 'text/plain')$q$));
    insert into res values (p, a.user_id, 'fn: record file remove', pg_temp.try($q$select public.v2_doc_file_remove(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: record publish', pg_temp.try($q$select public.v2_doc_publish(gen_random_uuid(), true)$q$));
    insert into res values (p, a.user_id, 'fn: record review', pg_temp.try($q$select public.v2_doc_review(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: record save', pg_temp.try($q$select public.v2_doc_save(null, 'z', 'other', 'drafting', null, null, null)$q$));
    insert into res values (p, a.user_id, 'fn: documents list', pg_temp.try($q$select public.v2_docs_list()$q$));
    insert into res values (p, a.user_id, 'fn: drive status', pg_temp.try($q$select public.v2_drive_status()$q$));
    insert into res values (p, a.user_id, 'fn: folder delete', pg_temp.try($q$select public.v2_folder_delete(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: folder save', pg_temp.try($q$select public.v2_folder_save(null, 'z')$q$));
    insert into res values (p, a.user_id, 'fn: receipt overview', pg_temp.try($q$select public.v2_receipt_overview()$q$));
    insert into res values (p, a.user_id, 'fn: answer a Secretary request', pg_temp.try($q$select public.v2_record_answer((select id from public.v2_record_requests where to_role = 'secretary' and status = 'open' limit 1), true, null)$q$));
    insert into res values (p, a.user_id, 'fn: answer a Treasurer request', pg_temp.try($q$select public.v2_record_answer((select id from public.v2_record_requests where to_role = 'treasurer' and status = 'open' limit 1), true, null)$q$));
    insert into res values (p, a.user_id, 'fn: request log', pg_temp.try($q$select public.v2_request_log()$q$));
    insert into res values (p, a.user_id, 'fn: trash empty', pg_temp.try($q$select public.v2_trash_delete(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: trash remove', pg_temp.try($q$select public.v2_trash_remove('zz', gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: trash restore', pg_temp.try($q$select public.v2_trash_restore(gen_random_uuid())$q$));
    for t in select unnest(array['v2_access','v2_archive','v2_archive_appeals','v2_coa','v2_desk_receipts','v2_faq','v2_office_records','v2_record_requests','v2_trash','v2_announcements']) loop insert into res values (p, a.user_id, 'read: ' || t, pg_temp.rd(t)); end loop;
    insert into res values (p, a.user_id, 'write: announcement insert', pg_temp.wprobe($q$insert into public.v2_announcements(title, body) values ('zz', 'zz')$q$));
    insert into res values (p, a.user_id, 'write: announcement update', pg_temp.wprobe($q$update public.v2_announcements set title = title$q$));
    insert into res values (p, a.user_id, 'write: faq insert', pg_temp.wprobe($q$insert into public.v2_faq(question, answer) values ('zz', 'zz')$q$));
    insert into res values (p, a.user_id, 'write: faq update', pg_temp.wprobe($q$update public.v2_faq set question = question$q$));
    insert into res values (p, a.user_id, 'write: desk receipt (own)', pg_temp.wprobe($q$insert into public.v2_desk_receipts(user_id, src, src_id) values (auth.uid(), 'agenda', gen_random_uuid())$q$));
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
-- ---- copy of supabase/v107_secretariat_capabilities.sql ----
-- v107: Phase 2b, module 2 (Secretariat: archive, records, folders, trash, calendar, access requests, desk receipts, announcements, FAQ) moves onto
-- the capability layer, plus the module-1 leftover v2_excuse_guard. DRAFT, NOT APPLIED. Written 21 Dec 2026 from the live definitions.
-- The capability list is the one in docs/PHASE2B_REMAINING_MODULES.md (module 2) that the owner approved on 19 Dec 2026.
-- Intent: nobody gains or loses anything, EXCEPT:
--   1. Fourteen functions that skipped their check for an account whose role resolves to nothing (a student-linked account idle over 30 days, or a signed-in
--      account with no role) now refuse it: v2_access_list, v2_announce_post, v2_archive_appeal, v2_archive_appeal_resolve, v2_archive_delete,
--      v2_archive_review, v2_archive_save, v2_archive_submit, v2_coa_conflicts, v2_docs_list, v2_drive_status, v2_receipt_overview, v2_request_log and
--      v2_record_answer (its SAILS Treasurer branch too, the one the student hard-copy request uses).
--   2. Three error messages named retired roles and now say what is true: delete a document / remove a file ("Only the SAILS Secretary ...") and the excuse
--      rule ("Only the Class Mayor or a Vice President ..."). Who may act does not change.
-- Left as it is on purpose: reads for any signed-in staff (v2_is_staff()), own-row rules, status conditions inside v2_coa_save / v2_trash_remove /
-- v2_trash_restore (they still ask v2_is_president() whether the row may be changed), v2_office_can (the kind-by-kind table for office records),
-- v2_record_request (students), the SAILS Treasurer clauses of record_requests_read and v2_record_answer (they move with Finance, v109), and the
-- President still cannot read the trash (trash.read is the Secretary only, as today; see the open question in the report).
-- Undo: the old policies and the old permission line of each function are at the end, commented out (read from the live database on 21 Dec 2026).
-- Check: supabase/tests/secretariat_matrix.sql

-- 1. The capabilities ------------------------------------------------------------------------------------------------
insert into public.v2_capabilities(code, module, label, note) values
  ('archive.read_drafts', 'archive', 'Read unpublished archive documents and appeals', 'secretary, vp_internal, president'),
  ('archive.write', 'archive', 'Write, send and delete archive drafts', 'secretary'),
  ('archive.review', 'archive', 'Review an archive document', 'vp_internal'),
  ('archive.decide', 'archive', 'Decide on an archive document', 'president'),
  ('archive.appeal', 'archive', 'Send an appeal on an archive document', 'class_secretary'),
  ('archive.answer_appeal', 'archive', 'Answer an archive appeal', 'secretary, vp_internal, president'),
  ('records.edit', 'records', 'Save a record and add files', 'secretary, vp_internal, vp_external'),
  ('records.manage', 'records', 'Send a record for approval, delete a record, remove a file', 'secretary'),
  ('records.approve', 'records', 'Approve a record', 'vp_internal'),
  ('records.classify', 'records', 'Classify a record public or confidential', 'auditor'),
  ('records.publish', 'records', 'Post a classified record', 'pio'),
  ('records.read_confidential', 'records', 'Read confidential office records', 'secretary, auditor'),
  ('records.delete_approved', 'records', 'Delete an approved record', 'president'),
  ('records.drive_view', 'records', 'See the document list and the Drive link', 'secretary, sails_president'),
  ('records.requests_view', 'records', 'See the record requests addressed to the Secretary', 'secretary, auditor'),
  ('records.answer_request', 'records', 'Answer a record request addressed to the Secretary', 'secretary, sails_president'),
  ('folders.manage', 'folders', 'Make and delete folders', 'secretary, sails_president'),
  ('trash.read', 'trash', 'Read the trash', 'secretary'),
  ('trash.manage', 'trash', 'Restore, remove and empty the trash', 'secretary, president'),
  ('calendar.edit', 'calendar', 'Write and send calendar activities', 'secretary, president'),
  ('calendar.decide', 'calendar', 'Decide on a calendar activity', 'president'),
  ('calendar.see_pending', 'calendar', 'See calendar activities that are not yet approved', 'president, vp_internal, vp_external, auditor'),
  ('calendar.conflicts', 'calendar', 'See calendar conflicts', 'president, vp_internal, vp_external'),
  ('access.view', 'access', 'See student access requests and the request log', 'secretary, vp_internal, president'),
  ('access.decide_vp', 'access', 'Decide student access (VP Internal step)', 'vp_internal'),
  ('access.decide_president', 'access', 'Decide student access (President step)', 'president'),
  ('desk.file_receipt', 'desk', 'File a desk receipt', 'mayor'),
  ('desk.view_all', 'desk', 'See all desk receipts and the receipt overview', 'secretary, vp_internal, president'),
  ('announcements.manage', 'announcements', 'Write and remove announcements', 'pio, secretary, vp_internal, vp_external, president'),
  ('announcements.send', 'announcements', 'Send an announcement as a notice', 'pio, sails_president'),
  ('faq.manage', 'faq', 'Write the FAQ', 'secretary, vp_internal, vp_external, president'),
  ('discipline.decide_excuse', 'discipline', 'Accept or reject a violation excuse', 'mayor, vp_internal, vp_external');

insert into public.v2_role_capabilities(role, capability) values
  ('secretary','archive.read_drafts'), ('vp_internal','archive.read_drafts'), ('president','archive.read_drafts'), ('secretary','archive.write'),
  ('vp_internal','archive.review'), ('president','archive.decide'), ('class_secretary','archive.appeal'), ('secretary','archive.answer_appeal'),
  ('vp_internal','archive.answer_appeal'), ('president','archive.answer_appeal'), ('secretary','records.edit'), ('vp_internal','records.edit'),
  ('vp_external','records.edit'), ('secretary','records.manage'), ('vp_internal','records.approve'), ('auditor','records.classify'),
  ('pio','records.publish'), ('secretary','records.read_confidential'), ('auditor','records.read_confidential'),
  ('president','records.delete_approved'), ('secretary','records.drive_view'), ('sails_president','records.drive_view'),
  ('secretary','records.requests_view'), ('auditor','records.requests_view'), ('secretary','records.answer_request'),
  ('sails_president','records.answer_request'), ('secretary','folders.manage'), ('sails_president','folders.manage'), ('secretary','trash.read'),
  ('secretary','trash.manage'), ('president','trash.manage'), ('secretary','calendar.edit'), ('president','calendar.edit'),
  ('president','calendar.decide'), ('president','calendar.see_pending'), ('vp_internal','calendar.see_pending'),
  ('vp_external','calendar.see_pending'), ('auditor','calendar.see_pending'), ('president','calendar.conflicts'), ('vp_internal','calendar.conflicts'),
  ('vp_external','calendar.conflicts'), ('secretary','access.view'), ('vp_internal','access.view'), ('president','access.view'),
  ('vp_internal','access.decide_vp'), ('president','access.decide_president'), ('mayor','desk.file_receipt'), ('secretary','desk.view_all'),
  ('vp_internal','desk.view_all'), ('president','desk.view_all'), ('pio','announcements.manage'), ('secretary','announcements.manage'),
  ('vp_internal','announcements.manage'), ('vp_external','announcements.manage'), ('president','announcements.manage'), ('pio','announcements.send'),
  ('sails_president','announcements.send'), ('secretary','faq.manage'), ('vp_internal','faq.manage'), ('vp_external','faq.manage'),
  ('president','faq.manage'), ('mayor','discipline.decide_excuse'), ('vp_internal','discipline.decide_excuse'),
  ('vp_external','discipline.decide_excuse');

-- 2. Policies (same command and roles; only the role part of the condition changes) -------------------------------------
alter policy access_read on public.v2_access using (public.v2_can('access.view'));
alter policy archive_read on public.v2_archive using ((status = 'published' and public.v2_is_staff()) or public.v2_can('archive.read_drafts'));
alter policy appeals_read on public.v2_archive_appeals using (by_id = (select auth.uid()) or public.v2_can('archive.read_drafts'));
alter policy coa_read on public.v2_coa using ((public.v2_is_staff() and status = any (array['approved', 'cancelled'])) or created_by = auth.uid() or public.v2_can('calendar.see_pending'));
alter policy receipts_add on public.v2_desk_receipts with check (user_id = (select auth.uid()) and public.v2_can('desk.file_receipt'));
alter policy receipts_read on public.v2_desk_receipts using (user_id = (select auth.uid()) or public.v2_can('desk.view_all'));
alter policy faq_write on public.v2_faq using (public.v2_can('faq.manage')) with check (public.v2_can('faq.manage'));
alter policy office_read on public.v2_office_records using (public.v2_is_staff() and (not confidential or public.v2_can('records.read_confidential')));
alter policy record_requests_read on public.v2_record_requests using ((to_role = 'secretary' and public.v2_can('records.requests_view')) or (to_role = 'treasurer' and public.v2_role() = any (array['treasurer', 'auditor'])));
alter policy trash_read on public.v2_trash using (public.v2_can('trash.read'));
alter policy ann_write_del on public.v2_announcements using (public.v2_can('announcements.manage'));
alter policy ann_write_ins on public.v2_announcements with check (public.v2_can('announcements.manage'));
alter policy ann_write_upd on public.v2_announcements using (public.v2_can('announcements.manage')) with check (public.v2_can('announcements.manage'));

-- 3. Functions (bodies identical except the permission lines named in the header) ----------------------------------------

CREATE OR REPLACE FUNCTION public.v2_access_decide(p_member uuid, p_ok boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.v2_access; n text := nullif(btrim(coalesce(p_note, '')), ''); who text := public.v2__who(); ok boolean := coalesce(p_ok, false);
begin
  select * into a from public.v2_access where member_id = p_member for update;
  if a.member_id is null then raise exception 'No request from this student'; end if;
  if not ok and n is null then raise exception 'Say why it is declined'; end if;
  if public.v2_can('access.decide_president') then
    if ok then
      if a.status not in ('pending', 'vpi_ok') then raise exception 'This request is already decided'; end if;
      update public.v2_access set status = 'approved', pres_name = who, pres_at = now(), pres_direct = (a.status = 'pending'), deny_note = null where member_id = p_member;
    else
      if a.status = 'denied' then raise exception 'This request is already declined'; end if;
      update public.v2_access set status = 'denied', deny_note = left(n, 300), denied_by_name = who, denied_at = now() where member_id = p_member;
    end if;
  elsif public.v2_can('access.decide_vp') then
    if a.status <> 'pending' then raise exception 'This request is past your step'; end if;
    if ok then update public.v2_access set status = 'vpi_ok', vpi_name = who, vpi_at = now() where member_id = p_member;
    else update public.v2_access set status = 'denied', deny_note = left(n, 300), denied_by_name = who, denied_at = now() where member_id = p_member; end if;
  else
    raise exception 'Only the SAILS VP Internal or the SAILS President decide student access';
  end if;
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id)
  values (auth.uid(), who, case when ok then 'ACCESS_OK' else 'ACCESS_DENIED' end, 'v2_access', p_member::text);
end $function$;

CREATE OR REPLACE FUNCTION public.v2_access_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('access.view') then raise exception 'Not allowed'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(x) order by (x.status in ('pending', 'vpi_ok')) desc, x.requested_at desc), '[]'::jsonb)
    from (select a.member_id, m.full_name as name, m.student_no, m.section, a.status, a.rules_version, a.rules_at, a.requested_at,
            a.vpi_name, a.vpi_at, a.pres_name, a.pres_at, a.pres_direct, a.deny_note, a.denied_by_name, a.denied_at, a.grandfathered
          from public.v2_access a join public.v2_members m on m.id = a.member_id) x);
end $function$;

CREATE OR REPLACE FUNCTION public.v2_announce_post(p_post uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.v2_office_records; ev date; who text := public.v2__who();
begin
  if not public.v2_can('announcements.send') then raise exception 'Only the PIO sends an announcement'; end if;
  select * into r from public.v2_office_records where id = p_post and kind = 'post' for update;
  if r.id is null or coalesce(r.flags ->> 'type', '') <> 'announcement' then raise exception 'Announcement not found'; end if;
  if r.status not in ('approved', 'published') or not (r.flags ? 'approved_by') then raise exception 'The Mayor must approve this announcement first'; end if;
  if coalesce(r.flags ->> 'notice', '') = 'true' then raise exception 'This announcement was already sent as a notice'; end if;
  if r.event_id is not null then select event_date into ev from public.v2_events where id = r.event_id; end if;
  insert into public.v2_announcements (title, body, expires_on, created_by_name)
    values (left(r.title, 120), left(coalesce(r.body, ''), 600), case when ev is not null and ev >= (now() at time zone 'Asia/Manila')::date then ev + 1 else null end, who);
  update public.v2_office_records set status = 'published', flags = r.flags || jsonb_build_object('notice', true) where id = r.id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_archive_appeal(p_id uuid, p_note text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.v2_archive; n text := btrim(coalesce(p_note, '')); v record;
begin
  if not public.v2_can('archive.appeal') then raise exception 'Only a Class Secretary sends an appeal'; end if;
  if char_length(n) < 3 then raise exception 'Say what is wrong with the document'; end if;
  select * into a from public.v2_archive where id = p_id and status = 'published';
  if a.id is null then raise exception 'Document not found'; end if;
  if (select count(*) from public.v2_archive_appeals where archive_id = p_id and by_id = auth.uid() and status = 'open') >= 2 then raise exception 'You already have open appeals on this document'; end if;
  insert into public.v2_archive_appeals(archive_id, note, by_name) values (p_id, left(n, 500), public.v2__who());
  for v in select user_id from public.v2_profiles where role in ('secretary', 'vp_internal') loop
    perform public.v2__directive_push(v.user_id, 'Appeal on an archive document', a.title || ' · ' || left(n, 120));
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_archive_appeal_resolve(p_id uuid, p_reply text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare ap public.v2_archive_appeals; r text := nullif(btrim(coalesce(p_reply, '')), '');
begin
  if not public.v2_can('archive.answer_appeal') then raise exception 'Only the SAILS Secretary, VP Internal or President answers an appeal'; end if;
  select * into ap from public.v2_archive_appeals where id = p_id for update;
  if ap.id is null then raise exception 'Appeal not found'; end if;
  if ap.status <> 'open' then raise exception 'This appeal was already answered'; end if;
  if r is null then raise exception 'Write your answer'; end if;
  update public.v2_archive_appeals set status = 'resolved', reply = left(r, 500), resolved_by_name = public.v2__who(), resolved_at = now() where id = p_id;
  perform public.v2__directive_push(ap.by_id, 'Your appeal was answered', left(r, 140));
end $function$;

CREATE OR REPLACE FUNCTION public.v2_archive_decide(p_id uuid, p_ok boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.v2_archive; n text := nullif(btrim(coalesce(p_note, '')), ''); who text := public.v2__who(); ok boolean := coalesce(p_ok, false);
begin
  if not public.v2_can('archive.decide') then raise exception 'Only the SAILS President decides on archive documents'; end if;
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
end $function$;

CREATE OR REPLACE FUNCTION public.v2_archive_delete(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.v2_archive;
begin
  if not public.v2_can('archive.write') then raise exception 'Only the SAILS Secretary deletes a draft'; end if;
  select * into a from public.v2_archive where id = p_id for update;
  if a.id is null then raise exception 'Document not found'; end if;
  if a.status not in ('draft', 'returned') then raise exception 'Only a draft can be deleted'; end if;
  delete from public.v2_archive where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_archive_history(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('archive.read_drafts') then raise exception 'Not allowed'; end if;
  if not exists (select 1 from public.v2_audit where table_name = 'v2_archive' and row_id = p_id::text) then raise exception 'No history for this document'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'at', a.at, 'actor_name', a.actor_name, 'action', a.action,
      'from_status', a.old_row ->> 'status', 'to_status', a.new_row ->> 'status',
      'note', case when a.action = 'UPDATE' and (a.new_row ->> 'status') is distinct from (a.old_row ->> 'status') then a.new_row ->> 'note' end,
      'changed', case when a.action = 'UPDATE' then (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(a.new_row) k
                    where k in ('title', 'kind', 'on_date', 'body', 'link', 'ref_no') and (a.new_row -> k) is distinct from (a.old_row -> k)) else '[]'::jsonb end
    ) order by a.at)
    from public.v2_audit a where a.table_name = 'v2_archive' and a.row_id = p_id::text), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.v2_archive_review(p_id uuid, p_ok boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.v2_archive; n text := nullif(btrim(coalesce(p_note, '')), ''); who text := public.v2__who(); ok boolean := coalesce(p_ok, false); v record;
begin
  if not public.v2_can('archive.review') then raise exception 'Only the SAILS VP Internal reviews archive documents'; end if;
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
end $function$;

CREATE OR REPLACE FUNCTION public.v2_archive_save(p_id uuid, p_kind text, p_title text, p_on date, p_body text, p_link text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.v2_archive; rid uuid := p_id; pre text; n int; y text := to_char(now() at time zone 'Asia/Manila', 'YYYY');
  b text := nullif(btrim(coalesce(p_body, '')), ''); l text := nullif(btrim(coalesce(p_link, '')), '');
begin
  if not public.v2_can('archive.write') then raise exception 'Only the SAILS Secretary writes archive documents'; end if;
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
end $function$;

CREATE OR REPLACE FUNCTION public.v2_archive_submit(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.v2_archive; v record;
begin
  if not public.v2_can('archive.write') then raise exception 'Only the SAILS Secretary sends a document for review'; end if;
  select * into a from public.v2_archive where id = p_id for update;
  if a.id is null then raise exception 'Document not found'; end if;
  if a.status not in ('draft', 'returned') then raise exception 'This document was already sent'; end if;
  update public.v2_archive set status = 'review', submitted_at = now(), note = null, vpi_name = null, vpi_at = null, decided_by_name = null, decided_at = null, updated_at = now() where id = p_id;
  for v in select user_id from public.v2_profiles where role = 'vp_internal' loop
    perform public.v2__directive_push(v.user_id, 'An archive document needs your review', a.title);
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_coa_conflicts()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('calendar.conflicts') then raise exception 'Not allowed'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('a', a.title, 'a_status', a.status, 'b', b.title, 'b_status', b.status, 'on', greatest(a.starts_on, b.starts_on)) order by greatest(a.starts_on, b.starts_on))
    from public.v2_coa a join public.v2_coa b on a.id < b.id
      and a.status in ('approved', 'proposed') and b.status in ('approved', 'proposed')
      and a.starts_on <= coalesce(b.ends_on, b.starts_on) and b.starts_on <= coalesce(a.ends_on, a.starts_on)
    where greatest(a.starts_on, b.starts_on) >= (now() at time zone 'Asia/Manila')::date), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.v2_coa_decide(p_id uuid, p_action text, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.v2_coa; n text := nullif(btrim(coalesce(p_note, '')), ''); who text := public.v2__who(); owner uuid;
begin
  if not public.v2_can('calendar.decide') then raise exception 'Only the President decides on the calendar'; end if;
  select * into c from public.v2_coa where id = p_id for update;
  if c.id is null then raise exception 'Activity not found'; end if;
  owner := c.created_by;
  if p_action = 'approve' then
    if c.status <> 'proposed' then raise exception 'It is not waiting for approval'; end if;
    update public.v2_coa set status = 'approved', approved_by_name = who, approved_at = now(), return_note = null, updated_at = now() where id = p_id;
    perform public.v2__coa_push(owner, 'Activity approved', c.title || ' is on the calendar.');
  elsif p_action = 'return' then
    if c.status <> 'proposed' then raise exception 'It is not waiting for approval'; end if;
    if n is null then raise exception 'Say what to fix'; end if;
    update public.v2_coa set status = 'returned', return_note = left(n, 300), updated_at = now() where id = p_id;
    perform public.v2__coa_push(owner, 'Activity returned', c.title || ' · ' || n);
  elsif p_action = 'cancel' then
    if c.status = 'cancelled' then raise exception 'Already cancelled'; end if;
    update public.v2_coa set status = 'cancelled', return_note = left(n, 300), updated_at = now() where id = p_id;
  elsif p_action = 'reinstate' then
    if c.status <> 'cancelled' then raise exception 'It is not cancelled'; end if;
    update public.v2_coa set status = 'approved', return_note = null, approved_by_name = who, approved_at = now(), updated_at = now() where id = p_id;
  else raise exception 'Unknown action'; end if;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_coa_save(p_id uuid, p_title text, p_details text, p_category text, p_starts date, p_ends date, p_time text, p_venue text, p_minutes uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.v2_coa; mt text; rid uuid := p_id; mayor boolean := public.v2_is_president(); who text := public.v2__who();
begin
  if not public.v2_can('calendar.edit') then raise exception 'Only the Secretary or the President can change the calendar'; end if;
  if p_starts is null then raise exception 'Pick the date'; end if;
  if p_ends is not null and p_ends < p_starts then raise exception 'The end date is before the start date'; end if;
  if p_minutes is not null then
    select title into mt from public.v2_office_records where id = p_minutes and kind = 'minutes';
    if mt is null then raise exception 'Pick minutes from the Minutes list'; end if;
  end if;
  if p_id is null then
    insert into public.v2_coa(title, details, category, starts_on, ends_on, time_note, venue, minutes_id, minutes_title, status, created_by_name, approved_by_name, approved_at)
    values (btrim(p_title), nullif(btrim(coalesce(p_details, '')), ''), coalesce(nullif(p_category, ''), 'activity'), p_starts, p_ends, nullif(btrim(coalesce(p_time, '')), ''), nullif(btrim(coalesce(p_venue, '')), ''),
            p_minutes, mt, case when mayor then 'approved' else 'draft' end, who, case when mayor then who end, case when mayor then now() end)
    returning id into rid;
  else
    select * into c from public.v2_coa where id = p_id for update;
    if c.id is null then raise exception 'Activity not found'; end if;
    if not mayor and c.status not in ('draft', 'returned') then raise exception 'Only the President can change an activity that was sent or approved'; end if;
    update public.v2_coa set title = btrim(p_title), details = nullif(btrim(coalesce(p_details, '')), ''), category = coalesce(nullif(p_category, ''), 'activity'), starts_on = p_starts, ends_on = p_ends,
      time_note = nullif(btrim(coalesce(p_time, '')), ''), venue = nullif(btrim(coalesce(p_venue, '')), ''), minutes_id = p_minutes, minutes_title = coalesce(mt, case when p_minutes is null then null else minutes_title end), updated_at = now()
    where id = p_id;
  end if;
  return rid;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_coa_submit(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.v2_coa; m record;
begin
  if not public.v2_can('calendar.edit') then raise exception 'Only the Secretary sends activities for approval'; end if;
  select * into c from public.v2_coa where id = p_id for update;
  if c.id is null then raise exception 'Activity not found'; end if;
  if c.status not in ('draft', 'returned') then raise exception 'It was already sent'; end if;
  if c.minutes_id is null then raise exception 'Link the council minutes where this was decided before sending it'; end if;
  update public.v2_coa set status = 'proposed', submitted_at = now(), return_note = null, updated_at = now() where id = p_id;
  for m in select i as user_id from public.v2__president_ids() i loop
    perform public.v2__coa_push(m.user_id, 'Activity waiting for your approval', c.title || ' · ' || to_char(c.starts_on, 'Mon FMDD'));
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_doc_approve(p_id uuid, p_ok boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.v2_office_records := public.v2__doc(p_id); n text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if not public.v2_can('records.approve') then raise exception 'Only the VP Internal approves records'; end if;
  if r.flow <> 'reviewed' then raise exception 'This record is not waiting for approval'; end if;
  if not coalesce(p_ok, false) and n is null then raise exception 'Say what needs to change'; end if;
  perform set_config('app.docflow', '1', true);
  if coalesce(p_ok, false) then update public.v2_office_records set flow = 'approved', flow_note = n, approved_by_name = public.v2__who(), approved_at = now() where id = p_id;
  else update public.v2_office_records set flow = 'returned', flow_note = n, approved_by_name = null, approved_at = null where id = p_id; end if;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_doc_classify(p_id uuid, p_class text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.v2_office_records := public.v2__doc(p_id);
begin
  if not public.v2_can('records.classify') then raise exception 'Only the Auditor classifies records'; end if;
  if p_class not in ('public', 'confidential') then raise exception 'Choose public or confidential'; end if;
  if r.flow not in ('approved', 'classified', 'published') then raise exception 'The record must be approved first'; end if;
  perform set_config('app.docflow', '1', true);
  update public.v2_office_records set classification = p_class, confidential = (p_class = 'confidential'), flow = case when p_class = 'confidential' then 'classified' when r.flow = 'published' then 'published' else 'classified' end,
    classified_by_name = public.v2__who(), classified_at = now(),
    published_by_name = case when p_class = 'confidential' then null else published_by_name end, published_at = case when p_class = 'confidential' then null else published_at end where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_doc_delete(p_id uuid)
 RETURNS text[]
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare paths text[];
begin
  if not public.v2_can('records.manage') then raise exception 'Only the SAILS Secretary can delete a document'; end if;
  select coalesce(array_agg(path), '{}') into paths from public.v2_doc_files where doc_id = p_id;
  delete from public.v2_documents where id = p_id;
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id)
    values (auth.uid(), (select full_name from public.v2_profiles where user_id = auth.uid()), 'DOC_DELETE', 'v2_documents', p_id::text);
  return paths;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_doc_file_add(p_doc uuid, p_path text, p_name text, p_size bigint, p_mime text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rid uuid;
begin
  if not public.v2_can('records.edit') then raise exception 'Not allowed'; end if;
  if not exists (select 1 from public.v2_documents where id = p_doc) then raise exception 'That document no longer exists'; end if;
  if p_path is null or p_path not like (p_doc::text || '/%') then raise exception 'Bad file path'; end if;
  if (select count(*) from public.v2_doc_files where doc_id = p_doc) >= 10 then raise exception 'A document can hold up to 10 files'; end if;
  insert into public.v2_doc_files(doc_id, path, name, size, mime, uploaded_by) values (p_doc, p_path, left(btrim(p_name), 150), p_size, p_mime, auth.uid()) returning id into rid;
  update public.v2_documents set updated_at = now() where id = p_doc;
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id, new_row)
    values (auth.uid(), (select full_name from public.v2_profiles where user_id = auth.uid()), 'DOC_FILE', 'v2_doc_files', rid::text, jsonb_build_object('doc', p_doc, 'name', left(btrim(p_name), 150)));
  return rid;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_doc_file_remove(p_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pth text;
begin
  if not public.v2_can('records.manage') then raise exception 'Only the SAILS Secretary can remove a file'; end if;
  delete from public.v2_doc_files where id = p_id returning path into pth;
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id)
    values (auth.uid(), (select full_name from public.v2_profiles where user_id = auth.uid()), 'DOC_FILE_REMOVE', 'v2_doc_files', p_id::text);
  return pth;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_doc_publish(p_id uuid, p_on boolean DEFAULT true)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.v2_office_records := public.v2__doc(p_id);
begin
  if not public.v2_can('records.publish') then raise exception 'Only the PIO posts records'; end if;
  perform set_config('app.docflow', '1', true);
  if coalesce(p_on, true) then
    if r.flow <> 'classified' or r.classification <> 'public' then raise exception 'Only a record the Auditor classified as public can be posted'; end if;
    update public.v2_office_records set flow = 'published', published_by_name = public.v2__who(), published_at = now() where id = p_id;
  else
    if r.flow <> 'published' then raise exception 'This record is not posted'; end if;
    update public.v2_office_records set flow = 'classified', published_by_name = null, published_at = null where id = p_id;
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_doc_review(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.v2_office_records := public.v2__doc(p_id);
begin
  if not public.v2_can('records.manage') then raise exception 'Only the Secretary sends a record for approval'; end if;
  if r.flow not in ('draft', 'returned') then raise exception 'This record is already past review'; end if;
  perform set_config('app.docflow', '1', true);
  update public.v2_office_records set flow = 'reviewed', flow_note = null, reviewed_by_name = public.v2__who(), reviewed_at = now() where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_doc_save(p_id uuid, p_title text, p_kind text, p_status text, p_due_on date, p_note text, p_folder uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rid uuid := p_id; ttl text := btrim(coalesce(p_title, '')); nt text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if not public.v2_can('records.edit') then raise exception 'Not allowed'; end if;
  if char_length(ttl) < 2 then raise exception 'Give the document a title'; end if;
  if p_kind not in ('letter','minutes','request','form','report','other') then raise exception 'Unknown kind'; end if;
  if p_status not in ('drafting','for_signature','submitted') then raise exception 'Unknown status'; end if;
  if p_folder is not null and not exists (select 1 from public.v2_doc_folders where id = p_folder) then raise exception 'That folder no longer exists'; end if;
  if rid is null then
    insert into public.v2_documents(title, kind, status, due_on, note, folder_id, created_by, submitted_at)
      values (ttl, p_kind, p_status, p_due_on, nt, p_folder, auth.uid(), case when p_status = 'submitted' then now() end) returning id into rid;
  else
    update public.v2_documents set title = ttl, kind = p_kind, due_on = p_due_on, note = nt, folder_id = p_folder, updated_at = now(),
      submitted_at = case when p_status = 'submitted' then coalesce(submitted_at, now()) else null end, status = p_status
      where id = rid;
    if not found then raise exception 'That document no longer exists'; end if;
  end if;
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id, new_row)
    values (auth.uid(), (select full_name from public.v2_profiles where user_id = auth.uid()), 'DOC', 'v2_documents', rid::text, jsonb_build_object('title', ttl, 'status', p_status));
  return rid;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_docs_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('records.drive_view') then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'folders', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name) order by f.sort, lower(f.name)) from public.v2_doc_folders f), '[]'::jsonb),
    'docs', coalesce((select jsonb_agg(to_jsonb(d) order by (d.status = 'submitted'), d.due_on nulls last, d.created_at desc)
      from (select x.id, x.title, x.kind, x.status, x.due_on, x.note, x.folder_id, x.created_at, x.updated_at, x.submitted_at,
              coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'size', f.size, 'mime', f.mime, 'path', f.path) order by f.created_at)
                        from public.v2_doc_files f where f.doc_id = x.id), '[]'::jsonb) as files
            from public.v2_documents x where x.status <> 'submitted' or x.submitted_at > now() - interval '30 days') d), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.v2_drive_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('records.drive_view') then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'linked', exists (select 1 from public.v2_secrets where key = 'drive_refresh'),
    'email', (select convert_from(value, 'UTF8') from public.v2_secrets where key = 'drive_email'),
    'pending_folders', (select count(*) from public.v2_doc_folders where drive_folder_id is null),
    'pending_files', (select count(*) from public.v2_doc_files where drive_file_id is null),
    'failed', (select count(*) from public.v2_doc_folders where drive_error is not null) + (select count(*) from public.v2_doc_files where drive_error is not null),
    'last_sync', public.v2__setting('drive_last_sync'),
    'last_error', public.v2__setting('drive_last_error'));
end $function$;

CREATE OR REPLACE FUNCTION public.v2_excuse_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.excuse_status is distinct from old.excuse_status and new.excuse_status in ('accepted', 'rejected')
     and not public.v2_can('discipline.decide_excuse') then
    raise exception 'Only the Class Mayor or a Vice President can accept or reject an excuse';
  end if;
  if new.excuse_status = 'accepted' and old.excuse_status is distinct from 'accepted' then new.excuse_decided_at := now(); end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_folder_delete(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('folders.manage') then raise exception 'Only the Secretary or the President can manage folders'; end if;
  delete from public.v2_doc_folders where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_folder_save(p_id uuid, p_name text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rid uuid := p_id; nm text := btrim(coalesce(p_name, ''));
begin
  if not public.v2_can('folders.manage') then raise exception 'Only the Secretary or the President can manage folders'; end if;
  if char_length(nm) < 2 then raise exception 'Give the folder a name'; end if;
  if exists (select 1 from public.v2_doc_folders where lower(name) = lower(nm) and id is distinct from rid) then raise exception 'A folder with that name already exists'; end if;
  if rid is null then insert into public.v2_doc_folders(name, sort) values (nm, 100) returning id into rid;
  else update public.v2_doc_folders set name = nm where id = rid; if not found then raise exception 'That folder no longer exists'; end if; end if;
  return rid;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_office_del_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if old.flow in ('approved', 'classified', 'published') and not public.v2_can('records.delete_approved') then
    raise exception 'An approved record can only be deleted by the SAILS President';
  end if;
  return old;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_receipt_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j jsonb;
begin
  if not public.v2_can('desk.view_all') then raise exception 'Not allowed'; end if;
  select jsonb_build_object(
    'mayors', coalesce((select jsonb_agg(jsonb_build_object('user_id', user_id, 'name', full_name) order by full_name) from public.v2_profiles where role = 'mayor'), '[]'::jsonb),
    'items', coalesce((select jsonb_agg(x) from (select x from (
        select jsonb_build_object('src', 'agenda', 'id', m.id, 'title', m.title, 'kind', 'Agenda', 'at', coalesce(m.updated_at, m.created_at)) x
          from public.v2_council_meetings m where m.share_mayors and m.status = 'planned' and coalesce(m.agenda, '') <> ''
        union all
        select jsonb_build_object('src', 'minutes', 'id', m.id, 'title', m.title, 'kind', 'Minutes', 'at', coalesce(m.updated_at, m.created_at))
          from public.v2_council_meetings m where m.share_mayors and coalesce(m.minutes, '') <> ''
        union all
        select jsonb_build_object('src', 'record', 'id', r.id, 'title', r.title, 'kind', case r.kind when 'letter_in' then 'Letter received' when 'letter_out' then 'Letter sent' when 'resolution' then 'Resolution' else 'Minutes' end, 'at', coalesce(r.approved_at, r.updated_at))
          from public.v2_office_records r where r.kind in ('minutes', 'resolution', 'letter_in', 'letter_out') and r.flow in ('approved', 'classified', 'published') and coalesce(r.classification, '') <> 'confidential'
      ) u order by x ->> 'at' desc limit 80) z), '[]'::jsonb),
    'got', coalesce((select jsonb_agg(jsonb_build_object('src', src, 'id', src_id, 'user_id', user_id, 'at', seen_at)) from public.v2_desk_receipts), '[]'::jsonb)
  ) into j;
  return j;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_record_answer(p_id uuid, p_ok boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.v2_record_requests; n text := nullif(btrim(coalesce(p_note, '')), '');
begin
  select * into r from public.v2_record_requests where id = p_id for update;
  if r.id is null then raise exception 'Request not found'; end if;
  if r.to_role = 'treasurer' then
    if public.v2_role() is distinct from 'treasurer' then raise exception 'Only the SAILS Treasurer answers receipt and supporting document requests'; end if;
  elsif not public.v2_can('records.answer_request') then raise exception 'Only the Secretary answers record requests'; end if;
  if r.status <> 'open' then raise exception 'This request was already answered'; end if;
  if not coalesce(p_ok, false) and n is null then raise exception 'Say why the request is declined'; end if;
  update public.v2_record_requests set status = case when coalesce(p_ok, false) then 'granted' else 'declined' end, answer_note = left(n, 500), answered_by_name = public.v2__who(), answered_at = now() where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_request_log()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('access.view') then raise exception 'Not allowed'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]'::jsonb) from (
    select * from (
      select 'fund'::text as kind, f.member_id, f.requester_name as name, m.student_no, f.title, f.status, f.created_at as at, f.answered_by_name as by_name, f.note as detail
        from public.v2_fund_requests f left join public.v2_members m on m.id = f.member_id
      union all
      select 'record', r.member_id, r.requester_name, m.student_no, r.title, r.status, r.created_at, r.answered_by_name, r.note
        from public.v2_record_requests r left join public.v2_members m on m.id = r.member_id
      union all
      select 'access', a.member_id, m.full_name, m.student_no, 'Access to the system', a.status, a.requested_at, coalesce(a.pres_name, a.vpi_name, a.denied_by_name), a.deny_note
        from public.v2_access a join public.v2_members m on m.id = a.member_id where not a.grandfathered
    ) u order by u.at desc limit 500) x);
end $function$;

CREATE OR REPLACE FUNCTION public.v2_trash_delete(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('trash.manage') then raise exception 'Only the Secretary or the President can empty the trash'; end if;
  delete from public.v2_trash where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_trash_remove(p_source text, p_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare tid uuid; rq public.v2_record_requests; orr public.v2_office_records; ca public.v2_coa; who text := public.v2__who();
begin
  if not public.v2_can('trash.manage') then raise exception 'Only the Secretary or the President can remove records'; end if;
  perform public.v2_trash_purge();
  if p_source = 'record_request' then
    select * into rq from public.v2_record_requests where id = p_id for update;
    if rq.id is null then raise exception 'Request not found'; end if;
    insert into public.v2_trash(source, source_id, title, subtitle, snapshot, removed_by, removed_by_name)
    values ('record_request', rq.id, rq.title, rq.requester_name || ' · ' || rq.status, to_jsonb(rq), auth.uid(), who) returning id into tid;
    delete from public.v2_record_requests where id = rq.id;
  elsif p_source = 'office_record' then
    select * into orr from public.v2_office_records where id = p_id for update;
    if orr.id is null then raise exception 'Record not found'; end if;
    if not (public.v2_office_can(orr.kind) or public.v2_is_president()) then raise exception 'You cannot remove this kind of record'; end if;
    insert into public.v2_trash(source, source_id, title, subtitle, snapshot, removed_by, removed_by_name)
    values ('office_record', orr.id, orr.title, orr.kind, to_jsonb(orr), auth.uid(), who) returning id into tid;
    delete from public.v2_office_records where id = orr.id;
  elsif p_source = 'coa' then
    select * into ca from public.v2_coa where id = p_id for update;
    if ca.id is null then raise exception 'Activity not found'; end if;
    if not public.v2_is_president() and ca.status not in ('draft', 'returned') then raise exception 'Only the President can remove an activity that was sent or approved'; end if;
    insert into public.v2_trash(source, source_id, title, subtitle, snapshot, removed_by, removed_by_name)
    values ('coa', ca.id, ca.title, 'Calendar · ' || ca.status || ' · ' || to_char(ca.starts_on, 'Mon FMDD'), to_jsonb(ca), auth.uid(), who) returning id into tid;
    delete from public.v2_coa where id = ca.id;
  else raise exception 'Unknown kind of record'; end if;
  return tid;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_trash_restore(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.v2_trash;
begin
  if not public.v2_can('trash.manage') then raise exception 'Only the Secretary or the President can restore records'; end if;
  select * into t from public.v2_trash where id = p_id for update;
  if t.id is null or t.expires_at <= now() then perform public.v2_trash_purge(); raise exception 'This item is no longer in the trash'; end if;
  begin
    if t.source = 'record_request' then
      insert into public.v2_record_requests select * from jsonb_populate_record(null::public.v2_record_requests, t.snapshot);
    elsif t.source = 'coa' then
      if not public.v2_is_president() and (t.snapshot ->> 'status') not in ('draft', 'returned') then raise exception 'Only the President can restore an activity that was sent or approved'; end if;
      insert into public.v2_coa select * from jsonb_populate_record(null::public.v2_coa, t.snapshot);
    else
      if not public.v2_office_can(t.snapshot ->> 'kind') then raise exception 'You cannot restore this kind of record'; end if;
      insert into public.v2_office_records select * from jsonb_populate_record(null::public.v2_office_records, t.snapshot);
    end if;
  exception when foreign_key_violation then raise exception 'It cannot be restored because the student, event or minutes it belongs to no longer exist';
            when unique_violation then raise exception 'It is already back in the list';
  end;
  delete from public.v2_trash where id = t.id;
end $function$;

-- UNDO (live rules as of 21 Dec 2026). Run these, put back the permission line of each function below, then delete the capability rows added above
-- (delete from public.v2_capabilities where code in (the 32 above); the role rows go with them if the table cascades, otherwise delete them first).
--  alter policy access_read on public.v2_access using ((v2_role() = ANY (ARRAY['secretary', 'vp_internal'])) OR v2_is_president());
--  alter policy archive_read on public.v2_archive using ((((status = 'published') AND v2_is_staff()) OR (v2_role() = ANY (ARRAY['secretary', 'vp_internal'])) OR v2_is_president()));
--  alter policy appeals_read on public.v2_archive_appeals using (((by_id = (SELECT auth.uid())) OR (v2_role() = ANY (ARRAY['secretary', 'vp_internal'])) OR v2_is_president()));
--  alter policy coa_read on public.v2_coa using (((v2_is_staff() AND (status = ANY (ARRAY['approved', 'cancelled']))) OR (created_by = auth.uid()) OR v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external', 'auditor']))));
--  alter policy receipts_add on public.v2_desk_receipts with check (((user_id = (SELECT auth.uid())) AND (v2_role() = 'mayor')));
--  alter policy receipts_read on public.v2_desk_receipts using (((user_id = (SELECT auth.uid())) OR v2_is_president() OR (v2_role() = ANY (ARRAY['secretary', 'vp_internal']))));
--  alter policy faq_write on public.v2_faq using ((v2_has_role(VARIADIC ARRAY['secretary', 'vice_mayor']) OR v2_is_president())) with check ((v2_has_role(VARIADIC ARRAY['secretary', 'vice_mayor']) OR v2_is_president()));
--  alter policy office_read on public.v2_office_records using ((v2_is_staff() AND ((NOT confidential) OR (v2_role() = ANY (ARRAY['secretary', 'auditor'])))));
--  alter policy record_requests_read on public.v2_record_requests using ((((to_role = 'secretary') AND v2_has_role(VARIADIC ARRAY['secretary', 'auditor'])) OR ((to_role = 'treasurer') AND (v2_role() = ANY (ARRAY['treasurer', 'auditor'])))));
--  alter policy trash_read on public.v2_trash using (v2_has_role(VARIADIC ARRAY['secretary']));
--  alter policy ann_write_del on public.v2_announcements using ((v2_has_role(VARIADIC ARRAY['pio', 'secretary', 'vice_mayor']) OR v2_is_president()));
--  alter policy ann_write_ins on public.v2_announcements with check ((v2_has_role(VARIADIC ARRAY['pio', 'secretary', 'vice_mayor']) OR v2_is_president()));
--  alter policy ann_write_upd on public.v2_announcements using ((v2_has_role(VARIADIC ARRAY['pio', 'secretary', 'vice_mayor']) OR v2_is_president())) with check ((v2_has_role(VARIADIC ARRAY['pio', 'secretary', 'vice_mayor']) OR v2_is_president()));
--  Functions: in each, put the old text back where the new permission line is. Old text per function (the text after it is unchanged):
--   v2_access_decide: if public.v2_is_president() then
--   v2_access_decide: elsif public.v2_role() = 'vp_internal' then
--   v2_access_list: if not (public.v2_role() in ('secretary', 'vp_internal') or public.v2_is_president()) then raise exception
--   v2_announce_post: if not (public.v2_role() = 'pio' or public.v2_is_real_president()) then raise exception
--   v2_archive_appeal: if public.v2_role() <> 'class_secretary' then raise exception
--   v2_archive_appeal_resolve: if not (public.v2_role() in ('secretary', 'vp_internal') or public.v2_is_president()) then raise exception
--   v2_archive_decide: if not public.v2_is_president() then raise exception 'Only the SAILS President decides on archive documents'
--   v2_archive_delete: if public.v2_role() <> 'secretary' then raise exception
--   v2_archive_history: if not (coalesce(public.v2_role(), '') in ('secretary', 'vp_internal') or public.v2_is_president()) then raise exception 'Not allowed'; end if;
--   v2_archive_review: if public.v2_role() <> 'vp_internal' then raise exception
--   v2_archive_save: if public.v2_role() <> 'secretary' then raise exception
--   v2_archive_submit: if public.v2_role() <> 'secretary' then raise exception
--   v2_coa_conflicts: if not (public.v2_is_president() or public.v2_role() in ('vp_internal', 'vp_external')) then raise exception
--   v2_coa_decide: if not public.v2_is_president() then raise exception 'Only the President decides on the calendar'
--   v2_coa_save: if not (public.v2_has_role('secretary') or public.v2_is_president()) then raise exception
--   v2_coa_submit: if not (public.v2_has_role('secretary') or public.v2_is_president()) then raise exception
--   v2_doc_approve: if coalesce(public.v2_role(), '') not in ('vp_internal', 'vice_mayor') then raise exception
--   v2_doc_classify: if not public.v2_has_role('auditor') then raise exception
--   v2_doc_delete: if not public.v2_has_role('secretary') then raise exception 'Only the Mayor or Secretary can delete a document'
--   v2_doc_file_add: if not public.v2_has_role('vice_mayor', 'secretary') then raise exception
--   v2_doc_file_remove: if not public.v2_has_role('secretary') then raise exception 'Only the Mayor or Secretary can remove a file'
--   v2_doc_publish: if public.v2_role() is distinct from 'pio' then raise exception
--   v2_doc_review: if not public.v2_has_role('secretary') then raise exception
--   v2_doc_save: if not public.v2_has_role('vice_mayor', 'secretary') then raise exception
--   v2_docs_list: if not (public.v2_is_real_president() or public.v2_role() = 'secretary') then raise exception
--   v2_drive_status: if not (public.v2_is_real_president() or public.v2_role() = 'secretary') then raise exception
--   v2_excuse_guard: and not public.v2_has_role('mayor', 'vice_mayor') then     raise exception 'Only the Mayor or Vice Mayor can accept or reject an excuse';
--   v2_folder_delete: if not (public.v2_has_role('secretary') or public.v2_is_real_president()) then raise exception
--   v2_folder_save: if not (public.v2_has_role('secretary') or public.v2_is_real_president()) then raise exception
--   v2_office_del_guard: and not public.v2_is_president() then
--   v2_receipt_overview: if not (public.v2_is_president() or public.v2_role() in ('secretary', 'vp_internal')) then raise exception
--   v2_record_answer: if public.v2_role() <> 'treasurer' then raise exception
--   v2_record_answer: elsif not (public.v2_role() = 'secretary' or public.v2_is_real_president()) then raise exception
--   v2_request_log: if not (public.v2_role() in ('secretary', 'vp_internal') or public.v2_is_president()) then raise exception
--   v2_trash_delete: if not (public.v2_has_role('secretary') or public.v2_is_president()) then raise exception
--   v2_trash_remove: if not (public.v2_has_role('secretary') or public.v2_is_president()) then raise exception
--   v2_trash_restore: if not (public.v2_has_role('secretary') or public.v2_is_president()) then raise exception
-- ---- end copy ----
select pg_temp.snap('after');
select pg_temp.deputy_run('after_dep_vpi', 'vp_internal');
select pg_temp.deputy_run('after_dep_gm', 'general_marshal');
create function pg_temp.equiv(p_dep text) returns void language plpgsql as $f$
declare a record; c record; jid uuid := (select user_id from acct where role = 'sails_president' and not temp limit 1); got boolean; want boolean; tag text := coalesce('deputy ' || p_dep || ': ', '');
begin
  if p_dep is not null then
    perform set_config('request.jwt.claim.sub', jid::text, true);
    perform public.v2_deputy_set((select user_id from acct where role = p_dep and not temp limit 1), current_date, current_date + 3);
  end if;
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    got := coalesce(public.v2_can('archive.read_drafts'), false); execute 'select coalesce((coalesce(public.v2_role(),'''') in (''secretary'',''vp_internal'') or public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'archive.read_drafts', got, want);
    got := coalesce(public.v2_can('archive.write'), false); execute 'select coalesce((public.v2_role() = ''secretary''), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'archive.write', got, want);
    got := coalesce(public.v2_can('archive.review'), false); execute 'select coalesce((public.v2_role() = ''vp_internal''), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'archive.review', got, want);
    got := coalesce(public.v2_can('archive.decide'), false); execute 'select coalesce((public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'archive.decide', got, want);
    got := coalesce(public.v2_can('archive.appeal'), false); execute 'select coalesce((public.v2_role() = ''class_secretary''), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'archive.appeal', got, want);
    got := coalesce(public.v2_can('archive.answer_appeal'), false); execute 'select coalesce((coalesce(public.v2_role(),'''') in (''secretary'',''vp_internal'') or public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'archive.answer_appeal', got, want);
    got := coalesce(public.v2_can('records.edit'), false); execute 'select coalesce((public.v2_has_role(''vice_mayor'',''secretary'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'records.edit', got, want);
    got := coalesce(public.v2_can('records.manage'), false); execute 'select coalesce((public.v2_has_role(''secretary'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'records.manage', got, want);
    got := coalesce(public.v2_can('records.approve'), false); execute 'select coalesce((coalesce(public.v2_role(),'''') in (''vp_internal'',''vice_mayor'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'records.approve', got, want);
    got := coalesce(public.v2_can('records.classify'), false); execute 'select coalesce((public.v2_has_role(''auditor'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'records.classify', got, want);
    got := coalesce(public.v2_can('records.publish'), false); execute 'select coalesce((public.v2_role() = ''pio''), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'records.publish', got, want);
    got := coalesce(public.v2_can('records.read_confidential'), false); execute 'select coalesce((public.v2_role() in (''secretary'',''auditor'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'records.read_confidential', got, want);
    got := coalesce(public.v2_can('records.delete_approved'), false); execute 'select coalesce((public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'records.delete_approved', got, want);
    got := coalesce(public.v2_can('records.drive_view'), false); execute 'select coalesce((public.v2_is_real_president() or public.v2_role() = ''secretary''), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'records.drive_view', got, want);
    got := coalesce(public.v2_can('records.requests_view'), false); execute 'select coalesce((public.v2_has_role(''secretary'',''auditor'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'records.requests_view', got, want);
    got := coalesce(public.v2_can('records.answer_request'), false); execute 'select coalesce((public.v2_role() = ''secretary'' or public.v2_is_real_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'records.answer_request', got, want);
    got := coalesce(public.v2_can('folders.manage'), false); execute 'select coalesce((public.v2_has_role(''secretary'') or public.v2_is_real_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'folders.manage', got, want);
    got := coalesce(public.v2_can('trash.read'), false); execute 'select coalesce((public.v2_has_role(''secretary'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'trash.read', got, want);
    got := coalesce(public.v2_can('trash.manage'), false); execute 'select coalesce((public.v2_has_role(''secretary'') or public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'trash.manage', got, want);
    got := coalesce(public.v2_can('calendar.edit'), false); execute 'select coalesce((public.v2_has_role(''secretary'') or public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'calendar.edit', got, want);
    got := coalesce(public.v2_can('calendar.decide'), false); execute 'select coalesce((public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'calendar.decide', got, want);
    got := coalesce(public.v2_can('calendar.see_pending'), false); execute 'select coalesce((public.v2_is_president() or public.v2_role() in (''vp_internal'',''vp_external'',''auditor'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'calendar.see_pending', got, want);
    got := coalesce(public.v2_can('calendar.conflicts'), false); execute 'select coalesce((public.v2_is_president() or public.v2_role() in (''vp_internal'',''vp_external'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'calendar.conflicts', got, want);
    got := coalesce(public.v2_can('access.view'), false); execute 'select coalesce((coalesce(public.v2_role(),'''') in (''secretary'',''vp_internal'') or public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'access.view', got, want);
    got := coalesce(public.v2_can('access.decide_vp'), false); execute 'select coalesce((public.v2_role() = ''vp_internal''), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'access.decide_vp', got, want);
    got := coalesce(public.v2_can('access.decide_president'), false); execute 'select coalesce((public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'access.decide_president', got, want);
    got := coalesce(public.v2_can('desk.file_receipt'), false); execute 'select coalesce((public.v2_role() = ''mayor''), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'desk.file_receipt', got, want);
    got := coalesce(public.v2_can('desk.view_all'), false); execute 'select coalesce((public.v2_is_president() or public.v2_role() in (''secretary'',''vp_internal'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'desk.view_all', got, want);
    got := coalesce(public.v2_can('announcements.manage'), false); execute 'select coalesce((public.v2_has_role(''pio'',''secretary'',''vice_mayor'') or public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'announcements.manage', got, want);
    got := coalesce(public.v2_can('announcements.send'), false); execute 'select coalesce((public.v2_role() = ''pio'' or public.v2_is_real_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'announcements.send', got, want);
    got := coalesce(public.v2_can('faq.manage'), false); execute 'select coalesce((public.v2_has_role(''secretary'',''vice_mayor'') or public.v2_is_president()), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'faq.manage', got, want);
    got := coalesce(public.v2_can('discipline.decide_excuse'), false); execute 'select coalesce((public.v2_has_role(''mayor'',''vice_mayor'')), false)' into want; insert into eqres values (tag || coalesce(a.role, 'no role') || ' (' || a.label || ')', 'discipline.decide_excuse', got, want);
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
  raise exception E'EQUIVALENCE: % comparisons, % differ\n%\n\nBEFORE -> AFTER: % comparisons, % differ\n%',
    teq, neq, coalesce(diffs, '(none)'), ncomp, nd,
    coalesce((select string_agg(format('[%s] %s (%s) %s: %s -> %s', b.phase, coalesce(a.role, 'no role'), a.label, b.probe, b.outcome, c.outcome), E'\n' order by b.phase, a.role nulls first, a.label, b.probe)
      from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') join acct a on a.user_id = b.user_id
      where b.phase like 'before%' and b.outcome is distinct from c.outcome), '(none)');
end $c$;
