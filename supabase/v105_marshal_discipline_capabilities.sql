-- v105: Phase 2b, module 1 (Marshal and discipline) moves onto the capability layer. APPLIED 18 Dec 2026 (migration v105_marshal_discipline_capabilities).
-- Approved by the owner on 18 Dec 2026: the 11 capabilities in docs/PHASE2B_MARSHAL_DISCIPLINE.md, and discipline.assign_followup
-- stays without the VP External, as today. One correction to that table: marshal.assign_blocks also lists the General Marshal,
-- because today's v2_marshal_block_set already lets the General Marshal assign blocks (President, SAILS President, General Marshal).
-- Intent: NO ONE GAINS OR LOSES ANYTHING. Every rule below is the same rule written as "who holds the capability" instead of a
-- hard-coded role list. Row scope (v2__unit_ok, v2__marshal_sees, own-row tests, the Secretary's report-sent condition) is untouched.
-- Only difference in behaviour: five of the functions used `role <> 'x'` / `not in (...)`, which is NULL (so the check was skipped) for a
-- signed-in account whose role resolves to nothing (for example a student-linked account idle for more than 30 days). v2_can() is false for
-- such an account, so the check now refuses it. See supabase/tests/marshal_discipline_matrix.sql.
-- Undo: the old rules are at the end of this file, commented out (taken from the live database on 18 Dec 2026).

-- 1. The capabilities ---------------------------------------------------------------------------------------------------
insert into public.v2_capabilities(code, module, label, note) values
  ('discipline.record',          'discipline', 'Record a violation',                 'Class Mayor, VPs and Class Marshal; still limited to their own section by v2__unit_ok'),
  ('discipline.record_block',    'discipline', 'Record a violation in a block',      'General and Department Marshal; still limited to the blocks they see by v2__marshal_sees; also reads the standards'),
  ('discipline.standards_edit',  'discipline', 'Edit the standards',                 'VPs and the President'),
  ('discipline.assign_followup', 'discipline', 'Assign a violation follow-up',       'President, Class Mayor, General Marshal and VP Internal (VP External is not included, as today)'),
  ('marshal.review_incident',    'marshal',    'Review incident reports',            'General Marshal; also reads every incident report and request'),
  ('marshal.file_incident',      'marshal',    'File an incident report',            'General and Department Marshal'),
  ('marshal.president_review',   'marshal',    'Act on a referred incident',         'President'),
  ('marshal.assign_blocks',      'marshal',    'Assign Department Marshals to blocks','President, SAILS President and General Marshal'),
  ('marshal.overview',           'marshal',    'See the block overview',             'President, SAILS President, General and Department Marshal (a Department Marshal sees only their own block)'),
  ('marshal.inspection_run',     'marshal',    'Open and close an inspection',       'General Marshal'),
  ('marshal.ask_request',        'marshal',    'Ask a section Mayor for something',  'Department Marshal');

insert into public.v2_role_capabilities(role, capability) values
  ('mayor','discipline.record'), ('vp_internal','discipline.record'), ('vp_external','discipline.record'), ('marshall','discipline.record'),
  ('general_marshal','discipline.record_block'), ('dept_marshal','discipline.record_block'),
  ('vp_internal','discipline.standards_edit'), ('vp_external','discipline.standards_edit'), ('president','discipline.standards_edit'),
  ('president','discipline.assign_followup'), ('mayor','discipline.assign_followup'), ('general_marshal','discipline.assign_followup'), ('vp_internal','discipline.assign_followup'),
  ('general_marshal','marshal.review_incident'),
  ('general_marshal','marshal.file_incident'), ('dept_marshal','marshal.file_incident'),
  ('president','marshal.president_review'),
  ('president','marshal.assign_blocks'), ('sails_president','marshal.assign_blocks'), ('general_marshal','marshal.assign_blocks'),
  ('president','marshal.overview'), ('sails_president','marshal.overview'), ('general_marshal','marshal.overview'), ('dept_marshal','marshal.overview'),
  ('general_marshal','marshal.inspection_run'),
  ('dept_marshal','marshal.ask_request');

-- 2. Policies (same command, same roles; only the role part of the condition changes) -----------------------------------
-- violations written by the section officers
alter policy violations_write_ins on public.v2_violations with check (public.v2_can('discipline.record') and public.v2__unit_ok(unit_id));
alter policy violations_write_upd on public.v2_violations using (public.v2_can('discipline.record') and public.v2__unit_ok(unit_id))
                                                           with check (public.v2_can('discipline.record') and public.v2__unit_ok(unit_id));
alter policy violations_write_del on public.v2_violations using (public.v2_can('discipline.record') and public.v2__unit_ok(unit_id));

-- violations written and read by the Marshals (limited to the members of the blocks they see)
alter policy violations_marshal_ins on public.v2_violations with check (public.v2_can('discipline.record_block')
  and exists (select 1 from public.v2_members m where m.id = v2_violations.member_id and public.v2__marshal_sees(m.unit_id)));
alter policy violations_marshal_read on public.v2_violations using (public.v2_can('discipline.record_block')
  and exists (select 1 from public.v2_members m where m.id = v2_violations.member_id and public.v2__marshal_sees(m.unit_id)));
alter policy violations_marshal_upd on public.v2_violations using (public.v2_can('discipline.record_block')
  and exists (select 1 from public.v2_members m where m.id = v2_violations.member_id and public.v2__marshal_sees(m.unit_id)))
  with check (public.v2_can('discipline.record_block')
  and exists (select 1 from public.v2_members m where m.id = v2_violations.member_id and public.v2__marshal_sees(m.unit_id)));

-- photos of a violation: anyone who may record one
alter policy vphotos_add on public.v2_violation_photos with check (
  exists (select 1 from public.v2_violations v where v.id = v2_violation_photos.violation_id)
  and (public.v2_can('discipline.record') or public.v2_can('discipline.record_block')));

-- standards
alter policy standards_marshal_read on public.v2_standards using (public.v2_can('discipline.record_block'));
alter policy standards_write_ins on public.v2_standards with check (public.v2_can('discipline.standards_edit'));
alter policy standards_write_upd on public.v2_standards using (public.v2_can('discipline.standards_edit')) with check (public.v2_can('discipline.standards_edit'));
alter policy standards_write_del on public.v2_standards using (public.v2_can('discipline.standards_edit'));

-- block list, incident reports, requests
alter policy blocks_read on public.v2_marshal_blocks using (public.v2_can('marshal.overview'));
alter policy inc_read on public.v2_marshal_incidents using (
     reporter_id = auth.uid()
  or public.v2_can('marshal.review_incident')
  or (public.v2_can('marshal.president_review') and (president_action is not null or (status = 'referred' and referred_to = 'president'))));
alter policy mreq_read on public.v2_marshal_requests using (
     from_id = auth.uid() or to_mayor_id = auth.uid() or public.v2_can('marshal.review_incident'));

-- 3. Functions (bodies identical except the permission line) -----------------------------------------------------------
create or replace function public.v2__violation_assigner() returns boolean
language sql stable security definer set search_path to '' as $$
  select public.v2_can('discipline.assign_followup') $$;

create or replace function public.v2_incident_file(p_section text, p_event text, p_on date, p_summary text, p_action text)
returns uuid language plpgsql security definer set search_path to '' as $function$
declare r text := public.v2_role(); rid uuid; bl text; g record;
begin
  if not public.v2_can('marshal.file_incident') then raise exception 'Only the Marshals file department incident reports'; end if;
  select letter into bl from public.v2_marshal_blocks where user_id = auth.uid();
  insert into public.v2_marshal_incidents(reporter_name, reporter_role, block_letter, section, event, occurred_on, summary, action_taken)
  values (public.v2__who(), r, bl, nullif(btrim(coalesce(p_section, '')), ''), nullif(btrim(coalesce(p_event, '')), ''), coalesce(p_on, (now() at time zone 'Asia/Manila')::date), btrim(p_summary), nullif(btrim(coalesce(p_action, '')), ''))
  returning id into rid;
  if r = 'dept_marshal' then
    for g in select user_id from public.v2_profiles where role = 'general_marshal' loop
      perform public.v2__directive_push(g.user_id, 'New incident report', coalesce(nullif(btrim(coalesce(p_event, '')), ''), 'Department duty') || ' · ' || left(btrim(p_summary), 80));
    end loop;
  end if;
  return rid;
end $function$;

create or replace function public.v2_incident_review(p_id uuid, p_action text, p_note text)
returns void language plpgsql security definer set search_path to '' as $function$
declare i public.v2_marshal_incidents; nt text := nullif(btrim(coalesce(p_note, '')), ''); m record;
begin
  if not public.v2_can('marshal.review_incident') then raise exception 'Only the General Marshal reviews incident reports'; end if;
  select * into i from public.v2_marshal_incidents where id = p_id for update;
  if i.id is null then raise exception 'Report not found'; end if;
  if p_action = 'review' then
    update public.v2_marshal_incidents set status = 'reviewed', gm_note = left(nt, 500), updated_at = now() where id = p_id and status = 'filed';
  elsif p_action = 'refer_president' then
    if nt is null then raise exception 'Add a short note for the President'; end if;
    update public.v2_marshal_incidents set status = 'referred', referred_to = 'president', gm_note = left(nt, 500), referred_at = now(), updated_at = now() where id = p_id and status <> 'closed';
    for m in select i as user_id from public.v2__president_ids() i loop
      perform public.v2__directive_push(m.user_id, 'Incident referred to you', coalesce(i.event, 'Department duty') || ' · ' || left(nt, 80));
    end loop;
  elsif p_action = 'refer_adviser' then
    if nt is null then raise exception 'Add a short note for the adviser'; end if;
    update public.v2_marshal_incidents set status = 'referred', referred_to = 'adviser', gm_note = left(nt, 500), referred_at = now(), updated_at = now() where id = p_id and status <> 'closed';
  elsif p_action = 'close' then
    update public.v2_marshal_incidents set status = 'closed', gm_note = coalesce(left(nt, 500), gm_note), updated_at = now() where id = p_id;
  else raise exception 'Unknown action'; end if;
end $function$;

create or replace function public.v2_incident_president(p_id uuid, p_action text, p_note text)
returns void language plpgsql security definer set search_path to '' as $function$
declare i public.v2_marshal_incidents; n text := nullif(btrim(coalesce(p_note, '')), ''); g record;
begin
  if not public.v2_can('marshal.president_review') then raise exception 'Only the President acts on a referral'; end if;
  select * into i from public.v2_marshal_incidents where id = p_id for update;
  if i.id is null then raise exception 'Report not found'; end if;
  if i.status <> 'referred' or i.referred_to is distinct from 'president' then raise exception 'This report was not referred to the President'; end if;
  if p_action = 'acknowledge' then
    update public.v2_marshal_incidents set president_action = 'acknowledged', president_note = coalesce(left(n, 500), president_note), president_at = now(), updated_at = now() where id = p_id;
  elsif p_action = 'send_back' then
    if n is null then raise exception 'Write the instruction for the General Marshal'; end if;
    update public.v2_marshal_incidents set status = 'reviewed', referred_to = null, president_action = 'sent_back', president_note = left(n, 500), president_at = now(), updated_at = now() where id = p_id;
    for g in select user_id from public.v2_profiles where role = 'general_marshal' loop
      perform public.v2__directive_push(g.user_id, 'The President sent a report back', coalesce(i.event, 'Incident report') || ' · ' || left(n, 120));
    end loop;
  elsif p_action = 'close' then
    if n is null then raise exception 'Write the decision'; end if;
    update public.v2_marshal_incidents set status = 'closed', president_action = 'closed', president_note = left(n, 500), president_at = now(), updated_at = now() where id = p_id;
    for g in select user_id from public.v2_profiles where role = 'general_marshal' loop
      perform public.v2__directive_push(g.user_id, 'The President closed a report', coalesce(i.event, 'Incident report') || ' · ' || left(n, 120));
    end loop;
    perform public.v2__directive_push(i.reporter_id, 'Your incident report was closed', coalesce(i.event, 'Incident report'));
  else raise exception 'Unknown action'; end if;
end $function$;

create or replace function public.v2_inspection_open(p_note text)
returns uuid language plpgsql security definer set search_path to '' as $function$
declare rid uuid; me text := public.v2__who();
begin
  if not public.v2_can('marshal.inspection_run') then raise exception 'Only the SAILS General Marshal opens inspection'; end if;
  if exists (select 1 from public.v2_inspections where status = 'open') then raise exception 'An inspection is already open'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'Say what is being inspected'; end if;
  insert into public.v2_inspections(note, opened_by, opened_by_name) values (btrim(p_note), auth.uid(), me) returning id into rid;
  perform public.v2__inspection_notify('Inspection opened', me || ' opened inspection: ' || btrim(p_note));
  return rid;
end $function$;

create or replace function public.v2_inspection_close()
returns void language plpgsql security definer set search_path to '' as $function$
declare me text := public.v2__who(); n text;
begin
  if not public.v2_can('marshal.inspection_run') then raise exception 'Only the SAILS General Marshal closes inspection'; end if;
  update public.v2_inspections set status = 'closed', closed_by = auth.uid(), closed_by_name = me, closed_at = now()
    where status = 'open' returning note into n;
  if not found then raise exception 'No inspection is open'; end if;
  perform public.v2__inspection_notify('Inspection closed', me || ' closed inspection: ' || n);
end $function$;

create or replace function public.v2_marshal_ask(p_unit uuid, p_title text, p_details text, p_on date)
returns uuid language plpgsql security definer set search_path to '' as $function$
declare u public.v2_units; bl text; mayor uuid; rid uuid;
begin
  if not public.v2_can('marshal.ask_request') then raise exception 'Only a Department Marshal sends this kind of request'; end if;
  select letter into bl from public.v2_marshal_blocks where user_id = auth.uid();
  select * into u from public.v2_units where id = p_unit and kind = 'section';
  if bl is null or u.id is null or lower(u.section_name) <> lower(bl) then raise exception 'You can only ask sections in your own block'; end if;
  select user_id into mayor from public.v2_seat_holders where unit_id = u.id and seat = 'mayor' and status in ('active', 'acting') and user_id is not null limit 1;
  if mayor is null then raise exception 'That section has no Mayor account yet'; end if;
  insert into public.v2_marshal_requests(from_name, unit_id, unit_name, to_mayor_id, title, details, needed_on)
  values (public.v2__who(), u.id, u.name, mayor, btrim(p_title), nullif(btrim(coalesce(p_details, '')), ''), p_on) returning id into rid;
  perform public.v2__directive_push(mayor, 'Request from a Department Marshal', btrim(p_title) || case when p_on is not null then ' · ' || to_char(p_on, 'Mon FMDD') else '' end);
  return rid;
end $function$;

create or replace function public.v2_marshal_block_set(p_letter text, p_user uuid)
returns void language plpgsql security definer set search_path to '' as $function$
begin
  if not public.v2_can('marshal.assign_blocks') then raise exception 'Only the General Marshal assigns the blocks'; end if;
  if p_user is not null and not exists (select 1 from public.v2_profiles where user_id = p_user and role = 'dept_marshal') then raise exception 'Pick a Department Marshal'; end if;
  update public.v2_marshal_blocks set user_id = null where user_id = p_user and p_user is not null and letter <> p_letter;
  update public.v2_marshal_blocks set user_id = p_user, updated_at = now() where letter = p_letter;
  if not found then raise exception 'Unknown block'; end if;
end $function$;

create or replace function public.v2_marshal_overview()
returns jsonb language plpgsql stable security definer set search_path to '' as $function$
declare r text := public.v2_role();
begin
  if not public.v2_can('marshal.overview') then raise exception 'Not allowed'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'letter', b.letter, 'user_id', b.user_id, 'user_name', (select full_name from public.v2_profiles where user_id = b.user_id),
      'sections', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'name', u.name, 'year_level', u.year_level,
                   'students', (select count(*) from public.v2_members m where m.unit_id = u.id and m.status = 'active'),
                   'has_mayor', exists (select 1 from public.v2_seat_holders h where h.unit_id = u.id and h.seat = 'mayor' and h.status in ('active', 'acting') and h.user_id is not null)) order by u.year_level)
                   from public.v2_units u where u.kind = 'section' and u.active and lower(u.section_name) = lower(b.letter)), '[]'::jsonb))
    order by b.letter) from public.v2_marshal_blocks b where r <> 'dept_marshal' or b.user_id = auth.uid()), '[]'::jsonb);
