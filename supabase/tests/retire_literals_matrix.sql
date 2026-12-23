-- v111 rolled-back test (nothing is saved: the script ends with an exception). Paste into execute_sql as one query.
-- Result 23 Dec 2026: 315 comparisons, 9 differ. All 9 are the duty overview roster for the President and both VPs (3 phases): vp_external and vp_internal are added.
-- Storage gates, storage rows, profile rows (count and hash) and event rows (count and hash) are identical for all 15 accounts in all 3 phases.
-- After the change only v2_schema_marks still holds the word vice_mayor (on purpose); 0 active duty rows on retired roles.
begin;
create temp table acct(user_id uuid, role text, label text, temp boolean);
create temp table res(phase text, user_id uuid, probe text, outcome text);
create temp table eqres(who text, cap text, got boolean, want boolean);
create temp table seedinfo(mid uuid, unit uuid, ct uuid);
do $s$
declare r text; uid uuid; un uuid; mid uuid; ct uuid;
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
  select id, unit_id into mid, un from public.v2_members where status = 'active' limit 1;
  select user_id into ct from acct where role = 'class_treasurer' limit 1;
  insert into seedinfo values (mid, un, ct);
end $s$;
create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  raise exception 'OK';
exception when others then
  if sqlerrm = 'OK' then return 'passed'; end if;
  if sqlerrm like 'Only %' or sqlerrm in ('Not allowed', 'Staff only') or sqlerrm like 'You can link only%' or sqlerrm like 'You can unlink only%' then return 'blocked'; end if;
  return 'passed';
end $f$;
create function pg_temp.val(p_sql text) returns text language plpgsql as $f$
declare v text;
begin
  execute p_sql into v;
  return coalesce(left(v, 200), '(null)');
exception when others then
  return 'err:' || left(sqlerrm, 60);
end $f$;
create function pg_temp.rd(p_tbl text) returns text language plpgsql as $f$
declare n bigint;
begin
  execute 'set local role authenticated';
  execute 'select count(*) from public.' || p_tbl into n;
  raise exception 'ROWS:%', n;
exception when others then
  if sqlerrm like 'ROWS:%' then return substr(sqlerrm, 6); end if;
  return 'err:' || left(sqlerrm, 60);
end $f$;
create function pg_temp.wprobe(p_sql text) returns text language plpgsql as $f$
declare n bigint;
begin
  execute 'set local role authenticated';
  execute p_sql;
  get diagnostics n = row_count;
  raise exception 'ROWS:%', n;
exception when others then
  if sqlerrm like 'ROWS:%' then return 'rows=' || substr(sqlerrm, 6); end if;
  if sqlerrm like '%row-level security%' then return 'rls'; end if;
  return 'err:' || left(sqlerrm, 60);
end $f$;
create function pg_temp.rdh(p_tbl text, p_col text, p_where text) returns text language plpgsql as $f$
declare r text;
begin
  execute 'set local role authenticated';
  execute 'select count(*) || '':'' || coalesce(md5(string_agg(' || p_col || '::text, '','' order by ' || p_col || ')), ''-'') from ' || p_tbl || ' where ' || p_where into r;
  raise exception 'ROWS:%', r;
exception when others then
  if sqlerrm like 'ROWS:%' then return substr(sqlerrm, 6); end if;
  return 'err:' || left(sqlerrm, 60);
end $f$;
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; b boolean := p like 'before%';
begin
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    insert into res values (p, a.user_id, 'storage backups gate', pg_temp.val(case when b then $q$select public.v2_has_role('mayor', 'vice_mayor')$q$ else $q$select public.v2_has_role('mayor', 'vp_internal', 'vp_external')$q$ end));
    insert into res values (p, a.user_id, 'storage docs gate', pg_temp.val(case when b then $q$select public.v2_has_role('mayor', 'vice_mayor', 'secretary')$q$ else $q$select public.v2_has_role('mayor', 'vp_internal', 'vp_external', 'secretary')$q$ end));
    insert into res values (p, a.user_id, 'storage docs rows', pg_temp.rdh('storage.objects', 'id', $q$bucket_id = 'v2-docs'$q$));
    insert into res values (p, a.user_id, 'storage backups rows', pg_temp.rdh('storage.objects', 'id', $q$bucket_id = 'v2-backups'$q$));
    insert into res values (p, a.user_id, 'read profiles (rows+hash)', pg_temp.rdh('public.v2_profiles', 'user_id', 'true'));
    insert into res values (p, a.user_id, 'read events (rows+hash)', pg_temp.rdh('public.v2_events', 'id', 'true'));
    insert into res values (p, a.user_id, 'duty overview roster', pg_temp.val($q$select coalesce(string_agg(distinct e->>'role', ',' order by e->>'role'), '(empty)') from jsonb_array_elements(public.v2_duty_overview()) e$q$));
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
end $f$;
create function pg_temp.deputy_run(p_phase text, p_who text) returns void language plpgsql as $f$
declare jid uuid := (select user_id from acct where role = 'sails_president' and not temp limit 1);
begin
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_set((select user_id from acct where role = p_who and not temp limit 1), current_date, current_date + 3);
  perform pg_temp.snap(p_phase);
  perform set_config('request.jwt.claim.sub', jid::text, true);
  perform public.v2_deputy_revoke();
