-- Before/after and equivalence check for v106 (Council and VP desk on capabilities, plus two "Mayor" fixes). SAFE TO RUN ON PRODUCTION:
-- one transaction that always ends with an exception, so nothing is saved. Read the result from the error text.
--  1. EQUIVALENCE: v2_can(capability) against the old rule written as SQL, for every real account, a temporary account for each role
--     that has none and one with no role; plain, and with a VP Internal or the General Marshal named as deputy.
--     (vpdesk.complete_task is compared with the INTENDED new rule: President and the two VPs.)
--  2. BEFORE/AFTER reads: rows each account can see in 18 tables (temporary rows are added to the empty council and VP tables).
--  3. BEFORE/AFTER writes and functions: insert/update/delete on the VP tables and the officer directory, the three "President decides"
--     updates, and the 14 functions called with harmless arguments (each attempt is undone or stops at its own check).
-- Expected differences: Class Mayors on v2_deleg_done (now refused); the President/deputy on v2_deleg_done and on the three VP
-- decisions (now allowed); accounts with no role on six functions (now refused). Anything else is a bug.
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table eqres(who text, cap text, got boolean, want boolean);
create temp table seed(k text, id uuid);
do $s$
declare r text; uid uuid; m1 uuid; m2 uuid; pid uuid; vid uuid;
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
  pid := (select user_id from acct where role = 'sails_president' limit 1);
  -- temporary rows so every read rule has something to show
  insert into public.v2_council_meetings(title, held_on, share_mayors) values ('zz shared meeting', current_date, true) returning id into m1;
  insert into public.v2_council_meetings(title, held_on, share_mayors) values ('zz private meeting', current_date, false) returning id into m2;
  insert into public.v2_council_actions(meeting_id, title) values (m1, 'zz action');
  insert into public.v2_council_attendance(meeting_id, person_id, present) values (m1, pid, true);
  insert into public.v2_decisions(src, src_id, title, decision) values ('vp_activity', gen_random_uuid(), 'zz decision', 'approved');
  insert into public.v2_vp_activities(title) values ('zz activity');
  insert into public.v2_vp_council(title) values ('zz council item');
  insert into public.v2_vp_delegations(title) values ('zz delegation') returning id into vid;
  insert into seed values ('deleg', vid);
  insert into public.v2_vp_meetings(title, held_on, kind) values ('zz meeting', current_date, 'meeting');
  insert into public.v2_vp_partners(name) values ('zz partner');
  insert into public.v2_vp_reps(held_on, title) values (current_date, 'zz rep');
  insert into public.v2_vp_resolutions(title) values ('zz resolution');
  insert into public.v2_vp_tasks(title) values ('zz task');
  insert into seed values ('meeting', m1);
end $s$;

create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  return 'passed';
exception when others then
  if sqlerrm like 'Only %' or sqlerrm = 'Not allowed' or sqlerrm = 'You cannot issue directives' then return 'blocked'; end if;
  return 'passed';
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
  return 'err:' || left(sqlerrm, 70);
end $f$;

