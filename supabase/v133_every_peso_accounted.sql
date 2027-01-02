-- v133: every peso is accounted. The approval line moves from PHP 500 to PHP 1.
-- APPLIED 2 Jan 2027 (owner: "It should be starting from 1 peso. Every peso should be accounted, and there should be no minimum").
-- The rule (v31 v2_disbursement_guard, v40 v2_entries_before) reads the setting expense_second_approval, so one value moves all of it:
--   * every manual expense of PHP 1 or more needs an approved budget request or an approval reference,
--   * every such expense needs a receipt photo (screen check),
--   * every such expense needs a second officer's approval (not the person who recorded it).
-- The SQL functions still fall back to 500 if this setting is ever deleted; the app now falls back to 1.
-- Undo (back to the old line): update public.v2_settings set value = '500' where key = 'expense_second_approval';   (0 switches the rule off)
insert into public.v2_settings(key, value) values ('expense_second_approval', '1') on conflict (key) do update set value = excluded.value;