end $f$;
select pg_temp.snap('before');
select pg_temp.deputy_run('before_dep_vpi', 'vp_internal');
select pg_temp.deputy_run('before_dep_gm', 'general_marshal');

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

-- 1. Duty roster: both VPs replace the retired Vice Mayor; the retired SAILS Officer slot goes.
select pg_temp.patchfn('v2__duty_notify',
  $p$'mayor','vice_mayor','secretary','treasurer','auditor','marshall','sails','pio'$p$,
  $p$'mayor','vp_internal','vp_external','secretary','treasurer','auditor','marshall','pio'$p$);
select pg_temp.patchfn('v2__duty_notify',
  $p$where role in ('mayor', 'vice_mayor') loop$p$,
  $p$where role in ('vp_internal', 'vp_external') loop$p$);
select pg_temp.patchfn('v2_duty_overview',
  $p$'mayor','vice_mayor','secretary','treasurer','auditor','marshall','sails','pio'$p$,
  $p$'mayor','vp_internal','vp_external','secretary','treasurer','auditor','marshall','pio'$p$, 2);
select pg_temp.patchfn('v2_duty_save',
  $p$'mayor','vice_mayor','secretary','treasurer','auditor','marshall','sails','pio'$p$,
  $p$'mayor','vp_internal','vp_external','secretary','treasurer','auditor','marshall','pio'$p$);
update public.v2_duty_templates set active = false where role in ('vice_mayor', 'sails') and active;

-- 2. Dead literals (no account holds these roles): nothing changes for anyone.
select pg_temp.patchfn('v2_event_order',
  $p$'general_marshal', 'marshall', 'sails');$p$,
  $p$'general_marshal', 'marshall');$p$);
select pg_temp.patchfn('v2_vp_routine',
  $p$public.v2_role() in ('vp_internal', 'vice_mayor') then$p$,
  $p$public.v2_role() = 'vp_internal' then$p$);
alter policy events_read on public.v2_events using (public.v2_is_staff() and public.v2__unit_ok(unit_id) and (coalesce(public.v2_role(), '') <> 'secretary' or report_sent_at is not null) and (coalesce(public.v2_role(), '') <> all (array['class_secretary', 'marshall']) or ordered_at is not null));
alter policy profiles_read on public.v2_profiles using (
  user_id = (select auth.uid())
  or public.v2_can('org.see_all')
  or (public.v2_role() = 'auditor' and role = any (array['secretary', 'treasurer', 'class_treasurer', 'class_secretary', 'auditor', 'marshall', 'pio']))
  or (public.v2_role() = 'mayor' and (role = any (array['secretary', 'treasurer', 'auditor', 'pio']) or (role = any (array['class_treasurer', 'class_secretary', 'marshall']) and public.v2__user_in_my_unit(user_id))))
  or (public.v2_role() = 'treasurer' and role = 'class_treasurer')
  or (public.v2_role() = 'secretary' and role = 'class_secretary')
  or (public.v2_role() = 'dept_marshal' and role = 'marshall'));

-- 3. Storage: the Vice Mayor alias in v2_has_role becomes the two VP roles named outright, then the alias goes.
alter policy v2_backups_read on storage.objects using (bucket_id = 'v2-backups' and public.v2_has_role('mayor', 'vp_internal', 'vp_external'));
alter policy v2_docs_add on storage.objects with check (bucket_id = 'v2-docs' and (select public.v2_has_role('mayor', 'vp_internal', 'vp_external', 'secretary')));
alter policy v2_docs_read on storage.objects using (bucket_id = 'v2-docs' and (select public.v2_has_role('mayor', 'vp_internal', 'vp_external', 'secretary')));
select pg_temp.patchfn('v2_has_role',
  $p$
    or (public.v2_role() in ('vp_internal', 'vp_external') and 'vice_mayor' = any(roles))$p$,
  $p$$p$);

select pg_temp.snap('after');
select pg_temp.deputy_run('after_dep_vpi', 'vp_internal');
select pg_temp.deputy_run('after_dep_gm', 'general_marshal');
do $c$
declare ncomp int; nd int; rem text;
begin
  select count(*) into ncomp from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') where b.phase like 'before%';
  select count(*) into nd from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') where b.phase like 'before%' and b.outcome is distinct from c.outcome;
  select string_agg(x, ', ') into rem from (
    select 'function ' || p.proname x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f' and (pg_get_functiondef(p.oid) like '%vice_mayor%' or pg_get_functiondef(p.oid) like '%''sails''%')
    union all select 'policy ' || pol.polname from pg_policy pol where coalesce(pg_get_expr(polqual, polrelid), '') || coalesce(pg_get_expr(polwithcheck, polrelid), '') like any (array['%vice_mayor%', '%''sails''%'])) q;
  raise exception E'BEFORE -> AFTER: % comparisons, % differ\nStill containing a retired literal after the change: %\nActive duty rows on retired roles: %\n%', ncomp, nd, coalesce(rem, '(none)'),
    (select count(*) from public.v2_duty_templates where role in ('vice_mayor', 'sails') and active),
    coalesce((select string_agg(format('[%s] %s (%s) %s: %s -> %s', b.phase, coalesce(a.role, 'no role'), a.label, b.probe, b.outcome, c.outcome), E'\n' order by b.phase, a.role nulls first, a.label, b.probe)
      from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') join acct a on a.user_id = b.user_id
      where b.phase like 'before%' and b.outcome is distinct from c.outcome), '(none)');
end $c$;
