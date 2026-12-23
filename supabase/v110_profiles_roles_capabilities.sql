-- v110: Phase 2b, module 6 (Profiles and roles: accounts and roles, officer links, deputy, sections, student records and PINs, sign-up status, settings,
-- system monitor, secrets, guest codes, audit and backup logs, role logs, help-desk summary, duty list) moves onto the capability layer.
-- APPLIED 23 Dec 2026 (owner approved "Approve V110" after the rolled-back test in two halves). Written 23 Dec 2026 from the live definitions. The list is the one in docs/PHASE2B_REMAINING_MODULES.md (module 6) that the owner
-- approved on 19 Dec 2026, plus ONE addition the plan did not list: duty.manage (sails_president) for the three duty-list functions that only the real
-- President may use (v2_duty_delete, v2_duty_save, v2_duty_remind_now). The three duty read functions (v2_duty_overview, v2_duty_settings,
-- v2_duty_templates_list: a VP or the real President) use settings.duty, whose holders are exactly the same people.
-- Intent: nobody gains or loses anything, EXCEPT accounts whose role resolves to nothing (a student-linked account idle over 30 days such as the PIO, or a
-- signed-in account with no role). v2_set_setting (public_names), v2_unit_add_section, v2_link_officer and v2_unlink_officer skipped their check for them
-- because the old test came out NULL instead of false; they are now refused. In v2_link_officer / v2_unlink_officer the Class Mayor's own-section branch stays
-- exactly as it is, except `me = 'mayor'` becomes `me is not distinct from 'mayor'` so a NULL role is a refusal.
-- Added to the plan's list nothing else; left out on purpose:
--   v2_push_subscribe_staff (any approved officer may subscribe to alerts, not only the VPs and President, so it is not system.monitor) and
--   v2_review_officer_edit (already on v2_can('officers.review_profile')). Also unchanged: who may read whose profile (profiles_read), tickets, the
--   rule inside v2_profile_role_guard that the SAILS President role can be given only when none exists, v2_directive_decide, the Class Mayor branches,
--   row scope (v2__unit_ok), and the duty list's own role names (they are data: 'vice_mayor', 'sails' stay for the final cleanup).
-- HOW THE FUNCTIONS ARE CHANGED: same method as v109 (each live function is read and ONE permission line is replaced; the old text must be found the
-- stated number of times or the whole migration stops). Error messages are kept word for word.
-- Check: supabase/tests/profiles_roles_matrix_a.sql and _b.sql (backup and secret rotation are not probed live: their capabilities are compared with the old rules,
-- and patchfn proves the old line was there).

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

