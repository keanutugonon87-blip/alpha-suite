-- v128: only the SAILS President gives access to the app, including linking class officers to students.
-- APPLIED 1 Jan 2027 (owner approved v128). Rolled-back trial passed first.
-- Owner (1 Jan 2027): "Remove the Class Mayor and the VP Internal from linking class officers, and only the President has the access."
-- Already true before v128 (checked on the live database): giving or changing a role needs accounts.manage, which only sails_president has (trigger v2_profile_role_guard).
-- What v128 changes: linking or unlinking an officer account to a student (v2_link_officer / v2_unlink_officer) now needs officers.link_any, and only sails_president has it.
--  1. VP Internal loses officers.link_any.
--  2. v2_link_officer and v2_unlink_officer lose the Class Mayor branch (own class officers, and linking himself). The permission check now comes first.
-- Links that already exist (Keanu Tugonon, Joash Manozo) are untouched; they keep working. Only the SAILS President can change them from now on.
delete from public.v2_role_capabilities where role = 'vp_internal' and capability = 'officers.link_any';
update public.v2_capabilities set label = 'Link or unlink an officer account to a student', note = 'sails_president (the SAILS President only)' where code = 'officers.link_any';

create or replace function public.v2_link_officer(p_user uuid, p_member uuid) returns void language plpgsql security definer set search_path = '' as $f$
declare nm text; tr text;
begin
  if not public.v2_can('officers.link_any') then raise exception 'Only the SAILS President links an officer account to a student'; end if;
  select role into tr from public.v2_profiles where user_id = p_user;
  if tr is null then raise exception 'Unknown officer account'; end if;
  perform 1 from public.v2_members where id = p_member and status = 'active';
  if not found then raise exception 'Pick an active student'; end if;
  delete from auth.users where id in (select user_id from public.v2_member_accounts where member_id = p_member and user_id <> p_user and kind = 'student');
  if exists (select 1 from public.v2_member_accounts where member_id = p_member and user_id <> p_user) then raise exception 'That student is already linked to another officer'; end if;
  delete from public.v2_member_accounts where user_id = p_user and member_id <> p_member;
  insert into public.v2_member_accounts(member_id, user_id, kind, last_login_at) values (p_member, p_user, 'officer', now()) on conflict (member_id) do update set kind = 'officer';
  select full_name into nm from public.v2_profiles where user_id = auth.uid();
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id) values (auth.uid(), nm, 'LINK', 'v2_member_accounts', p_user::text);
end $f$;

create or replace function public.v2_unlink_officer(p_user uuid) returns void language plpgsql security definer set search_path = '' as $f$
begin
  if not public.v2_can('officers.link_any') then raise exception 'Only the SAILS President unlinks an officer account from a student'; end if;
  delete from public.v2_member_accounts where user_id = p_user and kind = 'officer';
end $f$;
-- Undo (restores the v110 behaviour): insert into public.v2_role_capabilities(role, capability) values ('vp_internal', 'officers.link_any'); then re-create both functions from supabase/v110_profiles_roles_capabilities.sql with the Class Mayor branch.
