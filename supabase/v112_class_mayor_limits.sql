-- v112: Class Mayor limits on SAILS files, and who can see the VP and President profiles.
-- APPLIED 25 Dec 2026 (owner approved "Approve V112" after the rolled-back test). Written 25 Dec 2026 from the live definitions. Owner answers 24 Dec 2026:
--   * VP External and the General Marshal may be the President's deputy alongside VP Internal: ALREADY TRUE (v2_deputy_set accepts all three and the Name a deputy
--     picker lists all three; the test names each as deputy). No change needed.
--   * The Class Mayor must NOT read the SAILS backup files and documents: the storage rules still let a Class Mayor session do that (the app already hides the
--     Documents tab from Class Mayors). v2_backups_read, v2_docs_read, v2_docs_add, v2_docs_remove move onto capabilities with the same gates as the document
--     functions (backup.view, records.read_files [new, secretary + both VPs], records.edit, records.manage). The Class Mayor drops out of all four.
--   * The Class Mayor and the Auditor SEE the VP Internal, VP External and SAILS President profiles: profiles_read lists them for both.
-- Not changed: v2_receipts_read / v2_receipts_write (class receipts, Class Mayor and Treasurer).
-- Check: supabase/tests/class_mayor_limits_matrix.sql (rolled back).

insert into public.v2_capabilities(code, module, label, note) values
  ('records.read_files', 'records', 'Open the files attached to documents', 'secretary, vp_internal, vp_external');
insert into public.v2_role_capabilities(role, capability) values
  ('secretary', 'records.read_files'), ('vp_internal', 'records.read_files'), ('vp_external', 'records.read_files');

-- Class Mayor no longer reads SAILS backup files or document files, adds document files, or removes them. Same gates as the document functions.
alter policy v2_backups_read on storage.objects using (bucket_id = 'v2-backups' and public.v2_can('backup.view'));
alter policy v2_docs_read on storage.objects using (bucket_id = 'v2-docs' and (select public.v2_can('records.read_files')));
alter policy v2_docs_add on storage.objects with check (bucket_id = 'v2-docs' and (select public.v2_can('records.edit')));
alter policy v2_docs_remove on storage.objects using (bucket_id = 'v2-docs' and (select public.v2_can('records.manage')));

-- The Class Mayor and the Auditor see the profiles of both VPs and the SAILS President.
alter policy profiles_read on public.v2_profiles using (
  user_id = (select auth.uid())
  or public.v2_can('org.see_all')
  or (public.v2_role() = 'auditor' and role = any (array['vp_internal', 'vp_external', 'sails_president', 'secretary', 'treasurer', 'class_treasurer', 'class_secretary', 'auditor', 'marshall', 'pio']))
  or (public.v2_role() = 'mayor' and (role = any (array['vp_internal', 'vp_external', 'sails_president', 'secretary', 'treasurer', 'auditor', 'pio']) or (role = any (array['class_treasurer', 'class_secretary', 'marshall']) and public.v2__user_in_my_unit(user_id))))
  or (public.v2_role() = 'treasurer' and role = 'class_treasurer')
  or (public.v2_role() = 'secretary' and role = 'class_secretary')
  or (public.v2_role() = 'dept_marshal' and role = 'marshall'));
