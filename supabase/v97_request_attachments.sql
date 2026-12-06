-- v97 (APPLIED live 7 Dec 2026): supporting documents (photos of quotations, price lists, letters) on a fund budget request.
-- Photos are stored small, inside the request row, the same way receipts are stored on expenses.
-- They can only be added or removed while the request is a draft or has been returned (the existing row rule already says so);
-- once it is sent to the President they are locked together with the rest of the request.
-- The audit trail keeps only the NUMBER of attachments, never the pictures, so it stays small.

alter table public.v2_budget_requests add column if not exists attachments jsonb not null default '[]'::jsonb;
alter table public.v2_budget_requests add column if not exists attachment_count integer generated always as (case when jsonb_typeof(attachments) = 'array' then jsonb_array_length(attachments) else 0 end) stored;

create or replace function public.v2_fbr_attach_guard() returns trigger
language plpgsql set search_path = '' as $$
declare a jsonb;
begin
  if jsonb_typeof(new.attachments) is distinct from 'array' then raise exception 'Attachments must be a list'; end if;
  if jsonb_array_length(new.attachments) > 5 then raise exception 'At most 5 supporting documents per request'; end if;
  for a in select * from jsonb_array_elements(new.attachments) loop
    if jsonb_typeof(a) is distinct from 'object' or coalesce(a ->> 'image', '') !~ '^data:image/(jpeg|png|webp);base64,' then raise exception 'Supporting documents must be photos (JPEG, PNG or WebP)'; end if;
    if length(a ->> 'image') > 450000 then raise exception 'One photo is too large. Take it again or crop it.'; end if;
    if length(coalesce(a ->> 'name', '')) > 80 then raise exception 'A document name is too long'; end if;
  end loop;
  return new;
end $$;
drop trigger if exists v2_fbr_attach_guard on public.v2_budget_requests;
create trigger v2_fbr_attach_guard before insert or update of attachments on public.v2_budget_requests for each row execute function public.v2_fbr_attach_guard();

-- The shared audit trigger now swaps an attachments list for its count (all other behaviour is unchanged).
create or replace function public.v2_audit_trigger() returns trigger
language plpgsql security definer set search_path to '' as $function$
declare o jsonb; n jsonb; nm text;
begin
  o := case when tg_op in ('UPDATE','DELETE') then to_jsonb(old) - 'photo' - 'receipt_image' end;
  n := case when tg_op in ('INSERT','UPDATE') then to_jsonb(new) - 'photo' - 'receipt_image' end;
  if o is not null and jsonb_typeof(o -> 'attachments') = 'array' then o := (o - 'attachments') || jsonb_build_object('attachment_count', jsonb_array_length(o -> 'attachments')); end if;
  if n is not null and jsonb_typeof(n -> 'attachments') = 'array' then n := (n - 'attachments') || jsonb_build_object('attachment_count', jsonb_array_length(n -> 'attachments')); end if;
  select full_name into nm from public.v2_profiles where user_id = auth.uid();
  insert into public.v2_audit(actor, actor_name, action, table_name, row_id, old_row, new_row)
    values (auth.uid(), nm, tg_op, tg_table_name, coalesce(n->>'id', o->>'id', n->>'user_id', o->>'user_id'), o, n);
  return null;
end $function$;

-- UNDO (only if no request has attachments you want to keep):
-- drop trigger if exists v2_fbr_attach_guard on public.v2_budget_requests;
-- drop function if exists public.v2_fbr_attach_guard();
-- alter table public.v2_budget_requests drop column if exists attachment_count, drop column if exists attachments;
-- (and put the old v2_audit_trigger body back: it was the same without the two "attachments" lines)
