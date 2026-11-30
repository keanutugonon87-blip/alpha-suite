-- v88: daily question limit for the Help Desk AI (counted per person-device network and overall, Manila day).
create table if not exists public.v2_help_ai_usage (
  day date not null, k text not null, n int not null default 0,
  primary key (day, k)
);
alter table public.v2_help_ai_usage enable row level security;   -- no policies: only the edge function (service role) uses it

create or replace function public.v2_help_ai_hit(p_k text, p_limit int, p_global int, p_consume boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d date := (now() at time zone 'Asia/Manila')::date; mine int; alln int;
begin
  select coalesce(n,0) into mine from public.v2_help_ai_usage where day = d and k = p_k;
  select coalesce(n,0) into alln from public.v2_help_ai_usage where day = d and k = 'all';
  mine := coalesce(mine,0); alln := coalesce(alln,0);
  if mine >= p_limit then return jsonb_build_object('ok', false, 'why', 'daily', 'used', mine, 'limit', p_limit); end if;
  if alln >= p_global then return jsonb_build_object('ok', false, 'why', 'global', 'used', mine, 'limit', p_limit); end if;
  if p_consume then
    insert into public.v2_help_ai_usage(day,k,n) values (d,p_k,1) on conflict (day,k) do update set n = public.v2_help_ai_usage.n + 1;
    insert into public.v2_help_ai_usage(day,k,n) values (d,'all',1) on conflict (day,k) do update set n = public.v2_help_ai_usage.n + 1;
    mine := mine + 1;
  end if;
  delete from public.v2_help_ai_usage where day < d - 7;
  return jsonb_build_object('ok', true, 'used', mine, 'limit', p_limit);
end $$;
revoke all on function public.v2_help_ai_hit(text,int,int,boolean) from public, anon, authenticated;
grant execute on function public.v2_help_ai_hit(text,int,int,boolean) to service_role;
