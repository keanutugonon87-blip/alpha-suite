-- v118: suspend and reactivate an officer account, and show when each account was last used.
-- APPLIED 28 Dec 2026 (owner: "approve v118"). Verified live read-only: 3 columns, 2 functions, 6 functions patched, anon cannot execute, 0 suspended accounts, 149 capabilities, 349 role rows, 0 temp accounts.
-- Trial run (rolled back) is in supabase/tests/suspend_accounts_matrix.sql.
-- Trial result (28 Dec 2026, live database, rolled back): only the SAILS President can suspend; self, another SAILS President account, a Pending account and an unknown account are refused;
--   suspended account: v2_role null, not staff, whoami kind 'suspended', cannot edit its own suspension columns (blocked), role kept; reactivate restores role and access;
--   second Mayor account refused ("at least one active Mayor"); suspended Treasurer loses month.close, regains it on reactivate; sign-in times President only (others blocked);
--   public SAILS list hides a suspended officer; admin log and audit rows written; capabilities (149) and role rows (349) unchanged.
-- Why: the only way to stop an account today is to delete it, which erases the login for good. A suspended account keeps its name, role and history,
--   but v2_role() answers "no role", so every screen and database rule treats the person as having no access. Reactivating gives the same role back.
-- Who: only the SAILS President (accounts.manage, same as approving and deleting accounts). Not yourself, not the SAILS President account, not the last active Mayor,
--   not a Pending account (those are approved or rejected).
-- Changes:
--   1. v2_profiles gets suspended_at, suspended_by_name, suspend_note (the role column is not touched, so reactivation restores it by itself).
--   2. v2_role() and v2_real_role() return null for a suspended account; v2__president_ids() skips it; the public SAILS officers list hides it.
--   3. v2_whoami() answers kind 'suspended' so the app can say so (instead of "expired").
--   4. Guard trigger: the three new columns change only through v2_set_account_suspended() (people can edit their own profile row, so without this a suspended person could un-suspend themselves).
--   5. v2_set_account_suspended(user, suspend, note): checks, change, entry in the admin log (the audit trail also records the row change).
--   6. v2_account_signins(): President only; last sign-in and last activity (from live sessions) for each account. Last activity is newer than last sign-in because phones stay signed in.
-- Not changed: capabilities (still 149), role rows (still 349), students (QR and PIN sign-in), the existing 30-day PIN rule for linked officers.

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

-- the three columns change only through v2_set_account_suspended (it sets app.suspend for its own transaction)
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

-- Undo (if ever needed): re-create v2_role() etc. without "and p.suspended_at is null" (the v117 and earlier definitions are in the earlier migrations / pg_get_functiondef history),
--   drop function public.v2_set_account_suspended(uuid, boolean, text); drop function public.v2_account_signins();
--   then: alter table public.v2_profiles drop column suspended_at, drop column suspended_by_name, drop column suspend_note;
