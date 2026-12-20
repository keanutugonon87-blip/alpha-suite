-- v106b: who reviews an officer's profile change. APPLIED 21 Dec 2026 (owner approved).
-- Found 20 Dec 2026 on the Class Mayor's account: the Officers page showed the Mayor his own pending change with an Approve button and said
-- "waiting for the Mayor's approval", but v2_review_officer_edit only lets the VPs and the President review (since v79), and it refused with
-- "Only the Mayor or Vice Mayor can review profile changes" (two retired role names).
-- New rules (line of authority: the class submits to SAILS):
--   1. Nobody reviews their own change. The Class Mayor's own change is reviewed by the President (or a named deputy), VP Internal or VP External.
--   2. The Class Mayor reviews the profile changes of the other officers of his own class (Vice-Mayor, Secretary, Auditor, PIOs, Marshals, Social Media);
--      an officer outside his class is refused (v2__user_in_my_unit on the person who submitted it).
--   3. The President, VP Internal and VP External review any change except their own.
--   4. The read rule matches: you see your own change and the changes you may review (a Class Mayor: his own class only).
-- Capability: officers.review_profile (mayor, president, vp_internal, vp_external). Messages name today's roles.
-- Undo: the old function and policy are at the end, commented out (taken from the live database on 20 Dec 2026).
-- Check: supabase/tests/officer_profile_review_matrix.sql

insert into public.v2_capabilities(code, module, label, note) values
  ('officers.review_profile', 'officers', 'Review an officer''s profile change', 'Class Mayor, President, VP Internal, VP External; never your own change');
insert into public.v2_role_capabilities(role, capability) values
  ('mayor','officers.review_profile'), ('president','officers.review_profile'), ('vp_internal','officers.review_profile'), ('vp_external','officers.review_profile');

alter policy officer_edits_read on public.v2_officer_edits using (
  submitted_by = (select auth.uid())
  or (public.v2_can('officers.review_profile') and (coalesce(public.v2_role(), '') <> 'mayor' or public.v2__user_in_my_unit(submitted_by))));

CREATE OR REPLACE FUNCTION public.v2_review_officer_edit(p_id uuid, p_approve boolean, p_note text DEFAULT ''::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e public.v2_officer_edits;
begin
  if not public.v2_can('officers.review_profile') then raise exception 'Only the Class Mayor, the President or a Vice President can review profile changes.'; end if;
  select * into e from public.v2_officer_edits where id = p_id and status = 'pending';
  if e.id is null then raise exception 'That change was already reviewed.'; end if;
  if e.submitted_by = auth.uid() then raise exception 'You cannot review your own change. The President or a Vice President approves the Mayor''s change, and the Mayor approves the other officers''.'; end if;
  if coalesce(public.v2_role(), '') = 'mayor' and not public.v2__user_in_my_unit(e.submitted_by) then raise exception 'That officer is not in your class.'; end if;
  if p_approve then
    update public.v2_officers set
      credentials = e.data->>'credentials', bio = e.data->>'bio', term = e.data->>'term', awards = e.data->>'awards',
      birth_month = nullif(e.data->>'birth_month','')::smallint, birth_day = nullif(e.data->>'birth_day','')::smallint,
      show_birthday = coalesce((e.data->>'show_birthday')::boolean, false), updated_at = now()
    where id = e.officer_id;
  end if;
  update public.v2_officer_edits set status = case when p_approve then 'approved' else 'rejected' end,
    note = coalesce(p_note,''), reviewed_by = auth.uid(), reviewed_at = now() where id = p_id;
end $function$;

-- UNDO (live rules as of 20 Dec 2026). Run these, then delete the capability row added above (delete from public.v2_capabilities where code = 'officers.review_profile').
-- alter policy officer_edits_read on public.v2_officer_edits using (submitted_by = (select auth.uid()) or public.v2_has_role(VARIADIC ARRAY['vice_mayor']));
-- CREATE OR REPLACE FUNCTION public.v2_review_officer_edit(p_id uuid, p_approve boolean, p_note text DEFAULT ''::text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
-- declare e public.v2_officer_edits;
-- begin
--   if not (public.v2_has_role('vice_mayor') or public.v2_is_president()) then raise exception 'Only the Mayor or Vice Mayor can review profile changes.'; end if;
--   select * into e from public.v2_officer_edits where id = p_id and status = 'pending';
--   if e.id is null then raise exception 'That change was already reviewed.'; end if;
--   if p_approve then
--     update public.v2_officers set credentials = e.data->>'credentials', bio = e.data->>'bio', term = e.data->>'term', awards = e.data->>'awards',
--       birth_month = nullif(e.data->>'birth_month','')::smallint, birth_day = nullif(e.data->>'birth_day','')::smallint,
--       show_birthday = coalesce((e.data->>'show_birthday')::boolean, false), updated_at = now() where id = e.officer_id;
--   end if;
--   update public.v2_officer_edits set status = case when p_approve then 'approved' else 'rejected' end, note = coalesce(p_note,''), reviewed_by = auth.uid(), reviewed_at = now() where id = p_id;
-- end $function$;
