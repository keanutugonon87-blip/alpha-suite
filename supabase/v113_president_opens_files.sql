-- v113: the SAILS President can open document files and backup files (and read the backup log).
-- APPLIED 25 Dec 2026 (owner: "let the SAILS President open the document files and backup files", then "Approve V113").
-- Two role rows, no policy or function change: the storage rules from v112 already read records.read_files (documents) and backup.view (backups, and the backup log).
-- Only the real SAILS President gets them; a deputy acting for her does not (the 'president' pseudo-role is not given these two).
-- The rolled-back test was started but the connector prompt went unanswered (120 s), so it did not complete. The owner approved anyway. Checked live after applying,
-- inside a rolled-back read: President sees 12 backup files and 11 backup log rows (same as both VPs); Class Mayor, Auditor, PIO, Secretary, Treasurer see 0.
-- No document files exist in storage yet, so the document side could not be shown with data (same capability, same rule as the Secretary and VPs).
insert into public.v2_role_capabilities(role, capability) values
  ('sails_president', 'records.read_files'), ('sails_president', 'backup.view');
-- Undo: delete from public.v2_role_capabilities where role = 'sails_president' and capability in ('records.read_files', 'backup.view');