end $function$;

-- UNDO (live rules as of 18 Dec 2026). Run these, then: delete from public.v2_capabilities where module in ('discipline','marshal') and code in (the 11 above);
--  alter policy violations_write_ins on public.v2_violations with check (public.v2_has_role(variadic array['mayor','vice_mayor','marshall','sails']) and public.v2__unit_ok(unit_id));
--  alter policy violations_write_upd on public.v2_violations using (public.v2_has_role(variadic array['mayor','vice_mayor','marshall','sails']) and public.v2__unit_ok(unit_id)) with check (public.v2_has_role(variadic array['mayor','vice_mayor','marshall','sails']) and public.v2__unit_ok(unit_id));
--  alter policy violations_write_del on public.v2_violations using (public.v2_has_role(variadic array['mayor','vice_mayor','marshall','sails']) and public.v2__unit_ok(unit_id));
--  alter policy violations_marshal_ins on public.v2_violations with check (v2_role() = any (array['general_marshal','dept_marshal']) and exists (select 1 from public.v2_members m where m.id = v2_violations.member_id and public.v2__marshal_sees(m.unit_id)));
--  alter policy violations_marshal_read on public.v2_violations using (v2_role() = any (array['general_marshal','dept_marshal']) and exists (select 1 from public.v2_members m where m.id = v2_violations.member_id and public.v2__marshal_sees(m.unit_id)));
--  alter policy violations_marshal_upd on public.v2_violations using (v2_role() = any (array['general_marshal','dept_marshal']) and exists (select 1 from public.v2_members m where m.id = v2_violations.member_id and public.v2__marshal_sees(m.unit_id))) with check (v2_role() = any (array['general_marshal','dept_marshal']) and exists (select 1 from public.v2_members m where m.id = v2_violations.member_id and public.v2__marshal_sees(m.unit_id)));
--  alter policy vphotos_add on public.v2_violation_photos with check (exists (select 1 from public.v2_violations v where v.id = v2_violation_photos.violation_id) and (public.v2_has_role(variadic array['mayor','vice_mayor','marshall','sails']) or coalesce(public.v2_role(), '') = any (array['general_marshal','dept_marshal'])));
--  alter policy standards_marshal_read on public.v2_standards using (public.v2_role() = any (array['general_marshal','dept_marshal']));
--  alter policy standards_write_ins on public.v2_standards with check (public.v2_has_role(variadic array['vice_mayor']) or public.v2_is_president());
--  alter policy standards_write_upd on public.v2_standards using (public.v2_has_role(variadic array['vice_mayor']) or public.v2_is_president()) with check (public.v2_has_role(variadic array['vice_mayor']) or public.v2_is_president());
--  alter policy standards_write_del on public.v2_standards using (public.v2_has_role(variadic array['vice_mayor']) or public.v2_is_president());
--  alter policy blocks_read on public.v2_marshal_blocks using (public.v2_is_president() or public.v2_role() = any (array['general_marshal','dept_marshal']));
--  alter policy inc_read on public.v2_marshal_incidents using (reporter_id = auth.uid() or public.v2_role() = 'general_marshal' or (public.v2_is_president() and (president_action is not null or (status = 'referred' and referred_to = 'president'))));
--  alter policy mreq_read on public.v2_marshal_requests using (from_id = auth.uid() or to_mayor_id = auth.uid() or public.v2_role() = 'general_marshal');
--  Functions: restore the permission line of each function to its old text:
--   v2__violation_assigner: select public.v2_is_president() or coalesce(public.v2_role(), '') in ('mayor', 'general_marshal', 'vp_internal')
--   v2_incident_file:       if r not in ('dept_marshal', 'general_marshal') then raise exception 'Only the Marshals file department incident reports'; end if;
--   v2_incident_review:     if public.v2_role() <> 'general_marshal' then raise exception 'Only the General Marshal reviews incident reports'; end if;
--   v2_incident_president:  if not public.v2_is_president() then raise exception 'Only the President acts on a referral'; end if;
--   v2_inspection_open:     if public.v2_role() <> 'general_marshal' then raise exception 'Only the SAILS General Marshal opens inspection'; end if;
--   v2_inspection_close:    if public.v2_role() <> 'general_marshal' then raise exception 'Only the SAILS General Marshal closes inspection'; end if;
--   v2_marshal_ask:         if public.v2_role() <> 'dept_marshal' then raise exception 'Only a Department Marshal sends this kind of request'; end if;
--   v2_marshal_block_set:   if not (public.v2_is_president() or public.v2_role() in ('general_marshal', 'sails_president')) then raise exception 'Only the General Marshal assigns the blocks'; end if;
--   v2_marshal_overview:    if not (public.v2_is_president() or r in ('sails_president', 'general_marshal', 'dept_marshal')) then raise exception 'Not allowed'; end if;
