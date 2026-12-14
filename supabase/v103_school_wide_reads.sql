-- v103: school-wide read rules no longer include the Class Mayor. APPLIED to the live database on 14 Dec 2026 (migration v103_school_wide_reads).
-- Class governance is a small body inside the classroom and answers to SAILS (review of 14 Dec 2026, Finding 2).
-- Nine of the ten read rules simply drop the Class Mayor. The tenth (profiles_read) keeps the Class Mayor's view of the
-- SAILS officers they answer to, and limits class officers to the Class Mayor's own section.
-- Nothing else changes: every other role keeps exactly the access it has today (see supabase/tests/school_wide_reads_matrix.sql).
-- Undo: the old rules are at the end of this file, commented out (taken from the live database on 14 Dec 2026).

-- 1. Audit log: Auditor and the VPs.
drop policy if exists audit_read on public.v2_audit;
create policy audit_read on public.v2_audit for select to authenticated
  using (public.v2_has_role(variadic array['auditor', 'vice_mayor']));

-- 2. Backup log: the VPs.
drop policy if exists v2_backup_log_read on public.v2_backup_log;
create policy v2_backup_log_read on public.v2_backup_log for select to authenticated
  using (public.v2_has_role(variadic array['vice_mayor']));

-- 3. Officer edits: the person who submitted it, and the VPs.
drop policy if exists officer_edits_read on public.v2_officer_edits;
create policy officer_edits_read on public.v2_officer_edits for select to public
  using (submitted_by = (select auth.uid()) or public.v2_has_role(variadic array['vice_mayor']));

-- 4. Office records: staff read what is not confidential; only the Secretary and the Auditor read confidential ones.
drop policy if exists office_read on public.v2_office_records;
create policy office_read on public.v2_office_records for select to authenticated
  using (public.v2_is_staff() and ((not confidential) or public.v2_role() = any (array['secretary', 'auditor'])));

-- 5. Procurement and its photos: the President, the VPs, the Secretary and the Treasurer.
drop policy if exists proc_read on public.v2_procurement;
create policy proc_read on public.v2_procurement for select to authenticated
  using (public.v2_is_president() or public.v2_role() = any (array['vp_internal', 'vp_external', 'secretary', 'treasurer']));
drop policy if exists procphotos_read on public.v2_procurement_photos;
create policy procphotos_read on public.v2_procurement_photos for select to authenticated
  using (public.v2_is_president() or public.v2_role() = any (array['vp_internal', 'vp_external', 'secretary', 'treasurer']));

-- 6. Trash: the Secretary.
drop policy if exists trash_read on public.v2_trash;
create policy trash_read on public.v2_trash for select to authenticated
  using (public.v2_has_role(variadic array['secretary']));

-- 7. Record requests: the Secretary and the Auditor for requests to the Secretary; the Treasurer and the Auditor for the Treasurer.
drop policy if exists record_requests_read on public.v2_record_requests;
create policy record_requests_read on public.v2_record_requests for select to authenticated
  using (((to_role = 'secretary') and public.v2_has_role(variadic array['secretary', 'auditor']))
      or ((to_role = 'treasurer') and public.v2_role() = any (array['treasurer', 'auditor'])));

-- 8. Directives: the person it is for, the person who issued it, and the President. A Class Mayor no longer reads
--    directives addressed to SAILS officers.
drop policy if exists dir_read on public.v2_directives;
create policy dir_read on public.v2_directives for select to authenticated
  using (assignee_id = auth.uid() or issued_by = auth.uid() or public.v2_is_president());

