/* Account review helpers (no screen code, so they can be tested).
   Used by Accounts: role history for one person, a "who holds which role" overview, and the typed confirmation before an account is erased. */

/* A role change line, newest first, for one account. `label` turns a role code into words. */
export function roleHistory(log, userId, label = x => x) {
  return (log || []).filter(r => r.user_id === userId).slice().sort((a, b) => String(b.at).localeCompare(String(a.at)))
    .map(r => ({ at: r.at, text: r.old_role === 'pending' ? `${r.by_name || 'Someone'} approved the account as ${label(r.new_role)}` : `${r.by_name || 'Someone'} changed the role from ${label(r.old_role)} to ${label(r.new_role)}` }));
}

/* Roles in the order given, each with the people who hold it. Roles nobody holds are kept, so a review can see them. */
export function rolesOverview(people, roles, label = x => x, info = {}) {
  const by = {}; for (const p of people || []) (by[p.role] ||= []).push(p.full_name || p.email || '?');
  return roles.map(r => ({ role: r, label: label(r), info: info[r] || '', holders: (by[r] || []).slice().sort((a, b) => a.localeCompare(b)), count: (by[r] || []).length }));
}

/* Erasing an account needs the person's full name typed back, ignoring case and extra spaces. */
const norm = s => String(s || '').replace(/\s+/g, ' ').trim().toLowerCase();
export const eraseConfirmed = (typed, person) => !!norm(person?.full_name) && norm(typed) === norm(person.full_name);

/* Recent changes to settings, from the audit trail: only the setting's name and who changed it, never its value. */
export function settingChanges(audit, key = r => r) {
  return (audit || []).filter(a => a.table_name === 'v2_settings').map(a => { const row = a.new_row || a.old_row || {}; return { at: a.at, by: a.actor_name || 'the database', key: key(row.key || 'a setting'), action: a.action }; });
}
const SETTING = { pay_note: 'Payment note', require_login: 'Require sign-in', auto_nudge: 'Automatic reminders', expense_second_approval: 'Second approval amount' };
export const settingLabel = k => SETTING[k] || String(k || 'a setting').replace(/_/g, ' ');

/* Sign-in text for one account (President only). `rec` is { last_sign_in_at, last_active_at } from v2_account_signins, or undefined when the database does not have it yet.
   "Last active" can be newer than "last signed in" because phones stay signed in for weeks. An account quiet for 60 days or more is flagged. */
const rel = (t, now) => { const s = (now - Date.parse(t)) / 1000; if (!Number.isFinite(s)) return ''; if (s < 90) return 'just now'; if (s < 3600) return Math.round(s / 60) + ' min ago'; if (s < 86400) return Math.round(s / 3600) + ' h ago'; const d = Math.round(s / 86400); return d < 60 ? d + (d === 1 ? ' day ago' : ' days ago') : Math.round(d / 30) + ' months ago'; };
export function signinInfo(rec, now = Date.now()) {
  if (!rec) return null;
  const si = rec.last_sign_in_at || null, act = rec.last_active_at || si;
  if (!si && !act) return { text: 'Never signed in', quiet: false, never: true };
  const quiet = (now - Date.parse(act)) / 86400000 >= 60;
  const sameDay = si && act && Math.abs(Date.parse(act) - Date.parse(si)) < 86400000;
  return { text: `Last active ${rel(act, now)}${si && !sameDay ? ` · last sign-in ${rel(si, now)}` : ''}`, quiet, never: false };
}

/* Suspended accounts: the line shown under the name, and who may be suspended from the screen (the database enforces the same rules). */
export const suspendedLine = (p, fmt = x => x) => p && p.suspended_at ? `Suspended ${fmt(p.suspended_at)}${p.suspended_by_name ? ' by ' + p.suspended_by_name : ''}${p.suspend_note ? ': ' + p.suspend_note : ''}` : '';
export const canSuspend = (p, selfId) => !!p && p.user_id !== selfId && !['pending', 'sails_president'].includes(p.role) && !p.suspended_at;
