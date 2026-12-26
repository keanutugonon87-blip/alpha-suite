-- v117: a read-only list of the SAILS officers for the student page (the bottom tab "SAILS").
-- NOT YET APPLIED (drafted 27 Dec 2026). Apply only on the owner's explicit "Approve v117".
-- Owner (27 Dec 2026): rename the "Class" tab to "SAILS" and show SAILS officers; show name, position and profile photo.
-- Name and position come from the officer accounts (v2_profiles), so the list stays right when roles change; accounts with an email ending in .test (demo accounts) are left out.
-- Photo, bio, term, awards and birthday come from the officer's card in the Officers directory (v2_officers), matched by user_id; an officer without a card shows initials.
-- Same sign-in rule and shape as v2_public_officers (name, position, credentials, photo, x, y, bio, term, awards, bday). The app falls back to v2_public_officers if this function is missing.
create or replace function public.v2_public_sails_officers() returns jsonb language plpgsql stable security definer set search_path = '' as $f$
begin
  if public.v2__viewer() is null then raise exception 'Sign in required' using errcode = '28000'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('name', p.full_name, 'position', x.label, 'credentials', o.credentials, 'photo', o.photo,
        'x', o.photo_pos_x, 'y', o.photo_pos_y, 'bio', o.bio, 'term', o.term, 'awards', o.awards,
        'bday', case when o.show_birthday and o.birth_month is not null then jsonb_build_object('m', o.birth_month, 'd', o.birth_day) end)
      order by x.ord, p.full_name)
    from public.v2_profiles p
    join (values ('sails_president', 'SAILS President', 1), ('vp_internal', 'SAILS VP Internal', 2), ('vp_external', 'SAILS VP External', 3),
                 ('secretary', 'SAILS Secretary', 4), ('treasurer', 'SAILS Treasurer', 5), ('auditor', 'SAILS Auditor', 6),
                 ('pio', 'SAILS PIO', 7), ('general_marshal', 'SAILS General Marshal', 8)) x(role, label, ord) on x.role = p.role
    left join lateral (select * from public.v2_officers oo where oo.user_id = p.user_id order by oo.sort_order limit 1) o on true
    where p.email not like '%.test'
  ), '[]'::jsonb);
end $f$;
-- Undo: drop function public.v2_public_sails_officers();
