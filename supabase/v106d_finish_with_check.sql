-- v106d: finish v106. APPLIED 21 Dec 2026 (owner approved).
-- v106 changed the USING part of 11 policies to the capability layer but left their separate WITH CHECK (what a write may leave behind) on the old
-- role lists. Found 21 Dec 2026 while reading the Secretariat policies. Nothing differs today (the old and new lists name the same accounts), but a later
-- change to a role's capabilities would not have reached those writes. This moves the WITH CHECK onto the same capability as the USING part.
-- Intent: nobody gains or loses anything. Check: supabase/tests/with_check_equivalence.sql (per account, old check vs new check).
-- Undo: the old WITH CHECK expressions are at the end, commented out (taken from the live database on 21 Dec 2026).

alter policy officers_write_upd on public.v2_officers with check (public.v2_can('officers.manage_directory'));
alter policy v2_vp_activities_president_decides on public.v2_vp_activities with check (public.v2_can('vpdesk.decide'));
alter policy v2_vp_meetings_president_decides on public.v2_vp_meetings with check (public.v2_can('vpdesk.decide'));
alter policy v2_vp_partners_president_decides on public.v2_vp_partners with check (public.v2_can('vpdesk.decide'));
alter policy vp_acts_write on public.v2_vp_activities with check (public.v2_can('vpdesk.write_external'));
alter policy vp_council_write on public.v2_vp_council with check (public.v2_can('vpdesk.write_external'));
alter policy vp_partners_write on public.v2_vp_partners with check (public.v2_can('vpdesk.write_external'));
alter policy vp_reps_write on public.v2_vp_reps with check (public.v2_can('vpdesk.write_external'));
alter policy vp_meetings_write on public.v2_vp_meetings with check (public.v2_can('vpdesk.write_internal'));
alter policy vp_res_write on public.v2_vp_resolutions with check (public.v2_can('vpdesk.write_internal'));
alter policy vp_tasks_write on public.v2_vp_tasks with check (public.v2_can('vpdesk.write_tasks'));
alter policy vp_deleg_write on public.v2_vp_delegations with check (public.v2_can('vpdesk.delegate'));

-- UNDO (live WITH CHECK as of 21 Dec 2026):
--  alter policy officers_write_upd on public.v2_officers with check ((v2_has_role(VARIADIC ARRAY['pio', 'secretary', 'vice_mayor']) OR v2_is_president()));
--  alter policy v2_vp_activities_president_decides on public.v2_vp_activities with check (v2_is_president());
--  alter policy v2_vp_meetings_president_decides on public.v2_vp_meetings with check (v2_is_president());
--  alter policy v2_vp_partners_president_decides on public.v2_vp_partners with check (v2_is_president());
--  alter policy vp_acts_write on public.v2_vp_activities with check ((v2_role() = ANY (ARRAY['vp_external', 'vice_mayor'])));
--  alter policy vp_council_write on public.v2_vp_council with check ((v2_role() = ANY (ARRAY['vp_external', 'vice_mayor'])));
--  alter policy vp_partners_write on public.v2_vp_partners with check ((v2_role() = ANY (ARRAY['vp_external', 'vice_mayor'])));
--  alter policy vp_reps_write on public.v2_vp_reps with check ((v2_role() = ANY (ARRAY['vp_external', 'vice_mayor'])));
--  alter policy vp_meetings_write on public.v2_vp_meetings with check ((v2_role() = ANY (ARRAY['vp_internal', 'vice_mayor'])));
--  alter policy vp_res_write on public.v2_vp_resolutions with check ((v2_role() = ANY (ARRAY['vp_internal', 'vice_mayor'])));
--  alter policy vp_tasks_write on public.v2_vp_tasks with check (v2_has_role(VARIADIC ARRAY['vice_mayor']));
--  alter policy vp_deleg_write on public.v2_vp_delegations with check (v2_is_president());
