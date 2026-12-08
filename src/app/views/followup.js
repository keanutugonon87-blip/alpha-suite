import { sb, db, esc, fmtDate, fmtDateTime, toast, modal, todayISO, resizeImage, blobToDataUrl } from '../core.js';
import { NOTE_MAX, PHOTO_CHARS, canAssign, isOpen, dueState, dueText, checkFollowup, cleanNote, officers, photoLine, canAddPhoto, followupNotReady } from '../followup.js';

/* Follow-up on a violation: a note, up to 3 evidence photos, who must clear it and by when. Needs v100. */
export async function photoData(file) {
  let u = await blobToDataUrl(await resizeImage(file));
  if (u.length > PHOTO_CHARS - 5000) u = await blobToDataUrl(await resizeImage(file, 640, 0.5));
  if (u.length > PHOTO_CHARS) throw new Error('That photo is too large. Take it again or crop it.');
  return u;
}
export const savePhoto = (violation_id, photo) => db(sb.from('v2_violation_photos').insert({ violation_id, photo }));
export const needV100 = e => followupNotReady(e) ? 'Run the v100 SQL in Supabase first (supabase/v100_violation_followup.sql).' : (e?.message || 'Could not save');

const OFFICER_ROLES = ['mayor', 'vp_internal', 'vp_external', 'class_secretary', 'class_treasurer', 'marshall', 'sails', 'general_marshal', 'dept_marshal'];

/* v: the violation row (with note, assigned_to, assigned_name, due_on). who/what: names for the heading. canNote: may edit the note and add photos. */
export async function openFollowup(ctx, v, { who = '', what = '', canNote = false, after = () => {} } = {}) {
  const assign = canNote && canAssign(ctx.profile.role, ctx.profile.real) && isOpen(v), editNote = canNote && isOpen(v), today = todayISO();
  const [photos, people] = await Promise.all([
    sb.from('v2_violation_photos').select('id,photo,added_by_name,created_at').eq('violation_id', v.id).order('created_at').then(r => r.data || [], () => []),
    assign ? sb.from('v2_profiles').select('user_id,full_name,role').in('role', OFFICER_ROLES).order('full_name').then(r => officers(r.data), () => []) : [],
  ]);
  const state = dueState(v, today);
  modal(`<h3>Follow-up</h3><p class="muted" style="margin:0 0 8px">${esc(who)}${what ? ' · ' + esc(what) : ''}</p>
    ${v.assigned_name || v.due_on ? `<div class="card pad fu-now ${state}"><b>${v.assigned_name ? 'To clear it: ' + esc(v.assigned_name) : 'Nobody named yet'}</b>${v.due_on ? `<small style="display:block">${esc(dueText(v, today, fmtDate) || 'Due ' + fmtDate(v.due_on))}</small>` : ''}</div>` : ''}
    <form id="ff" novalidate>
      <label for="fn">Note: what was seen${editNote ? ` (up to ${NOTE_MAX} letters)` : ''}</label>
      ${editNote ? `<textarea id="fn" name="n" rows="3" maxlength="${NOTE_MAX}" placeholder="e.g. Hair touching the ears; told to have it cut.">${esc(v.note || '')}</textarea>` : `<p style="margin:2px 0 8px;white-space:pre-wrap">${v.note ? esc(v.note) : '<span class="muted">No note.</span>'}</p>`}
      ${assign ? `<div class="fu-grid"><div><label for="fa">Who must clear it</label><select id="fa" name="a"><option value="">Nobody named</option>${people.map(p => `<option value="${p.user_id}"${p.user_id === v.assigned_to ? ' selected' : ''}>${esc(p.full_name)}</option>`).join('')}</select></div>
        <div><label for="fd">Clear it by</label><input id="fd" name="d" type="date" min="${today}" value="${esc(v.due_on || '')}"></div></div>
        ${people.length ? '' : '<p class="muted" style="margin:4px 0">The officer list could not be loaded.</p>'}` : ''}
      <label>Photos (${photos.length} of 3)</label>
      <div class="fu-photos" id="fp">${photos.map(p => `<figure><img src="${p.photo}" alt="Evidence photo" loading="lazy"><figcaption>${esc(photoLine(p, fmtDateTime))}</figcaption></figure>`).join('') || '<p class="muted" style="margin:2px 0">No photos.</p>'}</div>
      ${canNote && canAddPhoto(photos.length) ? '<label class="fu-add"><span class="btn ghost sm">+ Add a photo</span><input id="fph" type="file" accept="image/*" class="sr-only"></label><small class="muted" style="display:block">A photo cannot be changed or removed after it is added.</small>' : ''}
      <div style="display:flex;gap:8px;margin-top:14px">${editNote || assign ? '<button class="btn gold" style="flex:1" id="sv">Save</button>' : ''}<button type="button" class="btn ghost" id="cx" style="${editNote || assign ? '' : 'flex:1'}">${editNote || assign ? 'Cancel' : 'Close'}</button></div><div class="err" id="er"></div></form>`,
    (m, close) => {
      const er = m.querySelector('#er'); m.querySelector('#cx').onclick = close;
      m.querySelector('#fp').addEventListener('click', e => { const f = e.target.closest('figure'); if (f) f.classList.toggle('big'); });
      m.querySelector('#fph')?.addEventListener('change', async e => {
        const file = e.target.files[0]; if (!file) return; er.textContent = '';
        try { await savePhoto(v.id, await photoData(file)); toast('Photo added'); close(); after(); openFollowup(ctx, v, { who, what, canNote, after }); }
        catch (x) { er.textContent = needV100(x); e.target.value = ''; }
      });
      m.querySelector('#ff').onsubmit = async e => {
        e.preventDefault(); const f = new FormData(e.target), patch = {};
        if (editNote) { const n = cleanNote(f.get('n')); if (n !== (v.note || '')) patch.note = n || null; }
        if (assign) { const a = f.get('a') || '', d = f.get('d') || ''; const bad = checkFollowup({ assigned_to: a, due_on: d }, today); if (bad) { er.textContent = bad; return; }
          if (a !== (v.assigned_to || '')) patch.assigned_to = a || null; if (d !== (v.due_on || '')) patch.due_on = d || null; if (!a) patch.due_on = null; }
        if (!Object.keys(patch).length) return close();
        m.querySelector('#sv').disabled = true;
        try { const rows = await db(sb.from('v2_violations').update({ ...patch, updated_at: new Date().toISOString() }).eq('id', v.id).select('id')); if (!rows || !rows.length) throw new Error('You cannot change this violation.'); toast('Saved'); close(); after(); }
        catch (x) { er.textContent = needV100(x); m.querySelector('#sv').disabled = false; }
      };
    });
}