-- 9 and 10. Profiles. Helper: is this user a seat holder in my own section? (security definer so the rule cannot loop on itself)
create or replace function public.v2__user_in_my_unit(p_user uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_user is not null and exists (
    select 1 from public.v2_seat_holders s
    where s.user_id = p_user and s.status in ('active', 'acting') and s.unit_id is not null and s.unit_id = public.v2__my_unit())
$$;
revoke execute on function public.v2__user_in_my_unit(uuid) from public, anon;
grant execute on function public.v2__user_in_my_unit(uuid) to authenticated;

drop policy if exists profiles_read on public.v2_profiles;
create policy profiles_read on public.v2_profiles for select to authenticated using (
     user_id = (select auth.uid())
  or public.v2_is_president()
  or public.v2_role() = any (array['vp_internal', 'vp_external', 'general_marshal'])
  or (public.v2_role() = 'auditor' and role = any (array['vice_mayor', 'secretary', 'treasurer', 'class_treasurer', 'class_secretary', 'auditor', 'marshall', 'pio', 'sails']))
  -- Class Mayor: the SAILS officers they answer to (unchanged), and class officers only in their own section (new)
  or (public.v2_role() = 'mayor' and (
        role = any (array['vice_mayor', 'secretary', 'treasurer', 'auditor', 'pio', 'sails'])
        or (role = any (array['class_treasurer', 'class_secretary', 'marshall']) and public.v2__user_in_my_unit(user_id))))
  or (public.v2_role() = 'treasurer' and role = 'class_treasurer')
  or (public.v2_role() = 'secretary' and role = 'class_secretary')
  or (public.v2_role() = 'dept_marshal' and role = 'marshall'));

-- ===== UNDO (old rules, commented out) =====
-- drop policy audit_read on public.v2_audit; create policy audit_read on public.v2_audit for select to authenticated using (public.v2_has_role(variadic array['mayor','auditor','vice_mayor']));
-- drop policy v2_backup_log_read on public.v2_backup_log; create policy v2_backup_log_read on public.v2_backup_log for select to authenticated using (public.v2_has_role(variadic array['mayor','vice_mayor']));
-- drop policy officer_edits_read on public.v2_officer_edits; create policy officer_edits_read on public.v2_officer_edits for select to public using (submitted_by = (select auth.uid()) or public.v2_has_role(variadic array['mayor','vice_mayor']));
-- drop policy office_read on public.v2_office_records; create policy office_read on public.v2_office_records for select to authenticated using (public.v2_is_staff() and ((not confidential) or public.v2_role() = any (array['mayor','secretary','auditor'])));
-- drop policy proc_read on public.v2_procurement; create policy proc_read on public.v2_procurement for select to authenticated using (public.v2_is_president() or public.v2_role() = any (array['vp_internal','vp_external','secretary','treasurer','mayor']));
-- drop policy procphotos_read on public.v2_procurement_photos; create policy procphotos_read on public.v2_procurement_photos for select to authenticated using (public.v2_is_president() or public.v2_role() = any (array['vp_internal','vp_external','secretary','treasurer','mayor']));
-- drop policy trash_read on public.v2_trash; create policy trash_read on public.v2_trash for select to authenticated using (public.v2_has_role(variadic array['secretary','mayor']));
-- drop policy record_requests_read on public.v2_record_requests; create policy record_requests_read on public.v2_record_requests for select to authenticated using (((to_role = 'secretary') and public.v2_has_role(variadic array['secretary','mayor','auditor'])) or ((to_role = 'treasurer') and public.v2_role() = any (array['treasurer','mayor','auditor'])));
-- drop policy dir_read on public.v2_directives; create policy dir_read on public.v2_directives for select to authenticated using ((assignee_id = auth.uid()) or (issued_by = auth.uid()) or public.v2_is_president() or ((public.v2_role() = 'mayor') and (assignee_role = any (array['vice_mayor','secretary','treasurer','auditor','marshall','sails','pio']))));
-- drop policy profiles_read on public.v2_profiles; create policy profiles_read on public.v2_profiles for select to authenticated using ((user_id = (select auth.uid())) or public.v2_is_president() or (public.v2_role() = any (array['vp_internal','vp_external','general_marshal'])) or ((public.v2_role() = any (array['mayor','auditor'])) and (role = any (array['vice_mayor','secretary','treasurer','class_treasurer','class_secretary','auditor','marshall','pio','sails']))) or ((public.v2_role() = 'treasurer') and (role = 'class_treasurer')) or ((public.v2_role() = 'secretary') and (role = 'class_secretary')) or ((public.v2_role() = 'dept_marshal') and (role = 'marshall')));
-- drop function public.v2__user_in_my_unit(uuid);
