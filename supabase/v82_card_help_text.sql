-- v82: a student with a replaced or lost QR card is told to ask the SAILS Secretary or VP Internal, not the Treasurer.
do $do$ declare r record; src text; n text;
begin
  for r in select oid, proname from pg_proc where pronamespace = 'public'::regnamespace and proname in ('v2_my_token', 'v2__member_raw') loop
    src := pg_get_functiondef(r.oid);
    if src like '%Ask the Treasurer for your new card%' then
      n := replace(src, 'Ask the Treasurer for your new card', 'Ask the SAILS Secretary or VP Internal for your new card');
      execute n;
    end if;
  end loop;
end $do$;
