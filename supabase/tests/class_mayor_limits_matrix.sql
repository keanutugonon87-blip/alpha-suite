-- v112 rolled-back test (nothing is saved: the script ends with an exception). Paste into execute_sql as one query. It seeds one object in each of the docs and backups buckets (rolled back).
-- Result 25 Dec 2026: 480 comparisons, 68 differ, all intended and only for three accounts, in all four phases (plain, VP Internal, VP External, General Marshal as deputy):
--   Class Mayor (both accounts): gates for backups read, docs read, docs add, docs remove true -> false; backup rows 13 -> 0, document rows 1 -> 0, document upload allowed -> blocked by the row rule;
--   profiles visible +3 (both VPs and the President). Auditor: profiles visible +3. Nobody else differs: VPs, Secretary, President, PIO, the no-role account keep exactly what they had.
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
insert into storage.objects(bucket_id, name) values ('v2-docs', 'zz/seed-doc.txt'), ('v2-backups', 'zz/seed-backup.json');
create function pg_temp.snap(p text) returns void language plpgsql as $f$
declare a record; b boolean := p like 'before%';
begin
  for a in select * from acct loop
    perform set_config('request.jwt.claim.sub', a.user_id::text, true);
    insert into res values (p, a.user_id, 'gate backups read', pg_temp.val(case when b then $q$select public.v2_has_role('mayor', 'vp_internal', 'vp_external')$q$ else $q$select public.v2_can('backup.view')$q$ end));
    insert into res values (p, a.user_id, 'gate docs read', pg_temp.val(case when b then $q$select public.v2_has_role('mayor', 'vp_internal', 'vp_external', 'secretary')$q$ else $q$select public.v2_can('records.read_files')$q$ end));
    insert into res values (p, a.user_id, 'gate docs add', pg_temp.val(case when b then $q$select public.v2_has_role('mayor', 'vp_internal', 'vp_external', 'secretary')$q$ else $q$select public.v2_can('records.edit')$q$ end));
    insert into res values (p, a.user_id, 'gate docs remove', pg_temp.val(case when b then $q$select public.v2_has_role('mayor', 'secretary')$q$ else $q$select public.v2_can('records.manage')$q$ end));
    insert into res values (p, a.user_id, 'storage docs rows', pg_temp.rdh('storage.objects', 'name', $q$bucket_id = 'v2-docs'$q$));
    insert into res values (p, a.user_id, 'storage backups rows', pg_temp.rdh('storage.objects', 'name', $q$bucket_id = 'v2-backups'$q$));
    insert into res values (p, a.user_id, 'storage docs insert', pg_temp.wprobe($q$insert into storage.objects(bucket_id, name) values ('v2-docs', 'zz/probe.txt')$q$));
    insert into res values (p, a.user_id, 'read profiles (rows+hash)', pg_temp.rdh('public.v2_profiles', 'user_id', 'true'));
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
select pg_temp.deputy_run('before_dep_vpe', 'vp_external');
select pg_temp.deputy_run('before_dep_gm', 'general_marshal');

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

select pg_temp.snap('after');
select pg_temp.deputy_run('after_dep_vpi', 'vp_internal');
select pg_temp.deputy_run('after_dep_vpe', 'vp_external');
select pg_temp.deputy_run('after_dep_gm', 'general_marshal');
do $c$
declare ncomp int; nd int;
begin
  select count(*) into ncomp from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') where b.phase like 'before%';
  select count(*) into nd from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') where b.phase like 'before%' and b.outcome is distinct from c.outcome;
  raise exception E'BEFORE -> AFTER: % comparisons, % differ\n%', ncomp, nd,
    coalesce((select string_agg(format('[%s] %s (%s) %s: %s -> %s', b.phase, coalesce(a.role, 'no role'), a.label, b.probe, b.outcome, c.outcome), E'\n' order by b.phase, a.role nulls first, a.label, b.probe)
      from res b join res c on c.user_id = b.user_id and c.probe = b.probe and c.phase = replace(b.phase, 'before', 'after') join acct a on a.user_id = b.user_id
      where b.phase like 'before%' and b.outcome is distinct from c.outcome), '(none)');
end $c$;
