-- Rolled-back trial for v118 (try() undoes what it runs, so steps that change data use act(), which keeps it until the final rollback) (suspend / reactivate accounts, last sign-in). Nothing is saved: the script ends with an exception.
begin;
create temp table res(step int, what text, outcome text);
create temp table a(label text primary key, user_id uuid);
do $s$
declare r text; uid uuid;
begin
  insert into a select case role when 'sails_president' then 'president' else role end || case when email like '%.test' then '(demo)' else '' end, user_id from public.v2_profiles where role in ('sails_president','mayor','vp_internal','vp_external','secretary','treasurer','pio','auditor') and email not like '%.test' order by created_at on conflict do nothing;
  foreach r in array array['victim_secretary','victim_vp','victim_pending','president2','victim_treasurer'] loop
    uid := gen_random_uuid();
    perform set_config('request.jwt.claim.sub', '', true);
    insert into auth.users(id, email) values (uid, 'zz-test-' || r || '@invalid.example');
    insert into public.v2_profiles(user_id, email, full_name, role) values (uid, 'zz-test-' || r || '@invalid.example', 'ZZ ' || r, 'pending') on conflict (user_id) do nothing;
    update public.v2_profiles set role = case r when 'victim_secretary' then 'secretary' when 'victim_vp' then 'vp_internal' when 'victim_pending' then 'pending' when 'president2' then 'sails_president' else 'treasurer' end where user_id = uid;
    insert into a values (r, uid);
  end loop;
end $s$;
create function pg_temp.as_(p_label text) returns void language sql as $f$ select set_config('request.jwt.claim.sub', (select user_id::text from a where label = p_label), true) $f$;
create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql; raise exception 'OK';
exception when others then
  if sqlerrm = 'OK' then return 'passed'; end if;
  if sqlerrm like 'Only %' then return 'blocked'; end if;
  return 'refused: ' || left(sqlerrm, 70);
