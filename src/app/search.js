/* Header search: type a screen name to jump there, or a student or officer name. Students and officers appear only if this person can already open those screens,
   and the database returns only the rows they may read. A student result opens Students with that name already typed in. */
import { sb, esc, modal } from './core.js';
import { cleanTerm, searchable, matchScreens, shapeStudents, shapeOfficers } from './searchlogic.js';
import { putHandoff } from './handoff.js';

let units = null;
const unitNames = async () => { if (units) return units; try { const r = await sb.from('v2_units').select('id,name'); units = Object.fromEntries((r.data || []).map(u => [u.id, u.name])); } catch { units = {}; } return units; };
const quiet = async p => { try { const r = await p; return r.error ? [] : r.data || []; } catch { return []; } };

export function openSearch({ tabs, go }) {
  const canStudents = tabs.some(t => t.id === 'students'), canOfficers = tabs.some(t => t.id === 'officers');
  let seq = 0, current = [];
  modal(`<style>.sr-sec{margin:12px 2px 4px;font-size:.78rem;letter-spacing:.06em;text-transform:uppercase;color:var(--muted,#667)}.sr-row{display:flex;gap:10px;align-items:center;width:100%;text-align:left;background:none;border:0;border-bottom:1px solid var(--line,#0001);padding:10px 12px;cursor:pointer;color:inherit;font:inherit}
      .sr-row:last-child{border-bottom:0}.sr-row:focus-visible,.sr-row.first{background:var(--tint,#0000000a)}.sr-row .sr-m{flex:1;min-width:0}.sr-row .sr-m b{display:block}.sr-row small{display:block;color:var(--muted,#667);overflow-wrap:anywhere}</style>
    <h3 style="margin:0 0 8px">🔍 Search</h3>
    <form id="sf" role="search"><label class="sr-only" for="sq" style="position:absolute;left:-9999px">Search</label><input id="sq" type="search" autocomplete="off" maxlength="60" placeholder="${canStudents ? 'A screen, a student or an officer' : 'A screen'}…"></form>
    <div id="sr" aria-live="polite"><p class="muted" style="margin:12px 2px">Type at least 2 letters. This finds screens${canStudents ? ', students' : ''}${canOfficers ? ' and officers' : ''} you are allowed to see.</p></div>
    <button type="button" class="btn ghost" id="sx" style="width:100%;margin-top:12px">Close</button>`, (m, close) => {
    const box = m.querySelector('#sr'), input = m.querySelector('#sq');
    const row = (kind, id, title, sub, i) => `<button type="button" class="sr-row${i === 0 ? ' first' : ''}" data-k="${kind}" data-id="${esc(id)}" data-t="${esc(title)}"><span class="sr-m"><b>${esc(title)}</b>${sub ? `<small>${esc(sub)}</small>` : ''}</span><span aria-hidden="true">›</span></button>`;
    const paint = (screens, studs, offs, term) => {
      let n = 0; const sec = (name, list, mk) => list.length ? `<div class="sr-sec">${name}</div><div class="card">${list.map(x => mk(x, n++)).join('')}</div>` : '';
      const html = sec('Screens', screens, (x, i) => row('screen', x.id, x.label, '', i)) + sec('Students', studs, (x, i) => row('student', x.id, x.name, x.sub, i)) + sec('Officers', offs, (x, i) => row('officer', x.id, x.name, x.sub, i));
      box.innerHTML = html || `<p class="muted" style="margin:12px 2px">Nothing found for “${esc(term)}”.</p>`;
      box.querySelectorAll('.sr-row').forEach(b => b.onclick = () => pick(b.dataset.k, b.dataset.id, b.dataset.t));
    };
    const pick = (kind, id, title) => { close(); if (kind === 'screen') go(id); else if (kind === 'student') { putHandoff('students', title); go('students'); } else go('officers'); };
    const run = async () => {
      const term = cleanTerm(input.value), my = ++seq;
      if (!searchable(term)) { box.innerHTML = '<p class="muted" style="margin:12px 2px">Type at least 2 letters.</p>'; return; }
      const screens = matchScreens(tabs, term);
      const [studs, offs] = await Promise.all([
        canStudents ? quiet(sb.from('v2_members').select('id,full_name,student_no,status,unit_id').or(`full_name.ilike.%${term}%,student_no.ilike.%${term}%`).order('full_name').limit(8)) : [],
        canOfficers ? quiet(sb.from('v2_officers').select('id,full_name,position').or(`full_name.ilike.%${term}%,position.ilike.%${term}%`).order('sort_order').limit(5)) : []]);
      if (my !== seq) return;   // a newer search is already on screen
      paint(screens, shapeStudents(studs, studs.length ? await unitNames() : {}), shapeOfficers(offs), term);
    };
    let timer = null; input.oninput = () => { clearTimeout(timer); timer = setTimeout(run, 250); };
    m.querySelector('#sf').onsubmit = e => { e.preventDefault(); clearTimeout(timer); const first = box.querySelector('.sr-row'); if (first) first.click(); else run(); };
    m.querySelector('#sx').onclick = close; input.focus();
  });
}
