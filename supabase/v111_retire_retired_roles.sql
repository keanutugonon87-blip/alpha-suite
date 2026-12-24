-- v111: Phase 2b, final cleanup of the retired `vice_mayor` and `sails` role names.
-- APPLIED 23 Dec 2026 (owner approved "Approve V111" after the rolled-back test). Written 23 Dec 2026 from the live definitions. Owner answers 23 Dec 2026: both VPs are SAILS officers, so they join the duty roster;
-- the "N officers have duties undone" alert goes to both VPs only (no longer to the Class Mayor); the two old duty rows on retired roles are switched off, not deleted.
-- 1. Duty: v2__duty_notify, v2_duty_overview, v2_duty_save use the roster mayor, vp_internal, vp_external, secretary, treasurer, auditor, marshall, pio.
--    CHANGE FOR PEOPLE: both VPs now appear in the duty overview and get their daily duty alerts; the undone-duties summary goes to the VPs.
--    The two active rows on retired roles in v2_duty_templates (vice_mayor, sails) are set inactive.
-- 2. Dead literals (no account holds these roles, nothing changes): v2_event_order scanner list, v2_vp_routine, policies events_read and profiles_read.
--    profiles_read: the Class Mayor and the Auditor still do not see VP or President profile rows through this policy (they never did, because the old
--    names matched nobody); that stays as it is and is listed as an owner question.
-- 3. Storage policies v2_backups_read, v2_docs_add, v2_docs_read name the two VP roles instead of the Vice Mayor alias (same people), then the alias is removed
--    from v2_has_role. Left alone: v2_docs_remove and v2_receipts_write (Class Mayor and Secretary / Treasurer, no retired names), v2_schema_marks
--    (it checks that the old role name is GONE from the roles check, so it must keep the word).
-- Check: supabase/tests/retire_literals_matrix.sql (rolled back). v2__duty_notify is NOT run in the test (it would send real push alerts); its change is
-- checked by the patch step finding the old text exactly once.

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

-- 1. Duty roster: both VPs replace the retired Vice Mayor; the retired SAILS Officer slot goes.
select pg_temp.patchfn('v2__duty_notify',
  $p$'mayor','vice_mayor','secretary','treasurer','auditor','marshall','sails','pio'$p$,
  $p$'mayor','vp_internal','vp_external','secretary','treasurer','auditor','marshall','pio'$p$);
select pg_temp.patchfn('v2__duty_notify',
  $p$where role in ('mayor', 'vice_mayor') loop$p$,
  $p$where role in ('vp_internal', 'vp_external') loop$p$);
select pg_temp.patchfn('v2_duty_overview',
  $p$'mayor','vice_mayor','secretary','treasurer','auditor','marshall','sails','pio'$p$,
  $p$'mayor','vp_internal','vp_external','secretary','treasurer','auditor','marshall','pio'$p$, 2);
select pg_temp.patchfn('v2_duty_save',
  $p$'mayor','vice_mayor','secretary','treasurer','auditor','marshall','sails','pio'$p$,
  $p$'mayor','vp_internal','vp_external','secretary','treasurer','auditor','marshall','pio'$p$);
update public.v2_duty_templates set active = false where role in ('vice_mayor', 'sails') and active;

-- 2. Dead literals (no account holds these roles): nothing changes for anyone.
select pg_temp.patchfn('v2_event_order',
  $p$'general_marshal', 'marshall', 'sails');$p$,
  $p$'general_marshal', 'marshall');$p$);
select pg_temp.patchfn('v2_vp_routine',
  $p$public.v2_role() in ('vp_internal', 'vice_mayor') then$p$,
  $p$public.v2_role() = 'vp_internal' then$p$);
alter policy events_read on public.v2_events using (public.v2_is_staff() and public.v2__unit_ok(unit_id) and (coalesce(public.v2_role(), '') <> 'secretary' or report_sent_at is not null) and (coalesce(public.v2_role(), '') <> all (array['class_secretary', 'marshall']) or ordered_at is not null));
alter policy profiles_read on public.v2_profiles using (
  user_id = (select auth.uid())
  or public.v2_can('org.see_all')
  or (public.v2_role() = 'auditor' and role = any (array['secretary', 'treasurer', 'class_treasurer', 'class_secretary', 'auditor', 'marshall', 'pio']))
  or (public.v2_role() = 'mayor' and (role = any (array['secretary', 'treasurer', 'auditor', 'pio']) or (role = any (array['class_treasurer', 'class_secretary', 'marshall']) and public.v2__user_in_my_unit(user_id))))
  or (public.v2_role() = 'treasurer' and role = 'class_treasurer')
  or (public.v2_role() = 'secretary' and role = 'class_secretary')
  or (public.v2_role() = 'dept_marshal' and role = 'marshall'));

-- 3. Storage: the Vice Mayor alias in v2_has_role becomes the two VP roles named outright, then the alias goes.
alter policy v2_backups_read on storage.objects using (bucket_id = 'v2-backups' and public.v2_has_role('mayor', 'vp_internal', 'vp_external'));
alter policy v2_docs_add on storage.objects with check (bucket_id = 'v2-docs' and (select public.v2_has_role('mayor', 'vp_internal', 'vp_external', 'secretary')));
alter policy v2_docs_read on storage.objects using (bucket_id = 'v2-docs' and (select public.v2_has_role('mayor', 'vp_internal', 'vp_external', 'secretary')));
select pg_temp.patchfn('v2_has_role',
  $p$
    or (public.v2_role() in ('vp_internal', 'vp_external') and 'vice_mayor' = any(roles))$p$,
  $p$$p$);
