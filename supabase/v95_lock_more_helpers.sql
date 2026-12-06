-- APPLIED live 6 Dec 2026.
-- v95: take the remaining internal v2__ helpers away from signed-in users.
-- Why: these SECURITY DEFINER helpers were callable by any signed-in account through the API.
-- Several of them act as the owner (send notices, make directives, link accounts, read settings).
-- Nothing in the app calls them directly: the website only calls the public v2_* functions, the
-- student-auth edge function uses the service role, and the database functions that use them run as the owner.
--
-- NOT touched on purpose (row-level security policies call them as the signed-in user, so they must stay executable):
--   v2__unit_ok, v2__marshal_sees, v2__my_unit, v2__memo_for
-- Trigger functions and pure helper functions are also left alone (v2__fill_unit, v2__entry_cat, v2__entry_batch_guard,
--   v2__caphoto_fill, v2__receipt_name, v2__violation_event_guard, v2__audit_guard, v2__norm_id, v2__duty_applies, v2__directive_may).
--
-- UNDO: run the GRANT block at the bottom of this file.

revoke execute on function public.v2__access_json(uuid) from public, anon, authenticated;
revoke execute on function public.v2__access_nudge() from public, anon, authenticated;
revoke execute on function public.v2__account_for(uuid) from public, anon, authenticated;
revoke execute on function public.v2__act_unit(uuid) from public, anon, authenticated;
revoke execute on function public.v2__alpha_unit() from public, anon, authenticated;
revoke execute on function public.v2__approved(uuid) from public, anon, authenticated;
revoke execute on function public.v2__balance_at(text, uuid) from public, anon, authenticated;
revoke execute on function public.v2__coa_push(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.v2__deputy_now() from public, anon, authenticated;
revoke execute on function public.v2__directive_make(uuid, text, text, date, text, text, uuid) from public, anon, authenticated;
revoke execute on function public.v2__directive_make_for(uuid, uuid, text, text, date, text, uuid) from public, anon, authenticated;
revoke execute on function public.v2__directive_push(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.v2__doc(uuid) from public, anon, authenticated;
revoke execute on function public.v2__duty_notify(text) from public, anon, authenticated;
revoke execute on function public.v2__duty_rows(uuid, text, date) from public, anon, authenticated;
revoke execute on function public.v2__global_view() from public, anon, authenticated;
revoke execute on function public.v2__guest_check(text) from public, anon, authenticated;
revoke execute on function public.v2__guest_set_user(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.v2__inspection_notify(text, text) from public, anon, authenticated;
revoke execute on function public.v2__late_items() from public, anon, authenticated;
revoke execute on function public.v2__link_account(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.v2__member_raw(text) from public, anon, authenticated;
revoke execute on function public.v2__my_member() from public, anon, authenticated;
revoke execute on function public.v2__orig_leaderboard() from public, anon, authenticated;
revoke execute on function public.v2__orig_public_announcements() from public, anon, authenticated;
revoke execute on function public.v2__orig_public_officers() from public, anon, authenticated;
revoke execute on function public.v2__orig_public_pay_note() from public, anon, authenticated;
revoke execute on function public.v2__orig_public_progress() from public, anon, authenticated;
revoke execute on function public.v2__orig_public_standing() from public, anon, authenticated;
revoke execute on function public.v2__orig_public_treasury() from public, anon, authenticated;
revoke execute on function public.v2__orig_public_violations() from public, anon, authenticated;
revoke execute on function public.v2__orig_submit_score(text, integer) from public, anon, authenticated;
revoke execute on function public.v2__president_ids() from public, anon, authenticated;
revoke execute on function public.v2__problems() from public, anon, authenticated;
revoke execute on function public.v2__req_member(text) from public, anon, authenticated;
revoke execute on function public.v2__require_login() from public, anon, authenticated;
revoke execute on function public.v2__setting(text) from public, anon, authenticated;
revoke execute on function public.v2__template_run(uuid) from public, anon, authenticated;
revoke execute on function public.v2__touch_login(uuid) from public, anon, authenticated;
revoke execute on function public.v2__viewer() from public, anon, authenticated;
revoke execute on function public.v2__viewer_unit() from public, anon, authenticated;
revoke execute on function public.v2__who() from public, anon, authenticated;

-- UNDO (run only if something breaks; each line gives back what authenticated had):
-- grant execute on function public.v2__access_json(uuid), public.v2__access_nudge(), public.v2__account_for(uuid),
--   public.v2__act_unit(uuid), public.v2__alpha_unit(), public.v2__approved(uuid), public.v2__balance_at(text, uuid),
--   public.v2__coa_push(uuid, text, text), public.v2__deputy_now(),
--   public.v2__directive_make(uuid, text, text, date, text, text, uuid),
--   public.v2__directive_make_for(uuid, uuid, text, text, date, text, uuid), public.v2__directive_push(uuid, text, text),
--   public.v2__doc(uuid), public.v2__duty_notify(text), public.v2__duty_rows(uuid, text, date), public.v2__global_view(),
--   public.v2__guest_check(text), public.v2__guest_set_user(uuid, uuid), public.v2__inspection_notify(text, text),
--   public.v2__late_items(), public.v2__link_account(uuid, uuid), public.v2__member_raw(text), public.v2__my_member(),
--   public.v2__orig_leaderboard(), public.v2__orig_public_announcements(), public.v2__orig_public_officers(),
--   public.v2__orig_public_pay_note(), public.v2__orig_public_progress(), public.v2__orig_public_standing(),
--   public.v2__orig_public_treasury(), public.v2__orig_public_violations(), public.v2__orig_submit_score(text, integer),
--   public.v2__president_ids(), public.v2__problems(), public.v2__req_member(text), public.v2__require_login(),
--   public.v2__setting(text), public.v2__template_run(uuid), public.v2__touch_login(uuid), public.v2__viewer(),
--   public.v2__viewer_unit(), public.v2__who() to authenticated;
