-- v90 · Help Desk log: questions the AI could not answer, and thumbs up/down on its answers.
-- Written only by the help-ai edge function (service role). No names or student IDs are stored (numbers that look like IDs are removed first).
-- Staff read a summary through v2_help_log_summary(). Safe to run twice.
create table if not exists public.v2_help_log (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  kind text not null check (kind in ('unsure','up','down')),
  q text not null check (char_length(q) <= 300),
  a text check (a is null or char_length(a) <= 1500),
  lang text,
  audience text
);
alter table public.v2_help_log enable row level security;   -- no policies: service role only
revoke all on public.v2_help_log from anon, authenticated;
grant all on public.v2_help_log to service_role;
create index if not exists v2_help_log_created on public.v2_help_log (created_at desc);

create or replace function public.v2_help_log_summary(p_days int default 14)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not (public.v2_has_role('secretary', 'vp_internal') or public.v2_is_president()) then raise exception 'Staff only'; end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(kind, n), '{}') from (select kind, count(*) n from public.v2_help_log where created_at > now() - make_interval(days => greatest(1, least(p_days, 90))) group by kind) c),
    'top', (select coalesce(jsonb_agg(t order by (t->>'n')::int desc), '[]') from (
              select jsonb_build_object('q', lower(q), 'kind', kind, 'n', count(*), 'last', max(created_at)) t
              from public.v2_help_log where kind in ('unsure','down') and created_at > now() - make_interval(days => greatest(1, least(p_days, 90)))
              group by lower(q), kind order by count(*) desc limit 40) s));
end $$;
revoke all on function public.v2_help_log_summary(int) from public, anon;
grant execute on function public.v2_help_log_summary(int) to authenticated, service_role;

-- keep the log small: drop rows older than 90 days whenever the summary is installed or re-run
delete from public.v2_help_log where created_at < now() - interval '90 days';
