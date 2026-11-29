-- v84: a Class Mayor's request for class funds goes to the SAILS Treasurer, who answers it (needs v46, v83).
-- Other reports and requests (initiatives, activities, other) still go to the SAILS VP Internal. The President can answer any of them.
-- Safe to run again.
alter policy casks_read on public.v2_class_asks
  using (from_id = auth.uid() or public.v2_role() = 'vp_internal' or public.v2_is_president() or (kind = 'funds' and public.v2_role() = 'treasurer'));

do $do$ declare src text; n text;
begin
  src := pg_get_functiondef('public.v2_class_ask(text,text,text,numeric)'::regprocedure);
  n := replace(src, 'for v in select user_id from public.v2_profiles where role = ''vp_internal'' loop', 'for v in select user_id from public.v2_profiles where role = (case when p_kind = ''funds'' then ''treasurer'' else ''vp_internal'' end) loop');
  if n = src then raise exception 'patch missed: ask push'; end if;
  src := n;
  n := replace(src, 'perform public.v2__directive_push(v.user_id, ''Request from the Class Mayor'', btrim(p_title));', 'perform public.v2__directive_push(v.user_id, case when p_kind = ''funds'' then ''Funds request from the Class Mayor'' else ''Request from the Class Mayor'' end, btrim(p_title));');
  if n = src then raise exception 'patch missed: ask title'; end if;
  execute n;

  src := pg_get_functiondef('public.v2_class_ask_decide(uuid,boolean,text)'::regprocedure);
  n := replace(src, 'if public.v2_role() <> ''vp_internal'' and not public.v2_is_president() then raise exception ''Only the VP Internal decides on this''; end if;', '');
  if n = src then raise exception 'patch missed: old gate'; end if;
  src := n;
  n := replace(src, 'if a.id is null then raise exception ''Request not found''; end if;', 'if a.id is null then raise exception ''Request not found''; end if; if not public.v2_is_president() and public.v2_role() is distinct from (case when a.kind = ''funds'' then ''treasurer'' else ''vp_internal'' end) then raise exception ''%'', case when a.kind = ''funds'' then ''Only the SAILS Treasurer answers a request for class funds'' else ''Only the VP Internal decides on this'' end; end if;');
  if n = src then raise exception 'patch missed: new gate'; end if;
  execute n;
end $do$;

do $do$ declare src text;
begin
  select pg_get_functiondef('public.v2_schema_marks()'::regprocedure) into src;
  if src not like '%''v84''%' then
    src := replace(src, E'  return mk;', E'  mk := mk || jsonb_build_object(''v84'', pg_get_functiondef(''public.v2_class_ask_decide(uuid,boolean,text)''::regprocedure) like ''%SAILS Treasurer answers%'');\n  return mk;');
    execute src;
  end if;
end $do$;
