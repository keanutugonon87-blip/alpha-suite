-- v81: the system check no longer reports weekly jobs as late.
-- It gave every job 30 hours, so the weekly summary and the Friday class-report nudge were flagged a day after each run. Weekly jobs now get 8 days.
do $do$ declare src text; n text;
begin
  src := pg_get_functiondef('public.v2__problems()'::regprocedure);
  if src not like '%alpha28-weekly-summary%' then
    n := replace(src, 'when ''alpha28-weekly-backup'' then interval ''9 days''', 'when ''alpha28-weekly-backup'' then interval ''9 days'' when ''alpha28-weekly-summary'' then interval ''8 days'' when ''alpha28-class-report-nudge'' then interval ''8 days''');
    if n = src then raise exception 'patch missed: v2__problems'; end if;
    execute n;
  end if;
end $do$;

do $do$ declare src text;
begin
  select pg_get_functiondef('public.v2_schema_marks()'::regprocedure) into src;
  if src not like '%''v81''%' then
    src := replace(src, E'  return mk;', E'  mk := mk || jsonb_build_object(''v81'', pg_get_functiondef(''public.v2__problems()''::regprocedure) like ''%alpha28-weekly-summary%'');\n  return mk;');
    execute src;
  end if;
end $do$;
