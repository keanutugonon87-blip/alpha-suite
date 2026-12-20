-- Before/after check for v106b (who reviews an officer's profile change). SAFE TO RUN ON PRODUCTION: one transaction that always ends with an exception.
-- For every real account, a temporary account for each role that has none and one with no role: can it review someone else's change, its own change,
-- the Class Mayor's change; how many pending changes can it see. Differences are listed; read the result from the error text.
-- Expected: Class Mayor can now review others' changes and see them, still not his own; the President and VPs lose nothing except reviewing their own;
-- the President can now read changes; nobody else changes.
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table ed(k text, id uuid, owner_acct uuid);
do $s$
declare r text; uid uuid; oid_ uuid; a record; mayor uuid; eid uuid;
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
  insert into public.v2_officers(full_name, position) values ('zz officer', 'zz') returning id into oid_;
  insert into public.v2_officer_edits(officer_id, submitted_by, data) values (oid_, gen_random_uuid(), '{}'::jsonb) returning id into eid;
  insert into ed values ('other', eid, null);
  for a in select * from acct loop
    insert into public.v2_officer_edits(officer_id, submitted_by, data) values (oid_, a.user_id, '{}'::jsonb) returning id into eid;
    insert into ed values ('own', eid, a.user_id);
  end loop;
  mayor := (select user_id from acct where label = 'Keanu Tugonon' and role = 'mayor' limit 1);
  insert into public.v2_officer_edits(officer_id, submitted_by, data) values (oid_, mayor, '{}'::jsonb) returning id into eid;
  insert into ed values ('mayors', eid, mayor);
  insert into public.v2_officer_edits(officer_id, submitted_by, data) values (oid_, (select user_id from acct where role = 'marshall' and not temp limit 1), '{}'::jsonb) returning id into eid;
  insert into ed values ('unit', eid, null);
end $s$;
create function pg_temp.rev(p_id uuid) returns text language plpgsql as $f$
begin
  perform public.v2_review_officer_edit(p_id, false, 'zz');
  raise exception 'OK';
exception when others then
  if sqlerrm = 'OK' then return 'allowed'; end if;
  return case when sqlerrm like 'Only %' then 'refused: no right' when sqlerrm like 'You cannot review your own%' then 'refused: own change' when sqlerrm like 'That officer%' then 'refused: other class' else 'refused: ' || left(sqlerrm, 30) end;
end $f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; n bigint;
begin
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    insert into res values (p, a.user_id, 'review another officer''s change', pg_temp.rev((select id from ed where k = 'other')));
    insert into res values (p, a.user_id, 'review the Mayor''s change', pg_temp.rev((select id from ed where k = 'mayors')));
    insert into res values (p, a.user_id, 'review a marshal''s change', pg_temp.rev((select id from ed where k = 'unit')));
    insert into res values (p, a.user_id, 'review own change', pg_temp.rev((select id from ed where k = 'own' and owner_acct = a.user_id)));
    execute 'set local role authenticated';
    select count(*) into n from public.v2_officer_edits;
    execute 'reset role';
    insert into res values (p, a.user_id, 'pending changes visible', n::text);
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
end $d$;
-- ---- copy of supabase/v106b_officer_profile_review.sql ----
-- v106b: who reviews an officer's profile change. DRAFT, NOT APPLIED.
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


-- ---- end copy ----
select pg_temp.snap('after');
do $d$ declare jid uuid := (select user_id from acct where role = 'sails_president' and not temp limit 1); begin
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_set((select user_id from acct where role = 'vp_internal' and not temp limit 1), current_date, current_date + 3);
  perform pg_temp.snap('after_dep_vpi');
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_revoke();
end $d$;
do $c$
declare diffs text; n_same int; n_diff int; allp text;
begin
  select string_agg(format('[%s] %s (%s) %s: %s -> %s', b.phase, coalesce(a.role, 'no role'), a.label, b.probe, b.outcome, c.outcome), E'\n' order by b.phase, a.role nulls first, a.label, b.probe) into diffs
    from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') join acct a on a.user_id = b.user_id
    where b.phase like 'before%' and b.outcome is distinct from c.outcome;
  select count(*) filter (where b.outcome is not distinct from c.outcome), count(*) filter (where b.outcome is distinct from c.outcome) into n_same, n_diff
    from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') where b.phase like 'before%';
  select string_agg(format('%s (%s): other=%s marshal=%s mayor=%s own=%s visible=%s', coalesce(a.role,'no role'), a.label, o1.outcome, o5.outcome, o2.outcome, o3.outcome, o4.outcome), E'\n' order by a.role nulls first, a.label) into allp
    from acct a join res o1 on o1.user_id = a.user_id and o1.phase = 'after' and o1.probe like 'review another%'
      join res o5 on o5.user_id = a.user_id and o5.phase = 'after' and o5.probe like 'review a marshal%'
      join res o2 on o2.user_id = a.user_id and o2.phase = 'after' and o2.probe like 'review the Mayor%'
      join res o3 on o3.user_id = a.user_id and o3.phase = 'after' and o3.probe = 'review own change'
      join res o4 on o4.user_id = a.user_id and o4.phase = 'after' and o4.probe = 'pending changes visible';
  raise exception E'BEFORE -> AFTER differences:\n%\n\nsame=% different=% accounts=%\n\nAFTER, plain:\n%', coalesce(diffs, '(none)'), n_same, n_diff, (select count(*) from acct), allp;
end $c$;
