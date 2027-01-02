-- v131: the SAILS Treasurer can read the class (section) names.
-- APPLIED 2 Jan 2027 (owner approved v131). Rolled-back trial passed first (only the SAILS Treasurer changed, 0-1 to 13 sections; all other roles identical). Trial file: supabase/tests/treasurer_sees_class_names.sql.
-- Why: the money screens now show each class's own contribution ("Class Contribution · 1-Alpha") and the Treasurer opens collections for a chosen class.
-- Today the SAILS Treasurer cannot read the list of sections at all (only roles that see the whole organization can), so the name would be missing and the class picker empty.
-- This adds one reader: whoever may open collections (the SAILS Treasurer). Names and year levels only; no student, account or money data. Nobody else's view changes.
drop policy if exists units_read on public.v2_units;
create policy units_read on public.v2_units for select to authenticated
  using (public.v2_can('org.see_all') or id = public.v2__my_unit() or public.v2_can('collections.open'));
