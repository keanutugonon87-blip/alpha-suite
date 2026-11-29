-- v85 (needs v80, v84):
--  1. QR cards can be made only by the President, VP Internal, VP External and Secretary (not the Treasurer).
--  2. Tools that only the Class Mayor could use (duty list, folders, event report, office posts) also work for the President.
--  3. A student's access request that waits more than 3 days alerts the approver (VP Internal, then President), at most every 3 days.
--  4. A Class Mayor can attach photos (a quote, a receipt) to a funds request, and the Treasurer records the amount released.
-- Safe to run again.

-- 1 and 2: small one-line patches, each checked so a miss stops the whole run
do $do$
declare
  t text[] := array[
    'v2_member_token(uuid)', '''secretary'',''treasurer'') then raise', '''secretary'') then raise',
    'v2_duty_delete(uuid)', 'if not public.v2_has_role(''mayor'') then', 'if not (public.v2_has_role(''mayor'') or public.v2_is_real_president()) then',
    'v2_duty_remind_now(text)', 'if not public.v2_has_role(''mayor'') then', 'if not (public.v2_has_role(''mayor'') or public.v2_is_real_president()) then',
    'v2_duty_save(uuid,text,text,text,text,integer[],integer,date,boolean)', 'if not public.v2_has_role(''mayor'') then', 'if not (public.v2_has_role(''mayor'') or public.v2_is_real_president()) then',
    'v2_duty_settings()', 'if not public.v2_has_role(''mayor'', ''vice_mayor'') then', 'if not (public.v2_has_role(''mayor'', ''vice_mayor'') or public.v2_is_real_president()) then',
    'v2_duty_templates_list()', 'if not public.v2_has_role(''mayor'', ''vice_mayor'') then', 'if not (public.v2_has_role(''mayor'', ''vice_mayor'') or public.v2_is_real_president()) then',
    'v2_folder_save(uuid,text)', 'if not public.v2_has_role(''mayor'', ''secretary'') then', 'if not (public.v2_has_role(''mayor'', ''secretary'') or public.v2_is_real_president()) then',
    'v2_folder_delete(uuid)', 'if not public.v2_has_role(''mayor'', ''secretary'') then', 'if not (public.v2_has_role(''mayor'', ''secretary'') or public.v2_is_real_president()) then',
    'v2_event_notify(uuid)', 'if not public.v2_has_role(''mayor'', ''pio'') then', 'if not (public.v2_has_role(''mayor'', ''pio'') or public.v2_is_real_president()) then',
    'v2_office_can(text)', 'then public.v2_role() in (''mayor'', ''pio'')', 'then (public.v2_role() in (''mayor'', ''pio'') or public.v2_is_real_president())',
    'v2_office_can(text)', 'then public.v2_role() in (''mayor'', ''marshall'')', 'then (public.v2_role() in (''mayor'', ''marshall'') or public.v2_is_real_president())'
  ];
  i int; src text; n text;
begin
  for i in 0 .. array_length(t, 1) / 3 - 1 loop
    src := pg_get_functiondef(('public.' || t[i * 3 + 1])::regprocedure);
    n := replace(src, t[i * 3 + 2], t[i * 3 + 3]);
    if n = src then raise exception 'patch missed: % (%)', t[i * 3 + 1], i; end if;
    execute n;
  end loop;
end $do$;

-- 3: access requests that wait too long
alter table public.v2_access add column if not exists nudged_at timestamptz;

create or replace function public.v2__access_nudge() returns int
language plpgsql security definer set search_path = '' as $$
declare a record; v record; n int := 0;
begin
  for a in select x.member_id, x.status, m.full_name from public.v2_access x join public.v2_members m on m.id = x.member_id
           where x.status in ('pending', 'vpi_ok') and not x.grandfathered
             and coalesce(x.vpi_at, x.requested_at) < now() - interval '3 days'
             and (x.nudged_at is null or x.nudged_at < now() - interval '3 days') loop
    for v in select user_id from public.v2_profiles where role = (case when a.status = 'pending' then 'vp_internal' else 'sails_president' end) loop
      perform public.v2__directive_push(v.user_id, 'A student is still waiting for access', a.full_name || ' has waited more than 3 days. Open Student access.');
    end loop;
    update public.v2_access set nudged_at = now() where member_id = a.member_id;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.v2__access_nudge() from public, anon, authenticated;
do $do$ begin
  if not exists (select 1 from cron.job where jobname = 'alpha28-access-nudge') then
    perform cron.schedule('alpha28-access-nudge', '10 0 * * *', 'select public.v2__access_nudge()');
  end if;
end $do$;

-- 4: photos and the released amount on funds requests
alter table public.v2_class_asks add column if not exists released_amount numeric(12, 2) check (released_amount is null or released_amount >= 0);
alter table public.v2_class_asks add column if not exists released_at timestamptz;
alter table public.v2_class_asks add column if not exists released_by_name text;

alter policy caphotos_read on public.v2_class_ask_photos using (exists (select 1 from public.v2_class_asks a where a.id = v2_class_ask_photos.ask_id
  and (a.from_id = (select auth.uid()) or public.v2_role() = 'vp_internal' or public.v2_is_president() or (a.kind = 'funds' and public.v2_role() = 'treasurer'))));
do $do$ begin
  if not exists (select 1 from pg_policies where tablename = 'v2_class_ask_photos' and policyname = 'caphotos_mayor_ins') then
    create policy caphotos_mayor_ins on public.v2_class_ask_photos for insert to authenticated
      with check (by_id = (select auth.uid()) and exists (select 1 from public.v2_class_asks a where a.id = ask_id and a.from_id = (select auth.uid()) and a.status = 'open'));
  end if;
end $do$;

create or replace function public.v2_class_ask_release(p_id uuid, p_amount numeric) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.v2_class_asks; who text := public.v2__who();
begin
  if not (public.v2_role() = 'treasurer' or public.v2_is_president()) then raise exception 'Only the SAILS Treasurer records the amount released'; end if;
  select * into a from public.v2_class_asks where id = p_id for update;
  if a.id is null or a.kind <> 'funds' then raise exception 'Request not found'; end if;
  if a.status <> 'approved' then raise exception 'Approve the request first'; end if;
  if p_amount is null or p_amount < 0 then raise exception 'Enter the amount released'; end if;
  update public.v2_class_asks set released_amount = p_amount, released_at = now(), released_by_name = who where id = p_id;
  perform public.v2__directive_push(a.from_id, 'Funds released', a.title || ' · ₱' || to_char(p_amount, 'FM999,999,990.00'));
end $$;
revoke all on function public.v2_class_ask_release(uuid, numeric) from public, anon;
grant execute on function public.v2_class_ask_release(uuid, numeric) to authenticated;

do $do$ declare src text;
begin
  select pg_get_functiondef('public.v2_schema_marks()'::regprocedure) into src;
  if src not like '%''v85''%' then
    src := replace(src, E'  return mk;', E'  mk := mk || jsonb_build_object(''v85'', to_regprocedure(''public.v2_class_ask_release(uuid,numeric)'') is not null);\n  return mk;');
    execute src;
  end if;
end $do$;