-- Undo (commented). Capabilities and rows:
-- delete from public.v2_role_capabilities where capability in (select code from public.v2_capabilities where code in ('accounts.manage', 'officers.link_any', 'deputy.manage', 'units.add_section', 'members.manage', 'members.pin_view', 'members.pin_reset', 'signups.view', 'settings.write', 'settings.duty', 'settings.public_names', 'system.monitor', 'system.secrets', 'guest.manage', 'audit.view', 'backup.view', 'roles.log_view', 'help.log_view', 'duty.manage'));
-- delete from public.v2_capabilities where code in ('accounts.manage', 'officers.link_any', 'deputy.manage', 'units.add_section', 'members.manage', 'members.pin_view', 'members.pin_reset', 'signups.view', 'settings.write', 'settings.duty', 'settings.public_names', 'system.monitor', 'system.secrets', 'guest.manage', 'audit.view', 'backup.view', 'roles.log_view', 'help.log_view', 'duty.manage');
-- Functions (needs the patchfn helper from section 4 created first):
-- select pg_temp.patchfn('v2_profile_role_guard', $p$if not public.v2_can('accounts.manage') then raise exception 'Only the SAILS President manages accounts and roles'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President manages accounts and roles'$p$);
-- select pg_temp.patchfn('v2_delete_account', $p$if not public.v2_can('accounts.manage') then raise exception 'Only the SAILS President can remove accounts'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can remove accounts'$p$);
-- select pg_temp.patchfn('v2_deputy_set', $p$if not public.v2_can('deputy.manage') then raise exception 'Only the SAILS President names a deputy'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President names a deputy'$p$);
-- select pg_temp.patchfn('v2_deputy_revoke', $p$if not public.v2_can('deputy.manage') then raise exception 'Only the SAILS President ends a deputy'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President ends a deputy'$p$);
-- select pg_temp.patchfn('v2_deputy_status', $p$(d.user_id = auth.uid() or public.v2_can('deputy.manage'))$p$, $p$(d.user_id = auth.uid() or public.v2_is_real_president())$p$);
-- select pg_temp.patchfn('v2_unit_add_section', $p$if not public.v2_can('units.add_section') then raise exception 'Only the SAILS President or VP Internal can add a section'$p$, $p$if not (public.v2_is_real_president() or public.v2_role() = 'vp_internal') then raise exception 'Only the SAILS President or VP Internal can add a section'$p$);
-- select pg_temp.patchfn('v2_link_officer', $p$if not (public.v2_can('officers.link_any')$p$, $p$if not (public.v2_is_real_president() or me = 'vp_internal'$p$);
-- select pg_temp.patchfn('v2_link_officer', $p$or (me is not distinct from 'mayor' and public.v2__unit_ok(mu)$p$, $p$or (me = 'mayor' and public.v2__unit_ok(mu)$p$);
-- select pg_temp.patchfn('v2_unlink_officer', $p$if not (public.v2_can('officers.link_any')$p$, $p$if not (public.v2_is_real_president() or me = 'vp_internal'$p$);
-- select pg_temp.patchfn('v2_unlink_officer', $p$or (me is not distinct from 'mayor' and exists (select 1 from public.v2_member_accounts a$p$, $p$or (me = 'mayor' and exists (select 1 from public.v2_member_accounts a$p$);
-- select pg_temp.patchfn('v2_pin_members', $p$if not public.v2_can('members.pin_view') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('mayor', 'vice_mayor', 'treasurer', 'secretary', 'auditor') or public.v2_is_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_signup_status', $p$if not public.v2_can('signups.view') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('mayor', 'vice_mayor', 'secretary', 'treasurer') or public.v2_is_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_reset_member_pin', $p$if not public.v2_can('members.pin_reset') then raise exception 'Only the Mayor or Treasurer can reset a PIN'$p$, $p$if not (public.v2_has_role('mayor', 'treasurer') or public.v2_is_real_president()) then raise exception 'Only the Mayor or Treasurer can reset a PIN'$p$);
-- select pg_temp.patchfn('v2_set_setting', $p$if not public.v2_can('settings.write') then raise exception 'Only the SAILS President can change this'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can change this'$p$);
-- select pg_temp.patchfn('v2_set_setting', $p$if not public.v2_can('settings.duty') then raise exception 'Only a SAILS VP or the President can change this'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Only a SAILS VP or the President can change this'$p$, 2);
-- select pg_temp.patchfn('v2_set_setting', $p$if not public.v2_can('settings.public_names') then raise exception 'Only the SAILS Secretary, PIO or the President can change this'$p$, $p$if not (public.v2_role() in ('secretary', 'pio') or public.v2_is_real_president()) then raise exception 'Only the SAILS Secretary, PIO or the President can change this'$p$);
-- select pg_temp.patchfn('v2_health', $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_login_stats', $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_security_overview', $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_watchdog_check', $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_guest_list', $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_officer_links', $p$if not public.v2_can('system.monitor') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_backup_now', $p$if not public.v2_can('system.monitor') then raise exception 'Only the Mayor or Vice Mayor can start a backup'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Only the Mayor or Vice Mayor can start a backup'$p$);
-- select pg_temp.patchfn('v2_rotate_hook_secret', $p$if not public.v2_can('system.secrets') then raise exception 'Only the SAILS President can do this'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can do this'$p$);
-- select pg_temp.patchfn('v2_guest_create', $p$if not public.v2_can('guest.manage') then raise exception 'Only the SAILS President can make guest codes'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can make guest codes'$p$);
-- select pg_temp.patchfn('v2_guest_revoke', $p$if not public.v2_can('guest.manage') then raise exception 'Only the SAILS President can cancel a guest code'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the SAILS President can cancel a guest code'$p$);
-- select pg_temp.patchfn('v2_help_log_summary', $p$if not public.v2_can('help.log_view') then raise exception 'Staff only'$p$, $p$if not (public.v2_has_role('secretary', 'vp_internal') or public.v2_is_president()) then raise exception 'Staff only'$p$);
-- select pg_temp.patchfn('v2_duty_overview', $p$if not public.v2_can('settings.duty') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_duty_settings', $p$if not public.v2_can('settings.duty') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_duty_templates_list', $p$if not public.v2_can('settings.duty') then raise exception 'Not allowed'$p$, $p$if not (public.v2_has_role('vice_mayor') or public.v2_is_real_president()) then raise exception 'Not allowed'$p$);
-- select pg_temp.patchfn('v2_duty_delete', $p$if not public.v2_can('duty.manage') then raise exception 'Only the President can change the duty list'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the President can change the duty list'$p$);
-- select pg_temp.patchfn('v2_duty_save', $p$if not public.v2_can('duty.manage') then raise exception 'Only the President can change the duty list'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the President can change the duty list'$p$);
-- select pg_temp.patchfn('v2_duty_remind_now', $p$if not public.v2_can('duty.manage') then raise exception 'Only the President can do this'$p$, $p$if not public.v2_is_real_president() then raise exception 'Only the President can do this'$p$);
-- Old policies (as read from the live database on 23 Dec 2026):
-- alter policy adminlog_read on public.v2_admin_log using (v2_is_president());
-- alter policy rlog_read on public.v2_role_log using (v2_is_president());
-- alter policy audit_read on public.v2_audit using (v2_has_role(VARIADIC ARRAY['auditor'::text, 'vice_mayor'::text]));
-- alter policy v2_backup_log_read on public.v2_backup_log using (v2_has_role(VARIADIC ARRAY['vice_mayor'::text]));
-- alter policy deputy_read on public.v2_deputy using (((user_id = auth.uid()) OR v2_is_real_president()));
-- alter policy members_write_del on public.v2_members using ((v2_has_role(VARIADIC ARRAY['mayor'::text, 'vice_mayor'::text, 'secretary'::text]) AND v2__unit_ok(unit_id)));
-- alter policy members_write_ins on public.v2_members with check ((v2_has_role(VARIADIC ARRAY['mayor'::text, 'vice_mayor'::text, 'secretary'::text]) AND v2__unit_ok(unit_id)));
-- alter policy members_write_upd on public.v2_members using ((v2_has_role(VARIADIC ARRAY['mayor'::text, 'vice_mayor'::text, 'secretary'::text]) AND v2__unit_ok(unit_id))) with check ((v2_has_role(VARIADIC ARRAY['mayor'::text, 'vice_mayor'::text, 'secretary'::text]) AND v2__unit_ok(unit_id)));
-- alter policy profiles_mayor_del on public.v2_profiles using (((user_id <> ( SELECT auth.uid() AS uid)) AND v2_is_real_president()));
-- alter policy profiles_mayor_upd on public.v2_profiles using (((user_id = ( SELECT auth.uid() AS uid)) OR v2_is_real_president())) with check (((user_id = ( SELECT auth.uid() AS uid)) OR v2_is_real_president()));
-- alter policy set_write_del on public.v2_settings using (v2_is_real_president());
-- alter policy set_write_ins on public.v2_settings with check (v2_is_real_president());
-- alter policy set_write_upd on public.v2_settings using (v2_is_real_president()) with check (v2_is_real_president());