end $f$;
create function pg_temp.act(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql; return 'passed';
exception when others then
  if sqlerrm like 'Only %' then return 'blocked'; end if;
  return 'refused: ' || left(sqlerrm, 70);
end $f$;
create function pg_temp.val(p_sql text) returns text language plpgsql as $f$
declare v text;
begin execute p_sql into v; return coalesce(left(v, 120), '(null)');
exception when others then return 'err:' || left(sqlerrm, 70); end $f$;
create temp table before_counts as select (select count(*) from public.v2_capabilities) caps, (select count(*) from public.v2_role_capabilities) rows_;
-- ---- v118 body (same text as supabase/v118_suspend_accounts.sql) ----

alter table public.v2_profiles add column if not exists suspended_at timestamptz;
alter table public.v2_profiles add column if not exists suspended_by_name text;
alter table public.v2_profiles add column if not exists suspend_note text check (suspend_note is null or char_length(suspend_note) <= 200);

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

select pg_temp.patchfn('v2_role', E'where p.user_id = auth.uid()\n    and (not exists', E'where p.user_id = auth.uid() and p.suspended_at is null\n    and (not exists');
select pg_temp.patchfn('v2_real_role', 'p where p.user_id = auth.uid()', 'p where p.user_id = auth.uid() and p.suspended_at is null');
select pg_temp.patchfn('v2__president_ids', $p$where role = 'sails_president'$p$, $p$where role = 'sails_president' and suspended_at is null$p$);
select pg_temp.patchfn('v2_public_sails_officers', $p$where p.email not like '%.test'$p$, $p$where p.email not like '%.test' and p.suspended_at is null$p$);
select pg_temp.patchfn('v2_whoami', $p$if p.role = 'pending' then return jsonb_build_object('kind', 'pending', 'name', p.full_name); end if;$p$,
  $p$if p.suspended_at is not null then return jsonb_build_object('kind', 'suspended', 'name', p.full_name); end if;
    if p.role = 'pending' then return jsonb_build_object('kind', 'pending', 'name', p.full_name); end if;$p$);

select pg_temp.patchfn('v2_profile_role_guard', E'begin\n  if new.role is distinct from old.role and auth.uid() is not null then',
$p$begin
  if (new.suspended_at is distinct from old.suspended_at or new.suspended_by_name is distinct from old.suspended_by_name or new.suspend_note is distinct from old.suspend_note)
     and auth.uid() is not null and coalesce(current_setting('app.suspend', true), '') <> '1' then
    raise exception 'Only the SAILS President can suspend or reactivate an account, from the Accounts screen';
  end if;
  if new.role is distinct from old.role and auth.uid() is not null then$p$);

create or replace function public.v2_set_account_suspended(p_user uuid, p_suspend boolean, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $f$
declare t public.v2_profiles; note text := nullif(left(btrim(coalesce(p_note, '')), 200), '');
begin
  if not public.v2_can('accounts.manage') then raise exception 'Only the SAILS President can suspend or reactivate accounts'; end if;
  if p_user = auth.uid() then raise exception 'You cannot suspend your own account'; end if;
  select * into t from public.v2_profiles where user_id = p_user for update;
  if not found then raise exception 'Account not found'; end if;
  if p_suspend then
    if t.suspended_at is not null then raise exception 'This account is already suspended'; end if;
    if t.role = 'pending' then raise exception 'A pending account is approved or rejected, not suspended'; end if;
    if t.role = 'sails_president' then raise exception 'The SAILS President account cannot be suspended from the app'; end if;
    if t.role = 'mayor' and not exists (select 1 from public.v2_profiles where role = 'mayor' and user_id <> p_user and suspended_at is null) then
      raise exception 'There must always be at least one active Mayor';
    end if;
  elsif t.suspended_at is null then raise exception 'This account is not suspended'; end if;
  perform set_config('app.suspend', '1', true);
  if p_suspend then
    update public.v2_profiles set suspended_at = now(), suspended_by_name = coalesce(public.v2__who(), ''), suspend_note = note, updated_at = now() where user_id = p_user;
    perform public.v2__admin_log('Account suspended', coalesce(t.full_name, t.email, '') || ' (' || t.role || ')' || coalesce(': ' || note, ''));
  else
    update public.v2_profiles set suspended_at = null, suspended_by_name = null, suspend_note = null, updated_at = now() where user_id = p_user;
    perform public.v2__admin_log('Account reactivated', coalesce(t.full_name, t.email, '') || ' (' || t.role || ')');
  end if;
  perform set_config('app.suspend', '', true);
end $f$;

create or replace function public.v2_account_signins() returns table(user_id uuid, last_sign_in_at timestamptz, last_active_at timestamptz)
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not public.v2_can('accounts.manage') then raise exception 'Only the SAILS President can see sign-in times'; end if;
  return query
    select u.id, u.last_sign_in_at,
           greatest(u.last_sign_in_at, max(s.refreshed_at at time zone 'UTC'), max(s.updated_at))
    from auth.users u join public.v2_profiles p on p.user_id = u.id left join auth.sessions s on s.user_id = u.id
    group by u.id, u.last_sign_in_at;
end $f$;

revoke all on function public.v2_set_account_suspended(uuid, boolean, text) from public, anon;
revoke all on function public.v2_account_signins() from public, anon;
grant execute on function public.v2_set_account_suspended(uuid, boolean, text) to authenticated;
grant execute on function public.v2_account_signins() to authenticated;


-- ---------------------------------------------------------------- probes
do $t$
declare lbl text; n int := 0; vic uuid := (select user_id from a where label = 'victim_secretary'); vp uuid := (select user_id from a where label = 'victim_vp');
  pend uuid := (select user_id from a where label = 'victim_pending'); p2 uuid := (select user_id from a where label = 'president2'); tre uuid := (select user_id from a where label = 'victim_treasurer');
  mem uuid := (select id from public.v2_members where status = 'active' limit 1);
  m1 uuid; m2 uuid; logs0 int;
begin
  -- 1 who may suspend (everyone except the President must be blocked; victim stays active)
  for lbl in select label from a where label in ('mayor','vp_internal','vp_external','secretary','treasurer','pio','auditor') order by 1 loop
    perform pg_temp.as_(lbl);
    insert into res values (1, lbl || ' tries to suspend a Secretary', pg_temp.try(format('select public.v2_set_account_suspended(%L, true, %L)', vic, 'x')));
  end loop;
  perform pg_temp.as_('victim_secretary');
  insert into res values (1, 'the Secretary tries to suspend a colleague', pg_temp.try(format('select public.v2_set_account_suspended(%L, true, null)', vp)));
  -- 2 President: blocked cases
  perform pg_temp.as_('president');
  insert into res values (2, 'President suspends self', pg_temp.try(format('select public.v2_set_account_suspended(%L, true, null)', (select user_id from a where label = 'president'))));
  insert into res values (2, 'President suspends another SAILS President account', pg_temp.try(format('select public.v2_set_account_suspended(%L, true, null)', p2)));
  insert into res values (2, 'President suspends a Pending account', pg_temp.try(format('select public.v2_set_account_suspended(%L, true, null)', pend)));
  insert into res values (2, 'President suspends an unknown account', pg_temp.try(format('select public.v2_set_account_suspended(%L, true, null)', gen_random_uuid())));
  insert into res values (2, 'President reactivates an active account', pg_temp.try(format('select public.v2_set_account_suspended(%L, false, null)', vic)));
  -- 3 before
  perform pg_temp.as_('victim_secretary');
  insert into res values (3, 'before: role / staff / whoami', pg_temp.val('select public.v2_role() || ' || quote_literal(' / ') || ' || public.v2_is_staff()::text || ' || quote_literal(' / ') || ' || (public.v2_whoami()->>' || quote_literal('kind') || ')'));
  perform pg_temp.as_('victim_vp');
  insert into res values (3, 'before: VP Internal on the public SAILS list', (select count(*)::text from jsonb_array_elements(public.v2_public_sails_officers()) e where e->>'name' = 'ZZ victim_vp'));
  -- 4 suspend
  perform pg_temp.as_('president');
  insert into res values (4, 'President suspends the Secretary with a note', pg_temp.act(format('select public.v2_set_account_suspended(%L, true, %L)', vic, 'Term ended; testing')));
  insert into res values (4, 'President suspends the VP Internal', pg_temp.act(format('select public.v2_set_account_suspended(%L, true, null)', vp)));
  insert into res values (4, 'President suspends it twice', pg_temp.act(format('select public.v2_set_account_suspended(%L, true, null)', vic)));
  insert into res values (4, 'row after suspend (by, note)', (select suspended_by_name || ' | ' || coalesce(suspend_note, '') || ' | role still ' || role from public.v2_profiles where user_id = vic));
  -- 5 what the suspended person sees
  perform pg_temp.as_('victim_secretary');
  insert into res values (5, 'suspended: role / staff / whoami', pg_temp.val('select coalesce(public.v2_role(), ' || quote_literal('NULL') || ') || ' || quote_literal(' / ') || ' || public.v2_is_staff()::text || ' || quote_literal(' / ') || ' || (public.v2_whoami()->>' || quote_literal('kind') || ')'));
  insert into res values (5, 'suspended: v2_real_role', pg_temp.val('select coalesce(public.v2_real_role(), ' || quote_literal('NULL') || ')'));
  insert into res values (5, 'suspended: can accounts.manage / archive?', pg_temp.val('select public.v2_can(' || quote_literal('accounts.manage') || ')::text'));
  insert into res values (5, 'suspended person clears own suspended_at', pg_temp.try(format('update public.v2_profiles set suspended_at = null where user_id = %L', vic)));
  insert into res values (5, 'suspended person edits own suspend_note', pg_temp.try(format('update public.v2_profiles set suspend_note = null where user_id = %L', vic)));
  insert into res values (5, 'still suspended afterwards', (select (suspended_at is not null)::text from public.v2_profiles where user_id = vic));
  insert into res values (5, 'an active officer edits own name (must still work)', pg_temp.try(format('update public.v2_profiles set full_name = full_name where user_id = %L', vp)));
  perform pg_temp.as_('victim_vp');
  insert into res values (5, 'VP Internal after suspend: still on the public SAILS list?', (select count(*)::text from jsonb_array_elements(public.v2_public_sails_officers()) e where e->>'name' = 'ZZ victim_vp'));
  -- 6 reactivate
  perform pg_temp.as_('president');
  insert into res values (6, 'President reactivates the Secretary', pg_temp.act(format('select public.v2_set_account_suspended(%L, false, null)', vic)));
  insert into res values (6, 'reactivate twice', pg_temp.act(format('select public.v2_set_account_suspended(%L, false, null)', vic)));
  perform pg_temp.as_('victim_secretary');
  insert into res values (6, 'reactivated: role / staff / whoami', pg_temp.val('select coalesce(public.v2_role(), ' || quote_literal('NULL') || ') || ' || quote_literal(' / ') || ' || public.v2_is_staff()::text || ' || quote_literal(' / ') || ' || (public.v2_whoami()->>' || quote_literal('kind') || ')'));
  insert into res values (6, 'reactivated: suspension fields cleared', (select (suspended_at is null and suspended_by_name is null and suspend_note is null)::text from public.v2_profiles where user_id = vic));
  -- 7 last Mayor
  select user_id into m1 from public.v2_profiles where role = 'mayor' and email not like '%.test' order by created_at limit 1;
  select count(*) into n from public.v2_profiles where role = 'mayor';
  insert into res values (7, 'number of Mayor accounts in this database', n::text);
  perform pg_temp.as_('president');
  for m2 in select user_id from public.v2_profiles where role = 'mayor' order by created_at loop
    insert into res values (7, 'suspend Mayor account ' || left(m2::text, 4), pg_temp.act(format('select public.v2_set_account_suspended(%L, true, null)', m2)));
  end loop;
  insert into res values (7, 'active Mayors left (must be >= 1)', (select count(*)::text from public.v2_profiles where role = 'mayor' and suspended_at is null));
  -- 8 a suspended President-side officer loses what the role gave
  perform pg_temp.as_('president');
  perform public.v2_set_account_suspended(tre, true, null);
  perform pg_temp.as_('victim_treasurer');
  insert into res values (8, 'suspended Treasurer: can month.close?', pg_temp.val('select public.v2_can(' || quote_literal('month.close') || ')::text'));
  perform pg_temp.as_('president');
  perform public.v2_set_account_suspended(tre, false, null);
  perform pg_temp.as_('victim_treasurer');
  insert into res values (8, 'reactivated Treasurer: can month.close?', pg_temp.val('select public.v2_can(' || quote_literal('month.close') || ')::text'));
  -- 9 sign-in times
  for lbl in select label from a where label in ('mayor','vp_internal','secretary','treasurer','victim_secretary') order by 1 loop
    perform pg_temp.as_(lbl);
    insert into res values (9, lbl || ' asks for sign-in times', pg_temp.try('select * from public.v2_account_signins()'));
  end loop;
  perform pg_temp.as_('president');
  insert into res values (9, 'President: rows returned / with a sign-in time / with activity', (select count(*) || ' / ' || count(last_sign_in_at) || ' / ' || count(last_active_at) from public.v2_account_signins()));
  insert into res values (9, 'President: new temp accounts show no time', (select count(*)::text from public.v2_account_signins() s join a on a.user_id = s.user_id where a.label like 'victim%' and s.last_sign_in_at is null));
  -- 10 logs and counts
  insert into res values (10, 'admin log lines for suspend / reactivate (this test)', (select string_agg(action, ', ' order by at) from public.v2_admin_log where at > now() - interval '5 minutes' and action in ('Account suspended', 'Account reactivated')));
  insert into res values (10, 'capabilities / role rows unchanged', (select (c.caps = (select count(*) from public.v2_capabilities) and c.rows_ = (select count(*) from public.v2_role_capabilities))::text from before_counts c));
end $t$;
do $o$ declare txt text; begin
  select string_agg(format('%s. %s: %s', step, what, outcome), E'\n' order by step, ctid) into txt from res;
  raise exception E'V118 TRIAL (rolled back)\n%', txt;
end $o$;
