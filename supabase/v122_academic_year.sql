-- v122: academic-year setting for the header chip. APPLIED 29 Dec 2026 (owner: "approve v122 and push").
-- Owner answers 29 Dec 2026: the chip shows the year only (like "A.Y. 2026–2027"), set once by the SAILS President in Settings; hidden until it is set.
-- This adds one allowed key, academic_year, to v2_set_setting: only the SAILS President (settings.write), a school year like 2026-2027 or 2026–2027
-- where the second year follows the first, saved with an en dash; an empty value clears it. The change is written to the audit trail like require_login.
-- Every other setting is exactly as before. Staff already read v2_settings (policy set_read), so no new access is needed.
-- Undo: restore v2_set_setting from the definition before this file (it is the same text without the academic_year branch and without the audit change).

create or replace function public.v2_set_setting(p_key text, p_value text) returns void language plpgsql security definer set search_path = '' as $function$
declare v text := btrim(coalesce(p_value, ''));
begin
  if p_key = 'pay_note' then
    if not public.v2_can('settings.finance') then raise exception 'Only the SAILS Treasurer or the President can change this'; end if;
    if length(v) > 300 then raise exception 'Keep the payment note under 300 characters'; end if;
  elsif p_key = 'expense_second_approval' then
    if not public.v2_can('settings.finance') then raise exception 'Only the SAILS Treasurer or the President can change this'; end if;
    if v !~ '^\d{1,7}(\.\d{1,2})?$' then raise exception 'Enter an amount in pesos (0 turns the rule off)'; end if;
  elsif p_key = 'auto_nudge' then
    if not public.v2_can('settings.finance') then raise exception 'Only the SAILS Treasurer or the President can change this'; end if;
    if v not in ('on', 'off') then raise exception 'Use on or off'; end if;
  elsif p_key = 'require_login' then
    if not public.v2_can('settings.write') then raise exception 'Only the SAILS President can change this'; end if;
    if v not in ('on', 'off') then raise exception 'Use on or off'; end if;
  elsif p_key = 'duty_alerts' then
    if not public.v2_can('settings.duty') then raise exception 'Only a SAILS VP or the President can change this'; end if;
    if v not in ('on', 'off') then raise exception 'Use on or off'; end if;
  elsif p_key in ('duty_morning', 'duty_followup') then
    if not public.v2_can('settings.duty') then raise exception 'Only a SAILS VP or the President can change this'; end if;
    if v !~ '^([01]\d|2[0-3]):[0-5]\d$' then raise exception 'Use a time like 06:30 or 16:00'; end if;
  elsif p_key = 'public_names' then
    if not public.v2_can('settings.public_names') then raise exception 'Only the SAILS Secretary, PIO or the President can change this'; end if;
    if v not in ('full', 'initials') then raise exception 'Use full or initials'; end if;
  elsif p_key = 'academic_year' then
    if not public.v2_can('settings.write') then raise exception 'Only the SAILS President can change this'; end if;
    if v <> '' then
      if v !~ '^\d{4}\s*[-–]\s*\d{4}$' then raise exception 'Use a school year like 2026–2027'; end if;
      if substring(v from '\d{4}$')::int <> substring(v from '^\d{4}')::int + 1 then raise exception 'The second year must follow the first, like 2026–2027'; end if;
      v := substring(v from '^\d{4}') || '–' || substring(v from '\d{4}$');
    end if;
  else raise exception 'Unknown setting'; end if;
  insert into public.v2_settings(key, value) values (p_key, v) on conflict (key) do update set value = excluded.value;
  if p_key in ('require_login', 'academic_year') then
    insert into public.v2_audit(actor, actor_name, action, table_name, row_id, new_row)
      values (auth.uid(), (select full_name from public.v2_profiles where user_id = auth.uid()), 'SETTING', 'v2_settings', p_key, jsonb_build_object('value', v));
  end if;
end $function$;
