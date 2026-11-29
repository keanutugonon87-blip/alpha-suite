-- v83: updates on any SAILS initiative or activity, not only purchases (needs v71).
-- The SAILS VP Internal can now post an update for any initiative (item "initiative:<name>") with activity stages:
-- planning, preparing, ongoing, done. Counts and money stay optional. Safe to run again.
alter table public.v2_procurement drop constraint if exists v2_procurement_stage_check;
alter table public.v2_procurement add constraint v2_procurement_stage_check
  check (stage in ('names', 'payments', 'ordered', 'production', 'ready', 'distributed', 'planning', 'preparing', 'ongoing', 'done'));

do $do$ declare src text; n text;
begin
  src := pg_get_functiondef('public.v2_proc_post(text,text,text,int,int,numeric,numeric,date,text)'::regprocedure);
  n := replace(src, 'if p_stage not in (''names'', ''payments'', ''ordered'', ''production'', ''ready'', ''distributed'') then', 'if p_stage not in (''names'', ''payments'', ''ordered'', ''production'', ''ready'', ''distributed'', ''planning'', ''preparing'', ''ongoing'', ''done'') then');
  if n = src then raise exception 'patch missed: stage list'; end if;
  src := n;
  n := replace(src, 'when ''production'' then ''in production'' when ''ready'' then ''ready for pickup'' else ''distributed'' end;', 'when ''production'' then ''in production'' when ''ready'' then ''ready for pickup'' when ''planning'' then ''planning'' when ''preparing'' then ''preparing'' when ''ongoing'' then ''ongoing'' when ''done'' then ''done'' else ''distributed'' end;');
  if n = src then raise exception 'patch missed: stage words'; end if;
  execute n;
end $do$;

do $do$ declare src text;
begin
  select pg_get_functiondef('public.v2_schema_marks()'::regprocedure) into src;
  if src not like '%''v83''%' then
    src := replace(src, E'  return mk;', E'  mk := mk || jsonb_build_object(''v83'', exists (select 1 from pg_constraint where conname = ''v2_procurement_stage_check'' and pg_get_constraintdef(oid) like ''%planning%''));\n  return mk;');
    execute src;
  end if;
end $do$;
