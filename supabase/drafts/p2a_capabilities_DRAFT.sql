-- PHASE 2a DRAFT: capability tables and the v2_can() check.  NOT APPLIED. NOT NUMBERED.
-- It is additive: it creates two tables and one function and changes no existing policy or function,
-- so no role can gain or lose anything by applying it. Nothing reads these tables until a later step (2b)
-- swaps one policy at a time. Rename to the next free vNNN number when approved.
-- Undo: drop function public.v2_can(text); drop table public.v2_role_capabilities; drop table public.v2_capabilities;

create table public.v2_capabilities (
  code        text primary key check (code ~ '^[a-z_]+(\.[a-z_]+)+$'),   -- module.action, e.g. discipline.record
  module      text not null,
  label       text not null,
  note        text,
  created_at  timestamptz not null default now()
);

-- One row = "this role holds this capability". Rows are explicit: where today's rules rely on an alias
-- (the VPs inherit what the old Vice Mayor could do; the Class Treasurer inherits the Treasurer), the
-- seed writes a row for each role, so what you see in this table is exactly what applies.
-- 'president' is a pseudo-role meaning v2_is_president() (the real SAILS President or an active deputy).
create table public.v2_role_capabilities (
  role        text not null check (role in ('mayor','vp_internal','vp_external','secretary','treasurer','class_treasurer',
                                            'class_secretary','auditor','marshall','pio','general_marshal','dept_marshal',
                                            'sails_president','president')),
  capability  text not null references public.v2_capabilities(code) on update cascade on delete cascade,
  primary key (role, capability)
);

alter table public.v2_capabilities      enable row level security;
alter table public.v2_role_capabilities enable row level security;

-- Readable by signed-in staff so the Roles screen can show it. No insert/update/delete policy exists on purpose:
-- changes are made by numbered migrations, reviewed like any other rule change (a screen to edit them is a later decision).
create policy cap_read  on public.v2_capabilities      for select to authenticated using (public.v2_is_staff() or public.v2_is_president());
create policy rcap_read on public.v2_role_capabilities for select to authenticated using (public.v2_is_staff() or public.v2_is_president());

create or replace function public.v2_can(p_cap text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(exists (
    select 1 from public.v2_role_capabilities rc
    where rc.capability = p_cap
      and (rc.role = public.v2_role() or (rc.role = 'president' and public.v2_is_president()))
  ), false)
$$;

revoke all on function public.v2_can(text) from public, anon;
grant execute on function public.v2_can(text) to authenticated;
