import { sb, esc } from '../core.js';

/* Which database updates (SQL files) are installed, checked from the app, so nobody has to guess what is missing. */
const MISS = /does not exist|schema cache|could not find|not found/i;
const table = (t, col = 'id') => async () => { const r = await sb.from(t).select(col).limit(0); return !(r.error && MISS.test(r.error.message || '')); };
const fn = (name, args) => async () => { const r = await sb.rpc(name, args); return !(r.error && (r.error.code === 'PGRST202' || /could not find the function/i.test(r.error.message || ''))); };
const mark = k => async () => { const r = await sb.rpc('v2_schema_marks'); return !r.error && !!(r.data && r.data[k]); };   // needs v59; until then these show as not installed
const ZERO = '00000000-0000-0000-0000-000000000000';
export const STEPS = [
  { v: 'v21', file: 'v21_events_attendance.sql', does: 'Attendance events and scanning', check: table('v2_events') },
  { v: 'v22', file: 'v22_attendance_report.sql', does: 'Attendance fines report, Secretary compile, PIO notice', check: table('v2_events', 'report_sent_at') },
  { v: 'v23', file: 'v23_promises_budgets.sql', does: 'Payment promises on the SAILS Treasurer’s desk', check: table('v2_promises') },
  { v: 'v24', file: 'v24_budget_requests.sql', does: 'Fund budget requests', check: table('v2_budget_requests') },
  { v: 'v25', file: 'v25_liquidation_audit.sql', does: 'Liquidation and audit reports', check: table('v2_liquidations') },
  { v: 'v26', file: 'v26_delete_requests.sql', does: 'Mayor can delete requests and reports', check: fn('v2_fbr_delete', { p_id: ZERO }) },
  { v: 'v27', file: 'v27_event_creators.sql', does: 'Mayor and Vice Mayor create events', check: null },
  { v: 'v28', file: 'v28_vice_presidents.sql', does: 'SAILS VP Internal and SAILS VP External desks', check: table('v2_vp_meetings') },
  { v: 'v29', file: 'v29_office_records.sql', does: 'Secretary, Auditor, PIO and Marshal desks', check: table('v2_office_records') },
  { v: 'v30', file: 'v30_document_flow.sql', does: 'Document approval, classification and posting to members', check: table('v2_office_records', 'flow') },
  { v: 'v32', file: 'v32_auditor_independence.sql', does: 'Auditor no longer approves spending', check: async () => null },
  { v: 'v33', file: 'v33_records_access.sql', does: 'Members request records from the SAILS Secretary (Archive tab)', check: table('v2_record_requests') },
  { v: 'v34', file: 'v34_pio_checks.sql', does: 'PIO posts need privacy, branding and communication checks before approval', check: null },
  { v: 'v44', file: 'v44_chain_of_command.sql', does: 'Chain of command for directives (VPs direct their line), directives to many officers, waiting alerts, decision history, routine meetings, Monday summary', check: fn('v2_directive_issue_many', { p_assignees: [], p_title: '', p_details: null, p_due: null, p_priority: 'normal', p_link: null }) },
  { v: 'v45', file: 'v45_marshal_line.sql', does: 'Marshal line: SAILS General Marshal and four SAILS Marshals with their own desk, blocks by section letter, incident reports, requests to Class Mayors', check: fn('v2_marshal_overview', {}) },
  { v: 'v46', file: 'v46_class_mayor_line.sql', does: 'Class Mayor line: separate SAILS President role, class officers get an inbox only, weekly report and requests up to the SAILS VP Internal', check: fn('v2_class_report_build', {}) },
  { v: 'v47', file: 'v47_president_referrals.sql', does: 'The President acknowledges, sends back or closes incident reports the SAILS General Marshal referred', check: fn('v2_incident_president', { p_id: '00000000-0000-0000-0000-000000000000', p_action: '', p_note: null }) },
  { v: 'v48', file: 'v48_line_of_authority_access.sql', does: 'SAILS-level access belongs to the SAILS President: a Class Mayor manages only his class officers and sees only his own section', check: fn('v2_president_overview', {}) },
  { v: 'v49', file: 'v49_president_supervision.sql', does: 'President supervision: deputy, escalation alerts, section warnings, scorecards, role log, calendar clashes, funds overview, monthly report', check: fn('v2_scorecard', { p_days: 28 }) },
  { v: 'v50', file: 'v50_president_tools.sql', does: 'President tools: memos with acknowledgment, council meeting hub, recurring directives, questions on approvals', check: fn('v2_memo_status', { p_id: '00000000-0000-0000-0000-000000000000' }) },
  { v: 'v51', file: 'v51_president_approves_accounts.sql', does: 'Account requests are reviewed and approved by the SAILS President only; a Class Mayor cannot see pending sign-ups', check: mark('v51') },
  { v: 'v52', file: 'v52_retire_vice_mayor_sails.sql', does: 'Retire the Vice Mayor and SAILS Officer roles so no one can be given them', check: mark('v52') },
  { v: 'v53', file: 'v53_president_removes_accounts.sql', does: 'Only the SAILS President manages accounts: approve, remove and change roles', check: mark('v53') },
  { v: 'v54', file: 'v54_class_mayor_receives_only.sql', does: 'A Class Mayor receives directives but no longer sends them', check: mark('v54') },
  { v: 'v55', file: 'v55_mayor_desk_receives.sql', does: 'Mayor Desk only receives the agenda, minutes and approved letters; the SAILS Secretary writes them', check: mark('v55') },
  { v: 'v56', file: 'v56_officers_keep_their_desks.sql', does: 'SAILS Secretary, Treasurer, PIO and Marshal keep their own desks and tools', check: mark('v56') },
  { v: 'v57', file: 'v57_marshal_watch.sql', does: 'SAILS Marshals get Watch and QR scan inspection for the students in their own block', check: mark('v57') },
  { v: 'v58', file: 'v58_inspection_open_close.sql', does: 'The SAILS General Marshal opens and closes inspection; the President and Class Mayors are notified', check: mark('v58') },
  { v: 'v59', file: 'v59_audit_privacy_receipts.sql', does: 'Audit trail, meeting privacy, who has received what, SAILS Marshal attendance, setup checks', check: mark('v59') },
  { v: 'v60', file: 'v60_close_public_access.sql', does: 'New functions are closed to visitors who are not signed in', check: mark('v60') },
  { v: 'v61', file: 'v61_class_treasurer_progress.sql', does: 'Class Treasurer role, Nameplate and Siglakas progress reports, the Class Mayor supervises collection only', check: mark('v61') },
  { v: 'v62', file: 'v62_two_key_collection_directives_photos.sql', does: 'SAILS Treasurer confirms collections, directives to the Class Treasurer and Class Marshal, progress figures from collection records, photos on progress reports', check: mark('v62') },
  { v: 'v63', file: 'v63_official_receipts_sails_treasurer.sql', does: 'Official receipts and supporting documents come only from the SAILS Treasurer', check: mark('v63') },
  { v: 'v67', file: 'v67_line_of_authority.sql', does: 'SAILS Line of Authority step 1: Class Secretary role, who directs whom, General Marshal, Auditor independent', check: mark('v67') },
  { v: 'v68', file: 'v68_class_secretary_seats.sql', does: 'Line of Authority step 2: the Class Secretary takes attendance; the seat list matches the chart', check: mark('v68') },
  { v: 'v69', file: 'v69_separate_by_class.sql', does: 'Line of Authority step 3a: every class keeps its own money, students, charges, events and violations; SAILS officers see all classes', check: mark('v69') },
  { v: 'v71', file: 'v71_procurement_updates.sql', does: 'The SAILS VP Internal sends the procurement updates (Siglakas shirt, Nameplate, other SAILS items); Class Mayors and SAILS officers read them', check: mark('v71') },
  { v: 'v72', file: 'v72_attendance_to_vp_external.sql', does: 'Attendance monitoring and event reports belong to the SAILS VP External; the SAILS Secretary keeps the records', check: mark('v72') },
  { v: 'v73', file: 'v73_categories_batches.sql', does: 'Treasury step 1: fixed collection categories, cash only, cash batches counted by the Class Treasurer, verified by the SAILS Treasurer and countersigned by the SAILS VP Internal', check: mark('v73') },
  { v: 'v74', file: 'v74_budget_close_statements.sql', does: 'Treasury step 2: budget against spending, a month cannot close with cash not deposited, monthly and yearly statements, and each student’s yearly statement', check: mark('v74') },
  { v: 'v75', file: 'v75_treasurer_requests.sql', does: 'A Class Treasurer asks the SAILS Treasurer for QR scanning (time-limited) or the section masterlist', check: mark('v75') },
  { v: 'v76', file: 'v76_qr_cards_officers.sql', does: 'Only the SAILS President, VP Internal, VP External, Secretary and Treasurer can make or print student QR cards', check: mark('v76') },
  { v: 'v77', file: 'v77_fund_transparency.sql', does: 'Fund transparency requests: the SAILS Treasurer answers, the SAILS Auditor verifies, then the student sees it; the Secretary and VP Internal sign as witnesses', check: mark('v77') },
  { v: 'v78', file: 'v78_chain_of_command.sql', does: 'Line of authority: only the SAILS President approves budgets and liquidations, school-wide settings and guest codes are the President\u2019s, and Class Mayors link only their own class officers', check: mark('v78') },
  { v: 'v79', file: 'v79_chain_of_command_2.sql', does: 'Line of authority, round two: system health and security pages belong to the SAILS President and VPs, only the President or VP Internal adds sections, the SAILS Secretary answers record requests, and PIN resets stay in the Class Mayor\u2019s own class', check: mark('v79') },
  { v: 'v80', file: 'v80_student_access.sql', does: 'Student onboarding: welcome and rules, QR card scan, then approval by the SAILS VP Internal and the President before a student can set a PIN. Adds the Student access and Request log tabs', check: mark('v80') },
  { v: 'v81', file: 'v81_watchdog_weekly.sql', does: 'The system check no longer reports the weekly summary and the Friday class-report nudge as late a day after they run', check: mark('v81') },
  { v: 'v83', file: 'v83_initiative_updates.sql', does: 'The VP Internal can post updates on any SAILS initiative or activity, not only purchases', check: mark('v83') },
  { v: 'v84', file: 'v84_funds_requests_to_treasurer.sql', does: 'A Class Mayor’s request for class funds goes to the SAILS Treasurer, who answers it; other reports still go to the VP Internal', check: mark('v84') },
  { v: 'v85', file: 'v85_roles_nudge_receipts.sql', does: 'QR cards only by the President, VP Internal, VP External and Secretary; Mayor-only tools also open to the President; alert when a student waits over 3 days for access; photos and amount released on funds requests', check: mark('v85') },
  { v: 'v87', file: 'v87_archive_review_appeals.sql', does: 'Archives: the VP Internal reviews before the President decides; a Class Secretary can appeal a published document', check: mark('v87') },
  { v: 'v89', file: 'v89_lock_down_public_access.sql', does: 'Visitors who are not signed in are locked out of every table and internal function, free-text length caps, and a SQL safety audit', check: async () => { if (!(await mark('v89')())) return false; const r = await sb.rpc('v2_sql_audit'); return r.error ? null : r.data?.ok === true; } },
  { v: 'v90', file: 'v90_help_desk_log.sql', does: 'Help Desk log: questions the AI could not answer and thumbs up/down, for the officers to improve the guide', check: fn('v2_help_log_summary', { p_days: 1 }) },
  { v: 'v91', file: 'v91_officer_alerts.sql', does: 'Officer alerts: send yourself a test notification and check this phone is registered', check: fn('v2_push_mine') },
  { v: 'v92', file: 'v92_records_to_google_docs.sql', does: 'Secretary minutes, resolutions and letters become Google Docs automatically', check: table('v2_office_records', 'gdoc_id') },
  { v: 'v93', file: 'v93_google_docs_as_editor.sql', does: 'Secretary types in Google Docs and the text comes back into the record by itself', check: table('v2_office_records', 'gdoc_modified') },
  { v: 'v86', file: 'v86_archives.sql', does: 'Archives tab: the SAILS Secretary writes minutes and other non-confidential documents, the SAILS President approves, and approved documents show to students in Records', check: mark('v86') },
  { v: 'v70', file: 'v70_periods_by_class.sql', does: 'Line of Authority step 3b: every class has its own period and month close; students see their own class only', check: mark('v70') },
  { v: 'v43', file: 'v43_line_of_authority.sql', does: 'The President decides on what the VPs and Secretary send up, and no longer works inside the VP desks', check: null },
  { v: 'v42', file: 'v42_coa.sql', does: 'Calendar of Activities: the SAILS Secretary drafts from council minutes, the SAILS President approves, students see a live calendar', check: table('v2_coa') },
  { v: 'v41', file: 'v41_trash.sql', does: 'Trash bin: removed requests and records can be restored for 7 days, then are deleted for good', check: table('v2_trash') },
  { v: 'v40', file: 'v40_unlink_voided.sql', does: 'Deleting a budget request no longer fails when it has a voided expense', check: null },
  { v: 'v39', file: 'v39_faq.sql', does: 'FAQ on the student screen, written by the SAILS Secretary', check: table('v2_faq') },
  { v: 'v38', file: 'v38_collections_no_approval.sql', does: 'Collections count at once, no approval (expenses keep theirs)', check: null },
  { v: 'v37', file: 'v37_units_seats.sql', does: 'Department blueprint, phase 1: SAILS and class sections as units, seat types and seat holders (adds only; nothing changes on screen)', check: table('v2_units') },
  { v: 'v36', file: 'v36_directives.sql', does: 'Directives: the Mayor assigns tasks to officers, with instant phone alerts', check: table('v2_directives') },
  { v: 'v35', file: 'v35_event_orders.sql', does: 'The Mayor orders each event and approves official announcements', check: table('v2_events', 'ordered_at') },
  { v: 'v31', file: 'v31_treasurer_controls.sql', does: 'Treasurer: approval needed to disburse, acknowledgments for funds received', check: table('v2_entries', 'approval_ref') },
];
export async function checkSetup() { return Promise.all(STEPS.map(async s => { let ok = null; if (s.check) { try { ok = await s.check(); } catch { ok = null; } } return { ...s, ok }; })); }

export function setupHtml(list) {
  const miss = list.filter(s => s.ok === false);
  return `<h3 class="sec">Database updates</h3>
    <div class="alertbar ${miss.length ? 'bad' : 'ok'}" style="margin-bottom:8px"><span>${miss.length ? `⚠️ ${miss.length} update${miss.length === 1 ? ' is' : 's are'} not installed yet. Run ${miss.map(s => '<b>' + s.v + '</b>').join(', ')} in the Supabase SQL Editor, in that order.` : '✅ Every update is installed.'}</span></div>
    <div class="card">${list.map(s => `<div class="row"><div class="m"><b>${s.v} · ${esc(s.does)}</b><small>${esc(s.file)}</small></div><span class="tag ${s.ok === true ? 'ok' : s.ok === false ? 'bad' : ''}">${s.ok === true ? 'Installed' : s.ok === false ? 'Not installed' : 'Can’t check'}</span></div>`).join('')}</div>`;
}
