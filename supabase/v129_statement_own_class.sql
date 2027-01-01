-- v129: a student's statement of account counts only the charges of the student's own class.
-- APPLIED 1 Jan 2027 (owner approved v129). Rolled-back trial passed first.
-- Found 1 Jan 2027: v2_self_statement listed every charge of every class in "Still owed". With one class (1-Alpha) nothing shows; once 1-Bravo and the others open
-- collections, an Alpha student would see Bravo's charges as owed. v2_self_check (the "what I owe" card) already filters by class; the statement now does the same.
-- Every charge has a class already (v2_charges.unit_id is NOT NULL and the aa_fill_unit trigger fills it), so the "or c.unit_id is null" part is only a safety net. Payments are unchanged. Grants are unchanged (create or replace keeps them).
create or replace function public.v2_self_statement(p_token text) returns jsonb language plpgsql security definer set search_path = '' as $f$
declare mid uuid; m public.v2_members;
begin
  mid := public.v2_member_from_token(p_token);
  select * into m from public.v2_members where id = mid;
  return jsonb_build_object(
    'name', m.full_name, 'student_no', m.student_no, 'at', now(),
    'payments', (select coalesce(jsonb_agg(jsonb_build_object('at', e.occurred_at,
          'receipt_no', case when e.confirmed_at is not null then e.receipt_no end, 'code', case when e.confirmed_at is not null then e.verify_code end, 'confirmed', e.confirmed_at is not null,
          'for', coalesce(c.title, e.purpose, e.category), 'amount', e.amount, 'method', e.method, 'fund', coalesce(e.fund, c.fund), 'status', e.status)
          order by e.occurred_at desc), '[]'::jsonb)
        from public.v2_entries e left join public.v2_charges c on c.id = e.charge_id
        where e.member_id = mid and e.kind = 'collection' and e.status in ('approved', 'pending')),
    'balances', (select coalesce(jsonb_agg(jsonb_build_object('charge', c.title,
          'due', case when w.id is null then c.amount else 0 end, 'paid', coalesce(p.paid, 0),
          'owed', case when w.id is null then greatest(c.amount - coalesce(p.paid, 0), 0) else 0 end,
          'closed', c.closed, 'waived', w.id is not null) order by c.created_at), '[]'::jsonb)
        from public.v2_charges c
        left join public.v2_waivers w on w.charge_id = c.id and w.member_id = mid
        left join (select charge_id, sum(amount) paid from public.v2_entries
          where member_id = mid and kind = 'collection' and status in ('approved', 'pending') and charge_id is not null group by 1) p on p.charge_id = c.id
        where c.unit_id is null or c.unit_id = m.unit_id));
end $f$;
-- Undo: re-create the function from its previous definition (same text without the last "where c.unit_id is null or c.unit_id = m.unit_id" line).
