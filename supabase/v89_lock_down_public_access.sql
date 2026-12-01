-- v89 · Lock down what a visitor who is not signed in can reach, cap free-text lengths, and add an audit check.
-- Nothing here changes what signed-in users or the public pages can do. Safe to run twice.
--
-- 1. The public pages only call database functions (never tables), so visitors keep EXECUTE on those functions only.
-- 2. Every table loses its direct permissions for visitors (row-level security already stopped them; this is a second lock).
-- 3. New functions are no longer open to visitors by default.
-- 4. Free-text columns get a generous length cap (new and edited rows only).
-- 5. v2_sql_audit() lists anything that looks wrong; the Setup page shows it.

-- 1 + 2 + 3 ---------------------------------------------------------------------------------------------
do $do$
declare
  f text; t text;
  keep text[] := array[
    -- public pages and the student flow (everything the app calls without an officer login)
    'v2_access_request','v2_access_status','v2_fund_request','v2_my_fund_requests','v2_my_record_requests','v2_my_token',
    'v2_record_request','v2_self_check','v2_self_statement','v2_self_year','v2_verify_receipt','v2_verify_legacy_receipt',
    'v2_gate','v2_whoami','v2_push_subscribe_member','v2_push_unsubscribe','v2_leaderboard','v2_submit_score'];
begin
  -- functions: visitors keep only the list above and the v2_public_* pages
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.prokind = 'f' and p.proname <> all (keep) and p.proname not like 'v2\_public\_%'
             and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')   -- leave extension functions alone
  loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;

  -- tables and sequences: no direct visitor access at all
  for t in select format('%I.%I', n.nspname, c.relname) from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind in ('r','v','m','p')
  loop
    execute format('revoke all on table %s from anon', t);
  end loop;
  for t in select format('%I.%I', n.nspname, c.relname) from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'S'
  loop
    execute format('revoke all on sequence %s from anon', t);
  end loop;
end $do$;

-- Functions and tables created from now on are closed to visitors unless a script opens them on purpose.
alter default privileges for role postgres in schema public revoke execute on functions from public, anon;
alter default privileges for role postgres in schema public revoke all on tables from anon;
alter default privileges for role postgres in schema public revoke all on sequences from anon;

-- 4 · length caps ---------------------------------------------------------------------------------------
do $do$
declare r record; cap int; mx int; cname text;
begin
  for r in
    select c.table_name tn, c.column_name cn from information_schema.columns c
    join information_schema.tables t on t.table_schema = c.table_schema and t.table_name = c.table_name and t.table_type = 'BASE TABLE'
    where c.table_schema = 'public' and c.table_name like 'v2\_%' and c.data_type = 'text'
      and c.column_name in ('title','name','full_name','label','purpose','note','reason','body','message','answer','description','text','reply','decision_note','answer_note','response')
      and c.table_name not in ('v2_archive','v2_sql_applied','v2_backup_log')
  loop
    cap := case when r.cn in ('title','name','full_name','label','purpose') then 300
                when r.cn in ('note','reason','answer_note','decision_note','reply','response') then 3000 else 8000 end;
    cname := left(r.tn || '_' || r.cn || '_len', 63);
    if exists (select 1 from pg_constraint where conname = cname) then continue; end if;
    execute format('select coalesce(max(char_length(%I)), 0) from public.%I', r.cn, r.tn) into mx;
    if mx > cap then raise notice 'skipped %.%: existing text is % long', r.tn, r.cn, mx; continue; end if;
    execute format('alter table public.%I add constraint %I check (%I is null or char_length(%I) <= %s) not valid', r.tn, cname, r.cn, r.cn, cap);
  end loop;
end $do$;

-- 5 · audit check ---------------------------------------------------------------------------------------
create or replace function public.v2_sql_audit()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  keep text[] := array[
    'v2_access_request','v2_access_status','v2_fund_request','v2_my_fund_requests','v2_my_record_requests','v2_my_token',
    'v2_record_request','v2_self_check','v2_self_statement','v2_self_year','v2_verify_receipt','v2_verify_legacy_receipt',
    'v2_gate','v2_whoami','v2_push_subscribe_member','v2_push_unsubscribe','v2_leaderboard','v2_submit_score'];
  dyn jsonb; anon_fn jsonb; anon_tb jsonb;
begin
  if not public.v2_is_staff() then raise exception 'Staff only'; end if;
  -- functions that run SQL built from text (EXECUTE with || or format(... %s ...))
  select coalesce(jsonb_agg(p.proname order by p.proname), '[]') into dyn
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.prokind = 'f'
    and pg_get_functiondef(p.oid) ~* '\yexecute\s+(format\s*\([^;]*%s|[^;]*\|\|)';
  -- functions a visitor can run that are not on the public list
  select coalesce(jsonb_agg(p.proname order by p.proname), '[]') into anon_fn
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.prokind = 'f' and has_function_privilege('anon', p.oid, 'execute')
    and p.proname <> all (keep) and p.proname not like 'v2\_public\_%';
  -- tables a visitor has any direct permission on
  select coalesce(jsonb_agg(distinct table_name order by table_name), '[]') into anon_tb
  from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public';
  return jsonb_build_object('dynamic_sql', dyn, 'visitor_functions', anon_fn, 'visitor_tables', anon_tb,
    'ok', dyn = '[]'::jsonb and anon_fn = '[]'::jsonb and anon_tb = '[]'::jsonb);
end $$;
revoke all on function public.v2_sql_audit() from public, anon;
grant execute on function public.v2_sql_audit() to authenticated, service_role;

-- Setup page mark
do $do$ declare src text;
begin
  select pg_get_functiondef('public.v2_schema_marks()'::regprocedure) into src;
  if src not like '%''v89''%' then
    src := replace(src, E'  return mk;', E'  mk := mk || jsonb_build_object(''v89'', to_regprocedure(''public.v2_sql_audit()'') is not null);\n  return mk;');
    execute src;
  end if;
end $do$;
