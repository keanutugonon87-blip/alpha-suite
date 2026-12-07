-- v99 (APPLIED live 7 Dec 2026): history of changes for an archive document (blueprint 6.7 "version history").
-- Read-only. The Secretary, the VP Internal and the President (the three offices that already read every archive row)
-- can see who did what to one document and when: created, edited (which parts), sent for review, reviewed, approved, returned, taken down.
-- It reads the existing audit trail; it never shows the text itself, only which parts changed. Needs v86, v87 and the audit trigger on v2_archive.
-- Safe to run again.

create or replace function public.v2_archive_history(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not (coalesce(public.v2_role(), '') in ('secretary', 'vp_internal') or public.v2_is_president()) then raise exception 'Not allowed'; end if;
  if not exists (select 1 from public.v2_audit where table_name = 'v2_archive' and row_id = p_id::text) then raise exception 'No history for this document'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'at', a.at, 'actor_name', a.actor_name, 'action', a.action,
      'from_status', a.old_row ->> 'status', 'to_status', a.new_row ->> 'status',
      'note', case when a.action = 'UPDATE' and (a.new_row ->> 'status') is distinct from (a.old_row ->> 'status') then a.new_row ->> 'note' end,
      'changed', case when a.action = 'UPDATE' then (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(a.new_row) k
                    where k in ('title', 'kind', 'on_date', 'body', 'link', 'ref_no') and (a.new_row -> k) is distinct from (a.old_row -> k)) else '[]'::jsonb end
    ) order by a.at)
    from public.v2_audit a where a.table_name = 'v2_archive' and a.row_id = p_id::text), '[]'::jsonb);
end $$;
revoke execute on function public.v2_archive_history(uuid) from public, anon;
grant execute on function public.v2_archive_history(uuid) to authenticated;

-- UNDO: drop function if exists public.v2_archive_history(uuid);
