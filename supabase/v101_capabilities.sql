-- v101: capability layer, step 2a (Phase 2). Applied 12 Dec 2026 after a rolled-back trial.
-- Additive: two tables and one function. No existing policy or function was changed, and nothing reads these
-- tables yet, so no role gained or lost anything. Later steps (2b) move one module at a time onto v2_can().
-- Design: docs/PHASE2_CAPABILITIES.md.   Check: supabase/tests/capabilities_equivalence.sql.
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