create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; t text; n bigint; c record; did uuid := (select id from seed where k = 'deleg'); mid uuid := (select id from seed where k = 'meeting');
begin
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    for t in select unnest(array['v2_council_meetings','v2_council_actions','v2_council_attendance','v2_decisions','v2_units','v2_seat_holders','v2_profiles','v2_officers',
        'v2_vp_activities','v2_vp_council','v2_vp_delegations','v2_vp_meetings','v2_vp_partners','v2_vp_reps','v2_vp_resolutions','v2_vp_tasks']) loop
      execute 'set local role authenticated';
      execute format('select count(*) from public.%I', t) into n;
      execute 'reset role';
      insert into res values (p, a.user_id, 'rows ' || t, n::text);
    end loop;
    for c in select * from (values
      ('fn council_save',      $q$select public.v2_council_save(null,'t',null,null,null,null)$q$),
      ('fn council_close',     $q$select public.v2_council_close(gen_random_uuid(),null)$q$),
      ('fn council_delete',    $q$select public.v2_council_delete(gen_random_uuid())$q$),
      ('fn council_attend',    $q$select public.v2_council_attend(gen_random_uuid(), '{}'::uuid[])$q$),
      ('fn council_action',    $q$select public.v2_council_action(gen_random_uuid(),'t',null,null,null)$q$),
      ('fn council_share',     $q$select public.v2_council_share(gen_random_uuid(), true)$q$),
      ('fn memo_status',       $q$select public.v2_memo_status(gen_random_uuid())$q$),
      ('fn question_ask',      $q$select public.v2_question_ask('x', gen_random_uuid(), null)$q$),
      ('fn scorecard',         $q$select public.v2_scorecard(1)$q$),
      ('fn president_overview',$q$select public.v2_president_overview()$q$),
      ('fn sails_monthly',     $q$select public.v2_sails_monthly(current_date)$q$),
      ('fn directive_make',    $q$select public.v2__directive_make(null,'t',null,null,null,null,null)$q$),
      ('fn template_save',     $q$select public.v2_template_save(null,'t',null,'treasurer',null,null,null,null,true)$q$),
      ('fn deleg_done',        format($q$select public.v2_deleg_done(%L,'zz')$q$, did))
    ) v(probe, q) loop
      insert into res values (p, a.user_id, c.probe, pg_temp.try(c.q));
    end loop;
    -- writes
    insert into res values (p, a.user_id, 'w activities_insert', pg_temp.wprobe($q$insert into public.v2_vp_activities(title) values ('zz w')$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w council_insert',    pg_temp.wprobe($q$insert into public.v2_vp_council(title) values ('zz w')$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w delegations_insert',pg_temp.wprobe($q$insert into public.v2_vp_delegations(title) values ('zz w')$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w meetings_insert',   pg_temp.wprobe($q$insert into public.v2_vp_meetings(title, held_on, kind) values ('zz w', current_date, 'meeting')$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w partners_insert',   pg_temp.wprobe($q$insert into public.v2_vp_partners(name) values ('zz w')$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w reps_insert',       pg_temp.wprobe($q$insert into public.v2_vp_reps(held_on, title) values (current_date, 'zz w')$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w resolutions_insert',pg_temp.wprobe($q$insert into public.v2_vp_resolutions(title) values ('zz w')$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w tasks_insert',      pg_temp.wprobe($q$insert into public.v2_vp_tasks(title) values ('zz w')$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w tasks_update',      pg_temp.wprobe($q$update public.v2_vp_tasks set title = title$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w council_update',    pg_temp.wprobe($q$update public.v2_vp_council set title = title$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w resolutions_update',pg_temp.wprobe($q$update public.v2_vp_resolutions set title = title$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w delegations_update',pg_temp.wprobe($q$update public.v2_vp_delegations set title = title$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w decide_activity',   pg_temp.wprobe($q$update public.v2_vp_activities set status = 'returned', mayor_note = 'zz' where title = 'zz activity'$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w decide_meeting',    pg_temp.wprobe($q$update public.v2_vp_meetings set status = 'returned', mayor_note = 'zz' where title = 'zz meeting'$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w decide_partner',    pg_temp.wprobe($q$update public.v2_vp_partners set status = 'returned', mayor_note = 'zz' where name = 'zz partner'$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w officers_insert',   pg_temp.wprobe($q$insert into public.v2_officers(full_name, position) values ('zz', 'zz')$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w officers_update',   pg_temp.wprobe($q$update public.v2_officers set full_name = full_name$q$)); execute 'reset role';
    insert into res values (p, a.user_id, 'w officers_delete',   pg_temp.wprobe($q$delete from public.v2_officers$q$)); execute 'reset role';
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
end $f$;

select pg_temp.snap('before');
do $d$ declare jid uuid := (select user_id from acct where role = 'sails_president' and not temp limit 1); begin
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_set((select user_id from acct where role = 'vp_internal' and not temp limit 1), current_date, current_date + 3);
  perform pg_temp.snap('before_dep_vpi');
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_revoke();
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_set((select user_id from acct where role = 'general_marshal' and not temp limit 1), current_date, current_date + 3);
  perform pg_temp.snap('before_dep_gm');
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_revoke();
end $d$;
-- ---- copy of supabase/v106_council_vpdesk_capabilities.sql ----
-- v106: Phase 2b, module 2 (Council and VP desk) moves onto the capability layer, and two old "Mayor" checks are fixed. DRAFT, NOT APPLIED.
-- Approved by the owner on 19 Dec 2026: the capability list in docs/PHASE2B_REMAINING_MODULES.md (module 4), the two fixes below, and
-- keeping the VP External / VP Internal write split on the VP tables as it is.
-- Intent: nobody gains or loses anything, EXCEPT these three changes, each approved:
--   1. v2_vp_guard: the President (or a named deputy) takes the place the old top-officer "Mayor" had. Today the President is refused when
--      approving or returning a VP proposal (tested rolled back on 19 Dec 2026). A deputy who wrote a proposal cannot decide it (new check).
--      Only the real President skips the "a new proposal starts as proposed" rule.
--   2. v2_deleg_done: the President and the two VPs may mark a task done; the Class Mayor may not (it ran with the owner's rights, so row rules did not stop it).
--   3. Six functions that skipped their check for an account whose role resolves to nothing now refuse it:
--      v2__directive_make, v2_template_save, v2_deleg_done, v2_president_overview, v2_sails_monthly, v2_vp_guard (insert path).
-- Row scope (v2__my_unit, share_mayors flag, own-row tests, the who-may-direct-whom matrix v2__directive_may) is untouched.
-- Undo: the old rules are at the end of this file, commented out (taken from the live database on 19 Dec 2026).
-- Check: supabase/tests/council_vpdesk_matrix.sql

-- 1. The capabilities ------------------------------------------------------------------------------------------------
insert into public.v2_capabilities(code, module, label, note) values
  ('org.see_all',                'org',        'See every section and the SAILS officers', 'President, both VPs and the General Marshal'),
  ('council.run',                'council',    'Run the council',                    'President: save, close, delete, attendance, decisions, sharing'),
  ('council.view_shared',        'council',    'See council meetings shared with Mayors', 'Class Mayor; only meetings the President shared'),
  ('decisions.view',             'council',    'Read the decision log',              'President and Auditor'),
  ('memos.send',                 'council',    'Send memos',                         'President'),
  ('approvals.ask',              'council',    'Ask a question on an approval',      'President'),
  ('scorecard.view',             'council',    'See the scorecards',                 'President'),
  ('directives.issue',           'directives', 'Issue a directive',                  'Who may direct whom stays in v2__directive_may'),
  ('directives.template',        'directives', 'Make a directive template',          'Officers who give directives'),
  ('vpdesk.view',                'vpdesk',     'Read the VP desk (activities, delegations, meetings, partners)', 'President and both VPs'),
  ('vpdesk.view_vp',             'vpdesk',     'Read the VPs'' own lists (council, reps, resolutions, tasks)', 'Both VPs'),
  ('vpdesk.write_external',      'vpdesk',     'Write activities, council, partners, reps', 'VP External only (as today)'),
  ('vpdesk.write_internal',      'vpdesk',     'Write meetings and resolutions',     'VP Internal only (as today)'),
  ('vpdesk.write_tasks',         'vpdesk',     'Write the VP task list',             'Both VPs'),
  ('vpdesk.delegate',            'vpdesk',     'Delegate tasks to the VPs',          'President'),
  ('vpdesk.decide',              'vpdesk',     'Approve or return a VP proposal',    'President (or a named deputy)'),
  ('vpdesk.complete_task',       'vpdesk',     'Mark a delegated task done',         'President and both VPs'),
  ('officers.manage_directory',  'officers',   'Edit the officer directory',         'PIO, Secretary, both VPs and the President'),
  ('reports.sails_monthly',      'reports',    'Read the SAILS monthly report',      'President and VP Internal');

insert into public.v2_role_capabilities(role, capability) values
  ('president','org.see_all'), ('vp_internal','org.see_all'), ('vp_external','org.see_all'), ('general_marshal','org.see_all'),
  ('president','council.run'),
  ('mayor','council.view_shared'),
  ('president','decisions.view'), ('auditor','decisions.view'),
  ('president','memos.send'), ('president','approvals.ask'), ('president','scorecard.view'),
  ('mayor','directives.issue'), ('sails_president','directives.issue'), ('vp_internal','directives.issue'), ('vp_external','directives.issue'),
  ('general_marshal','directives.issue'), ('treasurer','directives.issue'), ('secretary','directives.issue'), ('dept_marshal','directives.issue'),
  ('mayor','directives.template'), ('sails_president','directives.template'), ('vp_internal','directives.template'), ('vp_external','directives.template'), ('general_marshal','directives.template'),
  ('president','vpdesk.view'), ('vp_internal','vpdesk.view'), ('vp_external','vpdesk.view'),
  ('vp_internal','vpdesk.view_vp'), ('vp_external','vpdesk.view_vp'),
  ('vp_external','vpdesk.write_external'),
  ('vp_internal','vpdesk.write_internal'),
  ('vp_internal','vpdesk.write_tasks'), ('vp_external','vpdesk.write_tasks'),
  ('president','vpdesk.delegate'), ('president','vpdesk.decide'),
  ('president','vpdesk.complete_task'), ('vp_internal','vpdesk.complete_task'), ('vp_external','vpdesk.complete_task'),
  ('pio','officers.manage_directory'), ('secretary','officers.manage_directory'), ('vp_internal','officers.manage_directory'), ('vp_external','officers.manage_directory'), ('president','officers.manage_directory'),
  ('president','reports.sails_monthly'), ('vp_internal','reports.sails_monthly');

-- 2. Policies (same command and roles; only the role part of the condition changes) -------------------------------------

alter policy v2_council_actions_read on public.v2_council_actions using (public.v2_can('org.see_all'));
alter policy v2_council_attendance_read on public.v2_council_attendance using (public.v2_can('org.see_all'));
alter policy v2_council_meetings_read on public.v2_council_meetings using (public.v2_can('org.see_all'));
alter policy v2_council_meetings_mayor_read on public.v2_council_meetings using (public.v2_can('council.view_shared') and share_mayors);
alter policy decisions_read on public.v2_decisions using (public.v2_can('decisions.view'));
alter policy units_read on public.v2_units using (public.v2_can('org.see_all') or id = public.v2__my_unit());
alter policy seat_holders_read on public.v2_seat_holders using (public.v2_can('org.see_all') or unit_id = public.v2__my_unit() or user_id = auth.uid());
alter policy officers_write_del on public.v2_officers using (public.v2_can('officers.manage_directory'));
alter policy officers_write_ins on public.v2_officers with check (public.v2_can('officers.manage_directory'));
alter policy officers_write_upd on public.v2_officers using (public.v2_can('officers.manage_directory'));
alter policy v2_vp_activities_read on public.v2_vp_activities using (public.v2_can('vpdesk.view'));
alter policy vp_acts_write on public.v2_vp_activities using (public.v2_can('vpdesk.write_external'));
alter policy v2_vp_council_read on public.v2_vp_council using (public.v2_can('vpdesk.view_vp'));
alter policy vp_council_write on public.v2_vp_council using (public.v2_can('vpdesk.write_external'));
alter policy v2_vp_delegations_read on public.v2_vp_delegations using (public.v2_can('vpdesk.view'));
alter policy vp_deleg_write on public.v2_vp_delegations using (public.v2_can('vpdesk.delegate'));
alter policy v2_vp_meetings_read on public.v2_vp_meetings using (public.v2_can('vpdesk.view'));
alter policy vp_meetings_write on public.v2_vp_meetings using (public.v2_can('vpdesk.write_internal'));
alter policy v2_vp_partners_read on public.v2_vp_partners using (public.v2_can('vpdesk.view'));
alter policy vp_partners_write on public.v2_vp_partners using (public.v2_can('vpdesk.write_external'));
alter policy v2_vp_reps_read on public.v2_vp_reps using (public.v2_can('vpdesk.view_vp'));
alter policy vp_reps_write on public.v2_vp_reps using (public.v2_can('vpdesk.write_external'));
alter policy v2_vp_resolutions_read on public.v2_vp_resolutions using (public.v2_can('vpdesk.view_vp'));
alter policy vp_res_write on public.v2_vp_resolutions using (public.v2_can('vpdesk.write_internal'));
alter policy v2_vp_tasks_read on public.v2_vp_tasks using (public.v2_can('vpdesk.view_vp'));
alter policy vp_tasks_write on public.v2_vp_tasks using (public.v2_can('vpdesk.write_tasks'));
alter policy v2_vp_activities_president_decides on public.v2_vp_activities using (public.v2_can('vpdesk.decide'));
alter policy v2_vp_meetings_president_decides on public.v2_vp_meetings using (public.v2_can('vpdesk.decide'));
alter policy v2_vp_partners_president_decides on public.v2_vp_partners using (public.v2_can('vpdesk.decide'));

-- profiles_read: only the SAILS-wide clause changes (President, VPs, General Marshal -> org.see_all). Everything v103 set stays.
alter policy profiles_read on public.v2_profiles using (
     user_id = (select auth.uid())
  or public.v2_can('org.see_all')
  or (public.v2_role() = 'auditor' and role = any (array['vice_mayor', 'secretary', 'treasurer', 'class_treasurer', 'class_secretary', 'auditor', 'marshall', 'pio', 'sails']))
  or (public.v2_role() = 'mayor' and (
        role = any (array['vice_mayor', 'secretary', 'treasurer', 'auditor', 'pio', 'sails'])
        or (role = any (array['class_treasurer', 'class_secretary', 'marshall']) and public.v2__user_in_my_unit(user_id))))
  or (public.v2_role() = 'treasurer' and role = 'class_treasurer')
  or (public.v2_role() = 'secretary' and role = 'class_secretary')
  or (public.v2_role() = 'dept_marshal' and role = 'marshall'));

-- 3. Functions (bodies identical except the permission lines named in the header) ----------------------------------------

CREATE OR REPLACE FUNCTION public.v2_council_action(p_meeting uuid, p_title text, p_owner uuid, p_due date, p_details text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.v2_council_meetings; o public.v2_profiles; did uuid; rid uuid;
begin
  if not public.v2_can('council.run') then raise exception 'Only the SAILS President assigns council decisions'; end if;
  select * into m from public.v2_council_meetings where id = p_meeting;
  if m.id is null then raise exception 'Meeting not found'; end if;
  select * into o from public.v2_profiles where user_id = p_owner;
  if o.user_id is null then raise exception 'Choose who carries it out'; end if;
  did := public.v2__directive_make(p_owner, p_title, p_details, p_due, 'normal', 'Council · ' || m.title, null);
  insert into public.v2_council_actions(meeting_id, title, owner_id, owner_name, due_on, directive_id) values (p_meeting, btrim(p_title), p_owner, o.full_name, p_due, did) returning id into rid;
  return rid;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_council_attend(p_meeting uuid, p_present uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('council.run') then raise exception 'Only the SAILS President takes attendance'; end if;
  update public.v2_council_attendance set present = (person_id = any(coalesce(p_present, '{}'))) where meeting_id = p_meeting;
  update public.v2_council_meetings set status = 'held', updated_at = now() where id = p_meeting and status = 'planned';
end $function$;

CREATE OR REPLACE FUNCTION public.v2_council_close(p_id uuid, p_minutes text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('council.run') then raise exception 'Only the SAILS President closes a meeting'; end if;
  if char_length(btrim(coalesce(p_minutes, ''))) < 5 then raise exception 'Write the minutes first'; end if;
  update public.v2_council_meetings set minutes = btrim(p_minutes), status = 'closed', updated_at = now() where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_council_delete(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.v2_can('council.run') then raise exception 'Only the SAILS President removes a meeting'; end if;
  delete from public.v2_council_meetings where id = p_id and status = 'planned';
  if not found then raise exception 'Only a meeting that has not happened can be removed'; end if;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_council_save(p_id uuid, p_title text, p_held_on date, p_held_at text, p_venue text, p_agenda text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rid uuid := p_id;
begin
  if not public.v2_can('council.run') then raise exception 'Only the SAILS President runs the council'; end if;
  if rid is null then
    insert into public.v2_council_meetings(title, held_on, held_at, venue, agenda, created_by_name)
    values (btrim(p_title), p_held_on, nullif(btrim(coalesce(p_held_at, '')), ''), nullif(btrim(coalesce(p_venue, '')), ''), nullif(btrim(coalesce(p_agenda, '')), ''), public.v2__who()) returning id into rid;
    insert into public.v2_council_attendance(meeting_id, person_id, person_name, role)
    select rid, user_id, full_name, role from public.v2_profiles where role in ('vp_internal', 'vp_external', 'general_marshal', 'dept_marshal', 'mayor');
  else
    update public.v2_council_meetings set title = btrim(p_title), held_on = p_held_on, held_at = nullif(btrim(coalesce(p_held_at, '')), ''), venue = nullif(btrim(coalesce(p_venue, '')), ''),
      agenda = nullif(btrim(coalesce(p_agenda, '')), ''), updated_at = now() where id = rid and status <> 'closed';
    if not found then raise exception 'That meeting is closed or does not exist'; end if;
  end if;
  return rid;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_council_share(p_id uuid, p_share boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t text;
begin
  if not public.v2_can('council.run') then raise exception 'Only the SAILS President decides this'; end if;
  update public.v2_council_meetings set share_mayors = p_share where id = p_id returning title into t;
  if not found then raise exception 'Meeting not found'; end if;
  perform public.v2__admin_log(case when p_share then 'Meeting shared with Class Mayors' else 'Meeting kept from Class Mayors' end, t);
end $function$;

CREATE OR REPLACE FUNCTION public.v2_memo_send(p_title text, p_body text, p_audience text, p_urgent boolean)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rid uuid; r record; n int := 0;
begin
  if not public.v2_can('memos.send') then raise exception 'Only the SAILS President sends memos'; end if;
  insert into public.v2_memos(title, body, audience, urgent, created_by_name)
  values (btrim(p_title), nullif(btrim(coalesce(p_body, '')), ''), p_audience, coalesce(p_urgent, false), public.v2__who()) returning id into rid;
  for r in select user_id, role from public.v2_profiles where public.v2__memo_for(p_audience, role) and user_id <> auth.uid() loop
    perform public.v2__directive_push(r.user_id, case when p_urgent then '🔴 Urgent memo from the SAILS President' else 'Memo from the SAILS President' end, btrim(p_title) || '. Open SAILS ’28 and acknowledge it.');
    n := n + 1;
  end loop;
  return n;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_memo_status(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.v2_memos;
begin
  if not public.v2_can('memos.send') then raise exception 'Not allowed'; end if;
  select * into m from public.v2_memos where id = p_id;
  return coalesce((select jsonb_agg(jsonb_build_object('name', p.full_name, 'role', p.role, 'acked_at', a.acked_at) order by (a.acked_at is null) desc, p.full_name)
    from public.v2_profiles p left join public.v2_memo_acks a on a.memo_id = p_id and a.user_id = p.user_id
    where public.v2__memo_for(m.audience, p.role) and p.user_id <> m.created_by), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.v2_question_ask(p_src text, p_id uuid, p_question text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare who uuid; ttl text; rid uuid; nm text;
begin
  if not public.v2_can('approvals.ask') then raise exception 'Only the SAILS President asks questions on approvals'; end if;
  if p_src = 'vp_meeting' then select created_by, title into who, ttl from public.v2_vp_meetings where id = p_id;
  elsif p_src = 'vp_partner' then select created_by, name into who, ttl from public.v2_vp_partners where id = p_id;
  elsif p_src = 'vp_activity' then select created_by, title into who, ttl from public.v2_vp_activities where id = p_id;
  elsif p_src = 'coa' then select created_by, title into who, ttl from public.v2_coa where id = p_id;
  elsif p_src = 'record' then select created_by, title into who, ttl from public.v2_office_records where id = p_id;
  else raise exception 'Unknown item'; end if;
  if ttl is null then raise exception 'Item not found'; end if;
  if who is null then raise exception 'We do not know who wrote this item'; end if;
  select full_name into nm from public.v2_profiles where user_id = who;
  insert into public.v2_approval_questions(src, src_id, item_title, asked_by_name, to_user, to_name, question)
  values (p_src, p_id, ttl, public.v2__who(), who, nm, btrim(p_question)) returning id into rid;
  perform public.v2__directive_push(who, 'A question from the President', ttl || ' · ' || left(btrim(p_question), 100));
  return rid;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_scorecard(p_days integer DEFAULT 28)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare today date := (now() at time zone 'Asia/Manila')::date;
begin
  if not public.v2_can('scorecard.view') then raise exception 'Only the President sees the scorecards'; end if;
  return coalesce((select jsonb_agg(to_jsonb(s) order by s.name) from (
    select a.assignee_id as user_id, max(a.assignee_name) as name, max(a.assignee_role) as role,
      count(*) as total,
      count(*) filter (where a.status = 'confirmed') as confirmed,
      count(*) filter (where a.status = 'confirmed' and (a.due_on is null or (a.confirmed_at at time zone 'Asia/Manila')::date <= a.due_on)) as on_time,
      count(*) filter (where a.status in ('sent', 'received', 'working') and a.due_on < today) as late_open,
      count(*) filter (where a.return_note is not null) as returned,
      round((avg(extract(epoch from (a.received_at - a.issued_at)) / 3600) filter (where a.received_at is not null))::numeric, 1) as avg_response_h,
      (select coalesce(jsonb_agg(x.pct order by x.k desc), '[]'::jsonb) from (
          select g.k, case when count(w.id) = 0 then null
                      else round(100.0 * count(w.id) filter (where w.due_on is null or (w.confirmed_at at time zone 'Asia/Manila')::date <= w.due_on) / count(w.id)) end as pct
          from generate_series(0, 3) g(k)
          left join public.v2_directives w on w.assignee_id = a.assignee_id and w.status = 'confirmed'
               and w.confirmed_at >= now() - make_interval(days => 7 * (g.k + 1)) and w.confirmed_at < now() - make_interval(days => 7 * g.k)
          group by g.k) x) as weeks
    from public.v2_directives a
    where a.assignee_role in ('vp_internal', 'vp_external', 'general_marshal', 'dept_marshal', 'mayor') and a.issued_at > now() - make_interval(days => p_days)
    group by a.assignee_id) s), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.v2_president_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare today date := (now() at time zone 'Asia/Manila')::date;
begin
  if not public.v2_can('org.see_all') then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'sections', coalesce((select jsonb_agg(jsonb_build_object(
        'id', u.id, 'name', u.name, 'students', (select count(*) from public.v2_members m where m.unit_id = u.id and m.status = 'active'),
        'mayor_id', h.user_id, 'mayor_name', p.full_name,
        'open', (select count(*) from public.v2_directives d where d.issued_by = h.user_id and d.status in ('sent', 'received', 'working', 'done', 'revoke_asked')),
        'late', (select count(*) from public.v2_directives d where d.issued_by = h.user_id and d.status in ('sent', 'received', 'working') and d.due_on < today),
        'report_week', (select max(r.week_start) from public.v2_class_reports r where r.mayor_id = h.user_id),
        'report_reviewed', (select (r.reviewed_at is not null) from public.v2_class_reports r where r.mayor_id = h.user_id order by r.week_start desc limit 1),
        'asks_open', (select count(*) from public.v2_class_asks a where a.from_id = h.user_id and a.status = 'open'),
        'flags', (select coalesce(jsonb_agg(q.f), '[]'::jsonb) from (
            select 'no_mayor' as f where h.user_id is null
            union all select 'no_report' where h.user_id is not null and coalesce((select max(r.week_start) from public.v2_class_reports r where r.mayor_id = h.user_id), date '2000-01-01') < today - 14
            union all select 'many_late' where (select count(*) from public.v2_directives d where d.issued_by = h.user_id and d.status in ('sent', 'received', 'working') and d.due_on < today) >= 3
            union all select 'idle' where h.user_id is not null and not exists (select 1 from public.v2_directives d where d.issued_by = h.user_id and d.issued_at > now() - interval '14 days')) q)
      ) order by u.year_level, u.name)
      from public.v2_units u
      left join public.v2_seat_holders h on h.unit_id = u.id and h.seat = 'mayor' and h.status in ('active', 'acting') and h.user_id is not null
      left join public.v2_profiles p on p.user_id = h.user_id
      where u.kind = 'section' and u.active), '[]'::jsonb),
    'officers', coalesce((select jsonb_object_agg(role, n) from (select role, count(*) n from public.v2_profiles group by role) x), '{}'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.v2_sails_monthly(p_month date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare ms date := date_trunc('month', coalesce(p_month, (now() at time zone 'Asia/Manila')::date))::date; me date; today date := (now() at time zone 'Asia/Manila')::date;
begin
  if not public.v2_can('reports.sails_monthly') then raise exception 'Not allowed'; end if;
  me := (ms + interval '1 month')::date;
  return jsonb_build_object('month', ms,
    'decisions', coalesce((select jsonb_object_agg(decision, n) from (select decision, count(*) n from public.v2_decisions where decided_at >= ms and decided_at < me group by decision) x), '{}'::jsonb),
    'directives', jsonb_build_object(
      'issued', (select count(*) from public.v2_directives where issued_at >= ms and issued_at < me),
      'confirmed', (select count(*) from public.v2_directives where confirmed_at >= ms and confirmed_at < me),
      'late_now', (select count(*) from public.v2_directives where status in ('sent', 'received', 'working') and due_on < today)),
    'reports', jsonb_build_object('received', (select count(*) from public.v2_class_reports where week_start >= ms and week_start < me),
      'mayors', (select count(*) from public.v2_profiles where role = 'mayor')),
    'asks', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from public.v2_class_asks where created_at >= ms and created_at < me group by status) x), '{}'::jsonb),
    'incidents', jsonb_build_object('filed', (select count(*) from public.v2_marshal_incidents where created_at >= ms and created_at < me),
      'closed', (select count(*) from public.v2_marshal_incidents where status = 'closed' and updated_at >= ms and updated_at < me),
      'referred', (select count(*) from public.v2_marshal_incidents where referred_at >= ms and referred_at < me)),
    'funds', jsonb_build_object(
      'collected', coalesce((select sum(amount) from public.v2_entries where kind = 'collection' and status = 'approved' and occurred_at >= ms and occurred_at < me), 0),
      'spent', coalesce((select sum(amount) from public.v2_entries where kind = 'expense' and status = 'approved' and occurred_at >= ms and occurred_at < me), 0)),
    'activities', coalesce((select jsonb_agg(jsonb_build_object('title', title, 'on', starts_on) order by starts_on) from public.v2_coa where status = 'approved' and starts_on >= ms and starts_on < me), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.v2__directive_make(p_assignee uuid, p_title text, p_details text, p_due date, p_priority text, p_link text, p_batch uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare me text := public.v2__who(); r text := public.v2_role(); a public.v2_profiles; rid uuid; src text;
begin
  if not public.v2_can('directives.issue') then raise exception 'You cannot issue directives'; end if;
  select * into a from public.v2_profiles where user_id = p_assignee;
  if a.user_id is null or not (public.v2__directive_may(r, a.role) or (public.v2_is_president() and public.v2__directive_may('president', a.role))) then
    raise exception 'You cannot give a directive to that officer';
  end if;
  -- a SAILS Marshal directs only the Class Marshal of his own block (a Class Marshal with no class seat yet can be reached by any SAILS Marshal)
  if r = 'dept_marshal' then
    if not exists (select 1 from public.v2_marshal_blocks b where b.user_id = auth.uid()) then raise exception 'You are not assigned to a block yet'; end if;
    if exists (select 1 from public.v2_seat_holders s join public.v2_units u on u.id = s.unit_id and u.kind = 'section' where s.user_id = a.user_id and s.status in ('active', 'acting'))
       and not exists (select 1 from public.v2_seat_holders s join public.v2_units u on u.id = s.unit_id and u.kind = 'section'
                       join public.v2_marshal_blocks b on lower(b.letter) = lower(u.section_name) and b.user_id = auth.uid()
                       where s.user_id = a.user_id and s.status in ('active', 'acting')) then
      raise exception 'That Class Marshal is not in your block';
    end if;
  end if;
  if p_assignee = auth.uid() then raise exception 'Assign directives to other officers'; end if;
  if p_due is not null and p_due < (now() at time zone 'Asia/Manila')::date then raise exception 'The due date has already passed'; end if;
  if length(btrim(coalesce(p_title, ''))) < 3 then raise exception 'Write the task'; end if;
  src := case when a.role in ('vp_internal', 'vp_external', 'secretary', 'treasurer', 'auditor', 'pio', 'general_marshal') then 'the President' when r = 'vp_internal' then 'the VP Internal' when r = 'vp_external' then 'the VP External'
    when r = 'general_marshal' then 'the General Marshal' when r = 'treasurer' then 'the SAILS Treasurer' when r = 'secretary' then 'the SAILS Secretary' when r = 'dept_marshal' then 'the SAILS Marshal' else 'the Class Mayor' end;
  insert into public.v2_directives(title, details, assignee_id, assignee_name, assignee_role, due_on, priority, link_note, issued_by, issued_by_name, issuer_role, batch_id)
  values (btrim(p_title), nullif(btrim(coalesce(p_details, '')), ''), a.user_id, a.full_name, a.role, p_due, coalesce(nullif(p_priority, ''), 'normal'), nullif(btrim(coalesce(p_link, '')), ''), auth.uid(), me, r, p_batch)
  returning id into rid;
  perform public.v2__directive_push(a.user_id, case when p_priority = 'urgent' then '🔴 Urgent directive from ' || src else 'New directive from ' || src end,
    btrim(p_title) || case when p_due is not null then ' · due ' || to_char(p_due, 'Mon FMDD') else '' end || '. Open SAILS ’28 to receive it.');
  return rid;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_template_save(p_id uuid, p_title text, p_details text, p_to_role text, p_kind text, p_weekday integer, p_month_day integer, p_due_in integer, p_active boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r text := public.v2_role(); rid uuid := p_id;
begin
  if not public.v2_can('directives.template') then raise exception 'Only an officer who gives directives can make templates'; end if;
  if not (public.v2__directive_may(r, p_to_role) or (public.v2_is_president() and public.v2__directive_may('president', p_to_role))) then raise exception 'You cannot give directives to that role'; end if;
  if rid is null then
    insert into public.v2_directive_templates(owner_name, title, details, to_role, kind, weekday, month_day, due_in, active)
    values (public.v2__who(), btrim(p_title), nullif(btrim(coalesce(p_details, '')), ''), p_to_role, p_kind, case when p_kind = 'weekly' then p_weekday end, case when p_kind = 'monthly' then p_month_day end, coalesce(p_due_in, 3), coalesce(p_active, true)) returning id into rid;
  else
    update public.v2_directive_templates set title = btrim(p_title), details = nullif(btrim(coalesce(p_details, '')), ''), to_role = p_to_role, kind = p_kind,
      weekday = case when p_kind = 'weekly' then p_weekday end, month_day = case when p_kind = 'monthly' then p_month_day end, due_in = coalesce(p_due_in, 3), active = coalesce(p_active, true)
    where id = rid and owner_id = auth.uid();
    if not found then raise exception 'Template not found'; end if;
  end if;
  return rid;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_deleg_done(p_id uuid, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r text := public.v2_role(); d record;
begin
  select * into d from public.v2_vp_delegations where id = p_id;
  if d.id is null then raise exception 'Task not found'; end if;
  if not public.v2_can('vpdesk.complete_task') then raise exception 'Not allowed'; end if;
  if r in ('vp_internal', 'vp_external') and d.to_role <> 'both' and d.to_role <> r then raise exception 'That task was given to the other Vice President'; end if;
  update public.v2_vp_delegations set status = 'done', done_note = nullif(btrim(coalesce(p_note, '')), ''), done_by_name = public.v2__who(), done_at = now() where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION public.v2_vp_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r text := public.v2_role(); ok boolean := false;
begin
  if tg_op = 'INSERT' then
    new.created_by := auth.uid(); new.created_by_name := public.v2__who();
    if not public.v2_is_real_president() then
      if new.status <> 'proposed' then raise exception 'A new proposal starts as proposed. The President approves it.'; end if;
      new.mayor_note := null;
    end if;
    return new;
  end if;
  new.updated_at := now();
  if public.v2_is_president() then
    if not public.v2_is_real_president() and old.created_by = auth.uid() and old.status = 'proposed' and (new.status in ('approved', 'returned') or new.mayor_note is distinct from old.mayor_note) then
      raise exception 'You wrote this proposal. Someone else decides it';
    end if;
    return new;
  end if;
  if new.mayor_note is distinct from old.mayor_note then raise exception 'Only the President writes the approval note'; end if;
  if new.status = old.status then
    if old.status in ('proposed', 'returned') or tg_table_name = 'v2_vp_partners' or (tg_table_name = 'v2_vp_meetings' and old.status in ('approved', 'done')) or (tg_table_name = 'v2_vp_activities' and old.status in ('approved', 'ongoing')) then return new; end if;
    raise exception 'This is already % and cannot be edited', old.status;
  end if;
  ok := case tg_table_name
    when 'v2_vp_meetings' then (old.status = 'returned' and new.status = 'proposed') or (old.status = 'approved' and new.status in ('done', 'cancelled')) or (old.status in ('proposed', 'returned') and new.status = 'cancelled')
    when 'v2_vp_partners' then (old.status = 'returned' and new.status = 'proposed') or (old.status = 'active' and new.status = 'inactive') or (old.status = 'inactive' and new.status = 'active')
    when 'v2_vp_activities' then (old.status = 'returned' and new.status = 'proposed') or (old.status = 'approved' and new.status in ('ongoing', 'done')) or (old.status = 'ongoing' and new.status = 'done')
    else false end;
  if not ok then raise exception 'Only the President can change this from % to %', old.status, new.status; end if;
  return new;
end $function$;

-- UNDO (live rules as of 19 Dec 2026). Run these, then delete the capability rows added above (delete from public.v2_capabilities where module in ('org','council','directives','vpdesk','officers','reports') and code in (the 19 above)).
--  alter policy v2_council_actions_read on public.v2_council_actions using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external', 'general_marshal']))));
--  alter policy v2_council_attendance_read on public.v2_council_attendance using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external', 'general_marshal']))));
--  alter policy v2_council_meetings_read on public.v2_council_meetings using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external', 'general_marshal']))));
--  alter policy v2_council_meetings_mayor_read on public.v2_council_meetings using (((v2_role() = 'mayor') AND share_mayors));
--  alter policy decisions_read on public.v2_decisions using ((v2_is_president() OR (v2_role() = 'auditor')));
--  alter policy units_read on public.v2_units using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external', 'general_marshal'])) OR (id = v2__my_unit())));
--  alter policy seat_holders_read on public.v2_seat_holders using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external', 'general_marshal'])) OR (unit_id = v2__my_unit()) OR (user_id = auth.uid())));
--  alter policy officers_write_del on public.v2_officers using ((v2_has_role(VARIADIC ARRAY['pio', 'secretary', 'vice_mayor']) OR v2_is_president()));
--  alter policy officers_write_ins on public.v2_officers with check ((v2_has_role(VARIADIC ARRAY['pio', 'secretary', 'vice_mayor']) OR v2_is_president()));
--  alter policy officers_write_upd on public.v2_officers using ((v2_has_role(VARIADIC ARRAY['pio', 'secretary', 'vice_mayor']) OR v2_is_president()));
--  alter policy v2_vp_activities_read on public.v2_vp_activities using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external']))));
--  alter policy vp_acts_write on public.v2_vp_activities using ((v2_role() = ANY (ARRAY['vp_external', 'vice_mayor'])));
--  alter policy v2_vp_council_read on public.v2_vp_council using (v2_has_role(VARIADIC ARRAY['vice_mayor']));
--  alter policy vp_council_write on public.v2_vp_council using ((v2_role() = ANY (ARRAY['vp_external', 'vice_mayor'])));
--  alter policy v2_vp_delegations_read on public.v2_vp_delegations using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external']))));
--  alter policy vp_deleg_write on public.v2_vp_delegations using (v2_is_president());
--  alter policy v2_vp_meetings_read on public.v2_vp_meetings using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external']))));
--  alter policy vp_meetings_write on public.v2_vp_meetings using ((v2_role() = ANY (ARRAY['vp_internal', 'vice_mayor'])));
--  alter policy v2_vp_partners_read on public.v2_vp_partners using ((v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external']))));
--  alter policy vp_partners_write on public.v2_vp_partners using ((v2_role() = ANY (ARRAY['vp_external', 'vice_mayor'])));
--  alter policy v2_vp_reps_read on public.v2_vp_reps using (v2_has_role(VARIADIC ARRAY['vice_mayor']));
--  alter policy vp_reps_write on public.v2_vp_reps using ((v2_role() = ANY (ARRAY['vp_external', 'vice_mayor'])));
--  alter policy v2_vp_resolutions_read on public.v2_vp_resolutions using (v2_has_role(VARIADIC ARRAY['vice_mayor']));
--  alter policy vp_res_write on public.v2_vp_resolutions using ((v2_role() = ANY (ARRAY['vp_internal', 'vice_mayor'])));
--  alter policy v2_vp_tasks_read on public.v2_vp_tasks using (v2_has_role(VARIADIC ARRAY['vice_mayor']));
--  alter policy vp_tasks_write on public.v2_vp_tasks using (v2_has_role(VARIADIC ARRAY['vice_mayor']));
--  alter policy v2_vp_activities_president_decides on public.v2_vp_activities using (v2_is_president());
--  alter policy v2_vp_meetings_president_decides on public.v2_vp_meetings using (v2_is_president());
--  alter policy v2_vp_partners_president_decides on public.v2_vp_partners using (v2_is_president());
--  alter policy profiles_read on public.v2_profiles using (((user_id = ( SELECT auth.uid() AS uid)) OR v2_is_president() OR (v2_role() = ANY (ARRAY['vp_internal', 'vp_external', 'general_marshal'])) OR ((v2_role() = 'auditor') AND (role = ANY (ARRAY['vice_mayor', 'secretary', 'treasurer', 'class_treasurer', 'class_secretary', 'auditor', 'marshall', 'pio', 'sails']))) OR ((v2_role() = 'mayor') AND ((role = ANY (ARRAY['vice_mayor', 'secretary', 'treasurer', 'auditor', 'pio', 'sails'])) OR ((role = ANY (ARRAY['class_treasurer', 'class_secretary', 'marshall'])) AND v2__user_in_my_unit(user_id)))) OR ((v2_role() = 'treasurer') AND (role = 'class_treasurer')) OR ((v2_role() = 'secretary') AND (role = 'class_secretary')) OR ((v2_role() = 'dept_marshal') AND (role = 'marshall'))));
--  Functions: put back the permission line of each function:
--   v2_council_action: if not public.v2_is_president() then (same raise exception text)
--   v2_council_attend: if not public.v2_is_president() then (same raise exception text)
--   v2_council_close: if not public.v2_is_president() then (same raise exception text)
--   v2_council_delete: if not public.v2_is_president() then (same raise exception text)
--   v2_council_save: if not public.v2_is_president() then (same raise exception text)
--   v2_council_share: if not public.v2_is_president() then (same raise exception text)
--   v2_memo_send: if not public.v2_is_president() then (same raise exception text)
--   v2_memo_status: if not public.v2_is_president() then (same raise exception text)
--   v2_question_ask: if not public.v2_is_president() then (same raise exception text)
--   v2_scorecard: if not public.v2_is_president() then (same raise exception text)
--   v2_president_overview: if not (public.v2_is_president() or public.v2_role() in ('vp_internal', 'vp_external', 'general_marshal')) then
--   v2_sails_monthly: if not (public.v2_is_president() or public.v2_role() = 'vp_internal') then
--   v2__directive_make: if r not in ('mayor', 'sails_president', 'vp_internal', 'vp_external', 'general_marshal', 'treasurer', 'secretary', 'dept_marshal') then
--   v2_template_save: if r not in ('mayor', 'sails_president', 'vp_internal', 'vp_external', 'general_marshal') then
--   v2_deleg_done: if r not in ('mayor', 'vp_internal', 'vp_external', 'vice_mayor') then
--   v2_vp_guard: first branch `if r <> 'mayor' then`, `if r = 'mayor' then return new; end if;`, and the three messages that said "Mayor" instead of "President".

-- ---- end copy ----
select pg_temp.snap('after');
do $d$ declare jid uuid := (select user_id from acct where role = 'sails_president' and not temp limit 1); begin
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_set((select user_id from acct where role = 'vp_internal' and not temp limit 1), current_date, current_date + 3);
  perform pg_temp.snap('after_dep_vpi');
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_revoke();
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_set((select user_id from acct where role = 'general_marshal' and not temp limit 1), current_date, current_date + 3);
  perform pg_temp.snap('after_dep_gm');
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_revoke();
end $d$;

do $e$
declare rec record; leg record; v_got boolean; v_want boolean; mode text; jid uuid := (select user_id from acct where role = 'sails_president' and not temp limit 1);
begin
  create temp table legacy(cap text, rule text) on commit drop;
  insert into legacy values
    ('org.see_all',               $r$public.v2_is_president() or coalesce(public.v2_role(),'') in ('vp_internal','vp_external','general_marshal')$r$),
    ('council.run',              $r$public.v2_is_president()$r$),
    ('council.view_shared',      $r$coalesce(public.v2_role(),'') = 'mayor'$r$),
    ('decisions.view',           $r$public.v2_is_president() or coalesce(public.v2_role(),'') = 'auditor'$r$),
    ('memos.send',               $r$public.v2_is_president()$r$),
    ('approvals.ask',            $r$public.v2_is_president()$r$),
    ('scorecard.view',           $r$public.v2_is_president()$r$),
    ('directives.issue',         $r$coalesce(public.v2_role(),'') in ('mayor','sails_president','vp_internal','vp_external','general_marshal','treasurer','secretary','dept_marshal')$r$),
    ('directives.template',      $r$coalesce(public.v2_role(),'') in ('mayor','sails_president','vp_internal','vp_external','general_marshal')$r$),
    ('vpdesk.view',              $r$public.v2_is_president() or coalesce(public.v2_role(),'') in ('vp_internal','vp_external')$r$),
    ('vpdesk.view_vp',           $r$public.v2_has_role('vice_mayor')$r$),
    ('vpdesk.write_external',    $r$coalesce(public.v2_role(),'') in ('vp_external','vice_mayor')$r$),
    ('vpdesk.write_internal',    $r$coalesce(public.v2_role(),'') in ('vp_internal','vice_mayor')$r$),
    ('vpdesk.write_tasks',       $r$public.v2_has_role('vice_mayor')$r$),
    ('vpdesk.delegate',          $r$public.v2_is_president()$r$),
    ('vpdesk.decide',            $r$public.v2_is_president()$r$),
    ('vpdesk.complete_task',     $r$public.v2_is_president() or coalesce(public.v2_role(),'') in ('vp_internal','vp_external')$r$),
    ('officers.manage_directory',$r$public.v2_has_role('pio','secretary','vice_mayor') or public.v2_is_president()$r$),
    ('reports.sails_monthly',    $r$public.v2_is_president() or coalesce(public.v2_role(),'') = 'vp_internal'$r$);
  foreach mode in array array['plain','deputy VP Internal','deputy General Marshal'] loop
    if mode <> 'plain' then
      perform set_config('request.jwt.claim.sub', jid::text, true);
      perform public.v2_deputy_set((select user_id from acct where role = (case mode when 'deputy VP Internal' then 'vp_internal' else 'general_marshal' end) and not temp limit 1), current_date, current_date + 3);
    end if;
    for rec in select * from acct loop
      perform set_config('request.jwt.claim.sub', rec.user_id::text, true);
      for leg in select * from legacy loop
        v_got := public.v2_can(leg.cap);
        execute 'select coalesce(' || leg.rule || ', false)' into v_want;
        insert into eqres values (mode || ' / ' || coalesce(rec.role,'no role') || ' (' || rec.label || ')', leg.cap, v_got, v_want);
      end loop;
    end loop;
    if mode <> 'plain' then
      perform set_config('request.jwt.claim.sub', jid::text, true);
      perform public.v2_deputy_revoke();
    end if;
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
end $e$;

do $c$
declare diffs text; eqfail text; n_same int; n_diff int; n_eq int; n_eqfail int;
begin
  select count(*) into n_eq from eqres;
  select count(*) filter (where e.got is distinct from e.want) into n_eqfail from eqres e;
  select string_agg(format('%s : %s  v2_can=%s old=%s', e.who, e.cap, e.got, e.want), E'\n') into eqfail from eqres e where e.got is distinct from e.want;
  select string_agg(format('[%s] %s (%s) %s: %s -> %s', b.phase, coalesce(a.role, 'no role'), a.label, b.probe, b.outcome, c.outcome), E'\n' order by b.phase, a.role nulls first, a.label, b.probe) into diffs
    from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') join acct a on a.user_id = b.user_id
    where b.phase like 'before%' and b.outcome is distinct from c.outcome;
  select count(*) filter (where b.outcome is not distinct from c.outcome), count(*) filter (where b.outcome is distinct from c.outcome) into n_same, n_diff
    from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') where b.phase like 'before%';
  raise exception E'EQUIVALENCE: %/% comparisons differ\n%\n\nBEFORE -> AFTER differences:\n%\n\nbefore/after probes: same=% different=% | accounts=% (temporary=%)',
    n_eqfail, n_eq, coalesce(eqfail, '(none)'), coalesce(diffs, '(none)'), n_same, n_diff, (select count(*) from acct), (select count(*) from acct a where a.temp);
end $c$;
