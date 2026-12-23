-- Rolled-back test for v110 (nothing is saved: the script ends with an exception). Paste into execute_sql as one query.
-- Prints: capability equivalence against the old rules, then before/after differences for functions, reads and writes.
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table eqres(who text, cap text, got boolean, want boolean);
create temp table seedinfo(mid uuid, unit uuid, ct uuid);
do $s$
declare r text; uid uuid; un uuid; mid uuid; ct uuid;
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
  select user_id into ct from acct where role = 'class_treasurer' limit 1;
  insert into seedinfo values (mid, un, ct);
end $s$;
create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  raise exception 'OK';
exception when others then
  if sqlerrm = 'OK' then return 'passed'; end if;
  if sqlerrm like 'Only %' or sqlerrm in ('Not allowed', 'Staff only') or sqlerrm like 'You can link only%' or sqlerrm like 'You can unlink only%' then return 'blocked'; end if;
  return 'passed';
end $f$;
create function pg_temp.val(p_sql text) returns text language plpgsql as $f$
declare v text;
begin
  execute p_sql into v;
  return coalesce(left(v, 200), '(null)');
exception when others then
  return 'err:' || left(sqlerrm, 60);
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
    insert into res values (p, a.user_id, 'fn: profile role guard (change another role)', pg_temp.try($q$update public.v2_profiles set role = 'pio' where user_id = (select user_id from public.v2_profiles where user_id <> auth.uid() and role is distinct from 'pio' order by user_id limit 1)$q$));
    insert into res values (p, a.user_id, 'fn: delete account', pg_temp.try($q$select public.v2_delete_account(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: deputy set', pg_temp.try($q$select public.v2_deputy_set(gen_random_uuid(), current_date, current_date + 1)$q$));
    insert into res values (p, a.user_id, 'fn: deputy revoke', pg_temp.try($q$select public.v2_deputy_revoke()$q$));
    insert into res values (p, a.user_id, 'fn: add section', pg_temp.try($q$select public.v2_unit_add_section(1, 'zzsec')$q$));
    insert into res values (p, a.user_id, 'fn: link officer', pg_temp.try(format($q$select public.v2_link_officer(%L, coalesce((select id from public.v2_members where status = 'active' and unit_id = public.v2__my_unit() limit 1), %L))$q$, si.ct, si.mid)));
    insert into res values (p, a.user_id, 'fn: unlink officer', pg_temp.try(format($q$select public.v2_unlink_officer(%L)$q$, si.ct)));
    insert into res values (p, a.user_id, 'fn: pin members', pg_temp.try($q$select public.v2_pin_members()$q$));
    insert into res values (p, a.user_id, 'fn: signup status', pg_temp.try($q$select public.v2_signup_status()$q$));
    insert into res values (p, a.user_id, 'fn: reset member pin', pg_temp.try(format($q$select public.v2_reset_member_pin(%L)$q$, si.mid)));
    insert into res values (p, a.user_id, 'fn: set setting (require_login)', pg_temp.try($q$select public.v2_set_setting('require_login', coalesce((select value from public.v2_settings where key = 'require_login'), 'off'))$q$));
    insert into res values (p, a.user_id, 'fn: set setting (duty_alerts)', pg_temp.try($q$select public.v2_set_setting('duty_alerts', 'on')$q$));
    insert into res values (p, a.user_id, 'fn: set setting (duty_morning)', pg_temp.try($q$select public.v2_set_setting('duty_morning', '06:30')$q$));
    insert into res values (p, a.user_id, 'fn: set setting (duty_followup)', pg_temp.try($q$select public.v2_set_setting('duty_followup', '16:00')$q$));
    insert into res values (p, a.user_id, 'fn: set setting (public_names)', pg_temp.try($q$select public.v2_set_setting('public_names', 'full')$q$));
    insert into res values (p, a.user_id, 'fn: health', pg_temp.try($q$select public.v2_health()$q$));
    insert into res values (p, a.user_id, 'fn: login stats', pg_temp.try($q$select public.v2_login_stats()$q$));
    insert into res values (p, a.user_id, 'fn: security overview', pg_temp.try($q$select public.v2_security_overview()$q$));
    insert into res values (p, a.user_id, 'fn: watchdog check', pg_temp.try($q$select public.v2_watchdog_check()$q$));
    insert into res values (p, a.user_id, 'fn: guest list', pg_temp.try($q$select public.v2_guest_list()$q$));
    insert into res values (p, a.user_id, 'fn: officer links', pg_temp.try($q$select public.v2_officer_links()$q$));
    insert into res values (p, a.user_id, 'fn: guest create', pg_temp.try($q$select public.v2_guest_create('zz guest', 1)$q$));
    insert into res values (p, a.user_id, 'fn: guest revoke', pg_temp.try($q$select public.v2_guest_revoke(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: help log summary', pg_temp.try($q$select public.v2_help_log_summary(14)$q$));
    insert into res values (p, a.user_id, 'fn: duty overview', pg_temp.try($q$select public.v2_duty_overview()$q$));
    insert into res values (p, a.user_id, 'fn: duty settings', pg_temp.try($q$select public.v2_duty_settings()$q$));
    insert into res values (p, a.user_id, 'fn: duty templates list', pg_temp.try($q$select public.v2_duty_templates_list()$q$));
    insert into res values (p, a.user_id, 'fn: duty delete', pg_temp.try($q$select public.v2_duty_delete(gen_random_uuid())$q$));
    insert into res values (p, a.user_id, 'fn: duty save (stops at officer post)', pg_temp.try($q$select public.v2_duty_save(null, 'zz', 'zz', null, 'daily', null, null, null, true)$q$));
    insert into res values (p, a.user_id, 'fn: duty remind now (stops at unknown reminder)', pg_temp.try($q$select public.v2_duty_remind_now('zz')$q$));
    insert into res values (p, a.user_id, 'val: deputy status (value)', pg_temp.val($q$select public.v2_deputy_status()::text$q$));
    insert into res values (p, a.user_id, 'write: profiles update other', pg_temp.wprobe($q$update public.v2_profiles set full_name = full_name where user_id <> auth.uid()$q$));
    insert into res values (p, a.user_id, 'write: profiles update own', pg_temp.wprobe($q$update public.v2_profiles set full_name = full_name where user_id = auth.uid()$q$));
    insert into res values (p, a.user_id, 'write: profiles delete one other', pg_temp.wprobe($q$delete from public.v2_profiles where user_id = (select user_id from public.v2_profiles where user_id <> auth.uid() order by user_id limit 1)$q$));
    insert into res values (p, a.user_id, 'write: members insert', pg_temp.wprobe(format($q$insert into public.v2_members(student_no, full_name, unit_id) values ('zz-110', 'zz', %L)$q$, si.unit)));
    insert into res values (p, a.user_id, 'write: members update', pg_temp.wprobe(format($q$update public.v2_members set full_name = full_name where id = %L$q$, si.mid)));
    insert into res values (p, a.user_id, 'write: members delete', pg_temp.wprobe(format($q$delete from public.v2_members where id = %L$q$, si.mid)));
    insert into res values (p, a.user_id, 'write: settings insert', pg_temp.wprobe($q$insert into public.v2_settings(key, value) values ('zz-test', 'zz')$q$));
    insert into res values (p, a.user_id, 'write: settings update', pg_temp.wprobe($q$update public.v2_settings set value = value where true$q$));
    insert into res values (p, a.user_id, 'write: settings delete', pg_temp.wprobe($q$delete from public.v2_settings where true$q$));
    for t in select unnest(array['v2_profiles', 'v2_members', 'v2_settings', 'v2_audit', 'v2_backup_log', 'v2_admin_log', 'v2_role_log', 'v2_deputy']) loop insert into res values (p, a.user_id, 'read: ' || t, pg_temp.rd(t)); end loop;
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
insert into public.v2_capabilities(code, module, label, note) values
  ('accounts.manage', 'accounts', 'Change roles, remove accounts, edit other people''s profiles', 'sails_president'),
  ('officers.link_any', 'officers', 'Link or unlink any officer account to a student', 'sails_president, vp_internal'),
  ('deputy.manage', 'deputy', 'Name and end the President''s deputy', 'sails_president'),
  ('units.add_section', 'units', 'Add a class section', 'sails_president, vp_internal'),
  ('members.manage', 'members', 'Add, change and remove students (own section only unless SAILS-wide)', 'mayor, vp_internal, vp_external, secretary'),
  ('members.pin_view', 'members', 'See which students have a PIN set', 'mayor, vp_internal, vp_external, treasurer, class_treasurer, secretary, auditor, president'),
  ('members.pin_reset', 'members', 'Reset a student''s PIN', 'mayor, treasurer, class_treasurer, sails_president'),
  ('signups.view', 'signups', 'See student sign-up status', 'mayor, vp_internal, vp_external, secretary, treasurer, class_treasurer, president'),
  ('settings.write', 'settings', 'Write app settings directly; turn login on or off', 'sails_president'),
  ('settings.duty', 'settings', 'Change the duty alert settings; see the duty list overview', 'vp_internal, vp_external, sails_president'),
  ('settings.public_names', 'settings', 'Choose full names or initials on the public pages', 'secretary, pio, sails_president'),
  ('system.monitor', 'system', 'See system health, login stats, security overview, guest codes, officer links; start a backup', 'vp_internal, vp_external, president'),
  ('system.secrets', 'system', 'Rotate the push hook secret', 'sails_president'),
  ('guest.manage', 'guest', 'Make and cancel guest codes', 'sails_president'),
  ('audit.view', 'audit', 'Read the audit trail', 'auditor, vp_internal, vp_external'),
  ('backup.view', 'backup', 'Read the backup log', 'vp_internal, vp_external'),
  ('roles.log_view', 'roles', 'Read the admin log and the role change log', 'president'),
  ('help.log_view', 'help', 'Read the help desk usage summary', 'secretary, vp_internal, president'),
  ('duty.manage', 'duty', 'Change the duty list and send duty reminders now', 'sails_president');

insert into public.v2_role_capabilities(role, capability) values
  ('sails_president','accounts.manage'), ('sails_president','officers.link_any'), ('vp_internal','officers.link_any'),
  ('sails_president','deputy.manage'), ('sails_president','units.add_section'), ('vp_internal','units.add_section'), ('mayor','members.manage'),
  ('vp_internal','members.manage'), ('vp_external','members.manage'), ('secretary','members.manage'), ('mayor','members.pin_view'),
  ('vp_internal','members.pin_view'), ('vp_external','members.pin_view'), ('treasurer','members.pin_view'), ('class_treasurer','members.pin_view'),
  ('secretary','members.pin_view'), ('auditor','members.pin_view'), ('president','members.pin_view'), ('mayor','members.pin_reset'),
  ('treasurer','members.pin_reset'), ('class_treasurer','members.pin_reset'), ('sails_president','members.pin_reset'), ('mayor','signups.view'),
  ('vp_internal','signups.view'), ('vp_external','signups.view'), ('secretary','signups.view'), ('treasurer','signups.view'),
  ('class_treasurer','signups.view'), ('president','signups.view'), ('sails_president','settings.write'), ('vp_internal','settings.duty'),
  ('vp_external','settings.duty'), ('sails_president','settings.duty'), ('secretary','settings.public_names'), ('pio','settings.public_names'),
  ('sails_president','settings.public_names'), ('vp_internal','system.monitor'), ('vp_external','system.monitor'), ('president','system.monitor'),
  ('sails_president','system.secrets'), ('sails_president','guest.manage'), ('auditor','audit.view'), ('vp_internal','audit.view'),
  ('vp_external','audit.view'), ('vp_internal','backup.view'), ('vp_external','backup.view'), ('president','roles.log_view'),
  ('secretary','help.log_view'), ('vp_internal','help.log_view'), ('president','help.log_view'), ('sails_president','duty.manage');

alter policy adminlog_read on public.v2_admin_log using (public.v2_can('roles.log_view'));
alter policy rlog_read on public.v2_role_log using (public.v2_can('roles.log_view'));
alter policy audit_read on public.v2_audit using (public.v2_can('audit.view'));
alter policy v2_backup_log_read on public.v2_backup_log using (public.v2_can('backup.view'));
alter policy deputy_read on public.v2_deputy using (user_id = auth.uid() or public.v2_can('deputy.manage'));
alter policy members_write_del on public.v2_members using (public.v2_can('members.manage') and public.v2__unit_ok(unit_id));
alter policy members_write_ins on public.v2_members with check (public.v2_can('members.manage') and public.v2__unit_ok(unit_id));
alter policy members_write_upd on public.v2_members using (public.v2_can('members.manage') and public.v2__unit_ok(unit_id)) with check (public.v2_can('members.manage') and public.v2__unit_ok(unit_id));
alter policy profiles_mayor_del on public.v2_profiles using (user_id <> (select auth.uid()) and public.v2_can('accounts.manage'));
alter policy profiles_mayor_upd on public.v2_profiles using (user_id = (select auth.uid()) or public.v2_can('accounts.manage')) with check (user_id = (select auth.uid()) or public.v2_can('accounts.manage'));
alter policy set_write_del on public.v2_settings using (public.v2_can('settings.write'));
alter policy set_write_ins on public.v2_settings with check (public.v2_can('settings.write'));
alter policy set_write_upd on public.v2_settings using (public.v2_can('settings.write')) with check (public.v2_can('settings.write'));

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

select pg_temp.patchfn('v2_profile_role_guard',
  $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President manages accounts and roles'$p$,
  $p$if not public.v2_can('accounts.manage') then raise exception 'Only the SAILS President manages accounts and roles'$p$);
select pg_temp.patchfn('v2_delete_account',
  $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can remove accounts'$p$,
  $p$if not public.v2_can('accounts.manage') then raise exception 'Only the SAILS President can remove accounts'$p$);
select pg_temp.patchfn('v2_deputy_set',
  $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President names a deputy'$p$,
  $p$if not public.v2_can('deputy.manage') then raise exception 'Only the SAILS President names a deputy'$p$);
select pg_temp.patchfn('v2_deputy_revoke',
  $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President ends a deputy'$p$,
  $p$if not public.v2_can('deputy.manage') then raise exception 'Only the SAILS President ends a deputy'$p$);
select pg_temp.patchfn('v2_deputy_status',
  $p$(d.user_id = auth.uid() or public.v2_is_real_president())$p$,
  $p$(d.user_id = auth.uid() or public.v2_can('deputy.manage'))$p$);
select pg_temp.patchfn('v2_unit_add_section',
  $p$if not (public.v2_is_real_president() or public.v2_role() = 'vp_internal') then raise exception 'Only the SAILS President or VP Internal can add a section'$p$,
  $p$if not public.v2_can('units.add_section') then raise exception 'Only the SAILS President or VP Internal can add a section'$p$);
select pg_temp.patchfn('v2_link_officer',
  $p$if not (public.v2_is_real_president() or me = 'vp_internal'$p$,
  $p$if not (public.v2_can('officers.link_any')$p$);
select pg_temp.patchfn('v2_link_officer',
  $p$or (me = 'mayor' and public.v2__unit_ok(mu)$p$,
  $p$or (me is not distinct from 'mayor' and public.v2__unit_ok(mu)$p$);
select pg_temp.patchfn('v2_unlink_officer',
  $p$if not (public.v2_is_real_president() or me = 'vp_internal'$p$,
  $p$if not (public.v2_can('officers.link_any')$p$);
select pg_temp.patchfn('v2_unlink_officer',
  $p$or (me = 'mayor' and exists (select 1 from public.v2_member_accounts a$p$,
  $p$or (me is not distinct from 'mayor' and exists (select 1 from public.v2_member_accounts a$p$);
select pg_temp.patchfn('v2_pin_members',
  $p$if not (public.v2_has_role('mayor', 'vice_mayor', 'treasurer', 'secretary', 'auditor') or public.v2_is_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('members.pin_view') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_signup_status',
  $p$if not (public.v2_has_role('mayor', 'vice_mayor', 'secretary', 'treasurer') or public.v2_is_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('signups.view') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_reset_member_pin',
  $p$if not (public.v2_has_role('mayor', 'treasurer') or public.v2_is_real_president()) then raise exception 'Only the Mayor or Treasurer can reset a PIN'$p$,
  $p$if not public.v2_can('members.pin_reset') then raise exception 'Only the Mayor or Treasurer can reset a PIN'$p$);
select pg_temp.patchfn('v2_set_setting',
  $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can change this'$p$,
  $p$if not public.v2_can('settings.write') then raise exception 'Only the SAILS President can change this'$p$);
select pg_temp.patchfn('v2_set_setting',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Only a SAILS VP or the President can change this'$p$,
  $p$if not public.v2_can('settings.duty') then raise exception 'Only a SAILS VP or the President can change this'$p$, 2);
select pg_temp.patchfn('v2_set_setting',
  $p$if not (public.v2_role() in ('secretary', 'pio') or public.v2_is_real_president()) then raise exception 'Only the SAILS Secretary, PIO or the President can change this'$p$,
  $p$if not public.v2_can('settings.public_names') then raise exception 'Only the SAILS Secretary, PIO or the President can change this'$p$);
select pg_temp.patchfn('v2_health',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_login_stats',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_security_overview',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_watchdog_check',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_guest_list',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_officer_links',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_backup_now',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Only the Mayor or Vice Mayor can start a backup'$p$,
  $p$if not public.v2_can('system.monitor') then raise exception 'Only the Mayor or Vice Mayor can start a backup'$p$);
select pg_temp.patchfn('v2_rotate_hook_secret',
  $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can do this'$p$,
  $p$if not public.v2_can('system.secrets') then raise exception 'Only the SAILS President can do this'$p$);
select pg_temp.patchfn('v2_guest_create',
  $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can make guest codes'$p$,
  $p$if not public.v2_can('guest.manage') then raise exception 'Only the SAILS President can make guest codes'$p$);
select pg_temp.patchfn('v2_guest_revoke',
  $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can cancel a guest code'$p$,
  $p$if not public.v2_can('guest.manage') then raise exception 'Only the SAILS President can cancel a guest code'$p$);
select pg_temp.patchfn('v2_help_log_summary',
  $p$if not (public.v2_has_role('secretary', 'vp_internal') or public.v2_is_president()) then raise exception 'Staff only'$p$,
  $p$if not public.v2_can('help.log_view') then raise exception 'Staff only'$p$);
select pg_temp.patchfn('v2_duty_overview',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('settings.duty') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_duty_settings',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('settings.duty') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_duty_templates_list',
  $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Not allowed'$p$,
  $p$if not public.v2_can('settings.duty') then raise exception 'Not allowed'$p$);
select pg_temp.patchfn('v2_duty_delete',
  $p$if not public.v2_is_real_president() then raise exception 'Only the President can change the duty list'$p$,
  $p$if not public.v2_can('duty.manage') then raise exception 'Only the President can change the duty list'$p$);
select pg_temp.patchfn('v2_duty_save',
  $p$if not public.v2_is_real_president() then raise exception 'Only the President can change the duty list'$p$,
  $p$if not public.v2_can('duty.manage') then raise exception 'Only the President can change the duty list'$p$);
select pg_temp.patchfn('v2_duty_remind_now',
  $p$if not public.v2_is_real_president() then raise exception 'Only the President can do this'$p$,
  $p$if not public.v2_can('duty.manage') then raise exception 'Only the President can do this'$p$);

select pg_temp.snap('after');
select pg_temp.deputy_run('after_dep_vpi', 'vp_internal');
select pg_temp.deputy_run('after_dep_gm', 'general_marshal');
create temp table eqdef(cap text, old_rule text);
insert into eqdef values
  ($q$accounts.manage$q$, $q$public.v2_is_real_president()$q$),
  ($q$officers.link_any$q$, $q$public.v2_is_real_president() or public.v2_role() = 'vp_internal'$q$),
  ($q$deputy.manage$q$, $q$public.v2_is_real_president()$q$),
  ($q$units.add_section$q$, $q$public.v2_is_real_president() or public.v2_role() = 'vp_internal'$q$),
  ($q$members.manage$q$, $q$public.v2_has_role('mayor','vice_mayor','secretary')$q$),
  ($q$members.pin_view$q$, $q$public.v2_has_role('mayor','vice_mayor','treasurer','secretary','auditor') or public.v2_is_president()$q$),
  ($q$members.pin_reset$q$, $q$public.v2_has_role('mayor','treasurer') or public.v2_is_real_president()$q$),
  ($q$signups.view$q$, $q$public.v2_has_role('mayor','vice_mayor','secretary','treasurer') or public.v2_is_president()$q$),
  ($q$settings.write$q$, $q$public.v2_is_real_president()$q$),
  ($q$settings.duty$q$, $q$public.v2_has_role('vice_mayor') or public.v2_is_real_president()$q$),
  ($q$settings.public_names$q$, $q$public.v2_role() in ('secretary','pio') or public.v2_is_real_president()$q$),
  ($q$system.monitor$q$, $q$public.v2_has_role('vice_mayor') or public.v2_is_president()$q$),
  ($q$system.secrets$q$, $q$public.v2_is_real_president()$q$),
  ($q$guest.manage$q$, $q$public.v2_is_real_president()$q$),
  ($q$audit.view$q$, $q$public.v2_has_role('auditor','vice_mayor')$q$),
  ($q$backup.view$q$, $q$public.v2_has_role('vice_mayor')$q$),
  ($q$roles.log_view$q$, $q$public.v2_is_president()$q$),
  ($q$help.log_view$q$, $q$public.v2_has_role('secretary','vp_internal') or public.v2_is_president()$q$),
  ($q$duty.manage$q$, $q$public.v2_is_real_president()$q$);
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
  raise exception E'EQUIVALENCE: % comparisons, % differ\n%\n\nBEFORE -> AFTER: % comparisons, % differ\n%',
    teq, neq, coalesce(diffs, '(none)'), ncomp, nd,
    coalesce((select string_agg(format('[%s] %s (%s) %s: %s -> %s', b.phase, coalesce(a.role, 'no role'), a.label, b.probe, b.outcome, c.outcome), E'\n' order by b.phase, a.role nulls first, a.label, b.probe)
      from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') join acct a on a.user_id = b.user_id
      where b.phase like 'before%' and b.outcome is distinct from c.outcome), '(none)');
end $c$;
