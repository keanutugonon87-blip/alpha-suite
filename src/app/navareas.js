/* Navigation areas for the full staff menu. Pure data and helpers, no DOM, so they can be tested.
   The Class Mayor and the VP Internal keep their own short menus (see staff.js); everyone else gets these areas.
   An area appears for a role only when that role can open at least two of its screens, so no role gains or loses a screen. */

export const AREAS = [
  ['members', 'Students and Members', ['students', 'access', 'reqlog']],
  ['governance', 'Governance', ['officers', 'roles', 'duties']],
  ['events', 'Events and Activities', ['calendar', 'attendance']],
  ['discipline', 'Discipline and Inspection', ['watch', 'marshal']],
  ['secretariat', 'Secretariat', ['docs', 'archives']],
  ['money', 'Finance', ['treasury', 'desk', 'balances', 'batches', 'treqs', 'statements', 'procurement', 'requests', 'fundreq', 'mayorfunds', 'pack']],
  ['comms', 'Communications', ['notices', 'tickets', 'helplog']],
  ['settings', 'Accounts and Settings', ['accounts', 'system']],
];

/* Icon for each area: the icon of its main screen. */
export const AREA_ICON = { members: 'students', governance: 'officers', events: 'calendar', discipline: 'watch', secretariat: 'docs', comms: 'notices', settings: 'system' };

/* The two hubs that older links and bookmarks used. They now open the first area that exists for the role. */
export const OLD_HUB = { class: ['members', 'events', 'discipline', 'governance', 'comms'], admin: ['secretariat', 'settings', 'governance', 'comms', 'members'] };

export function resolveOldHub(id, hubIds) {
  const want = Object.prototype.hasOwnProperty.call(OLD_HUB, id) ? OLD_HUB[id] : null;
  return want ? want.find(h => hubIds.includes(h)) || null : null;
}

/* Side menu headings (wide screens). A hub or screen not listed here lands in "More". */
export const GROUPS = [
  ['Workspace', ['home', 'pd-today', 'pd-approvals', 'pd-people', 'pd-more', 'inspection', 'directives', 'report', 'classup', 'vp', 'office', 'members', 'governance', 'events', 'discipline', 'class', 'marshal', 'watch', 'attendance', 'calendar', 'students', 'officers', 'ai']],
  ['Administration', ['money', 'secretariat', 'comms', 'records', 'tools', 'receipts', 'procurement', 'treasury', 'desk', 'balances', 'batches', 'treqs', 'statements', 'requests', 'fundreq', 'mayorfunds', 'pack', 'docs', 'archives', 'notices', 'tickets', 'helplog']],
  ['System', ['settings', 'admin', 'accounts', 'roles', 'system', 'access', 'reqlog', 'duties']],
];
