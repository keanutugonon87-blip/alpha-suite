/* Archive search, details and history wording (no screen code, so it can be tested).
   A document row looks like the ones in v2_archive: kind, title, ref_no, on_date, body, link, status, created_by_name, created_at, updated_at, vpi_name, vpi_at, decided_by_name, decided_at, published_at. */
export const KIND_LABEL = { minutes: 'Minutes', resolution: 'Resolution', cbl: 'CBL and amendments', membership: 'Membership records', election: 'Election documents', plan: 'Annual plan', accomplishment: 'Accomplishment report', financial: 'Financial report', inventory: 'Inventory and turnover', other: 'Other' };
export const STATUS_LABEL = { draft: 'Draft', returned: 'Returned', review: 'Waiting for the VP Internal', pending: 'Waiting for the President', published: 'Published' };

export const docYear = d => { const y = String(d?.on_date || '').slice(0, 4); return /^\d{4}$/.test(y) ? y : ''; };
export const years = list => [...new Set(list.map(docYear).filter(Boolean))].sort().reverse();
export const owners = list => [...new Set(list.map(d => d.created_by_name).filter(Boolean))].sort((a, b) => a.localeCompare(b));

/* Every word typed must appear somewhere in the title, reference number, kind, owner or text. */
export function filterDocs(list, { q = '', kind = 'all', year = 'all', owner = 'all' } = {}) {
  const words = String(q || '').trim().toLowerCase().split(/\s+/).filter(Boolean);
  return list.filter(d => {
    if (kind !== 'all' && d.kind !== kind) return false;
    if (year !== 'all' && docYear(d) !== String(year)) return false;
    if (owner !== 'all' && (d.created_by_name || '') !== owner) return false;
    if (!words.length) return true;
    const hay = [d.title, d.ref_no, KIND_LABEL[d.kind], d.created_by_name, d.body].map(x => String(x || '').toLowerCase()).join(' \n ');
    return words.every(w => hay.includes(w));
  });
}

/* A link shows only its site name, never the whole address. */
export const linkHost = url => { try { const u = new URL(url); return u.protocol === 'https:' ? u.hostname.replace(/^www\./, '') : ''; } catch { return ''; } };

export function formatLine(d) {
  const text = String(d.body || '').trim().length, host = linkHost(d.link);
  const parts = [];
  if (text) parts.push(`Text (${text.toLocaleString('en-PH')} letters)`);
  if (d.link) parts.push(host ? `Link to ${host}` : 'Link');
  return parts.join(' and ') || '—';
}

const same = (a, b) => !!a && !!b && Math.abs(Date.parse(a) - Date.parse(b)) < 60000;
/* The "Details" panel: who added it, who reviewed and approved it, and when. `when` formats a timestamp. */
export function detailRows(d, when = x => x, day = x => x) {
  const rows = [];
  rows.push(['Reference', d.ref_no || '—']);
  rows.push(['Kind', KIND_LABEL[d.kind] || d.kind || '—']);
  rows.push(['Date of the document', d.on_date ? day(d.on_date) : '—']);
  rows.push(['Format', formatLine(d)]);
  rows.push(['Status', STATUS_LABEL[d.status] || d.status || '—']);
  rows.push(['Added by', `${d.created_by_name || 'SAILS Secretary'}${d.created_at ? ' · ' + when(d.created_at) : ''}`]);
  if (d.updated_at && !same(d.updated_at, d.created_at)) rows.push(['Last changed', when(d.updated_at)]);
  if (d.vpi_at) rows.push(['Reviewed by', `${d.vpi_name || 'SAILS VP Internal'} · ${when(d.vpi_at)}`]);
  if (d.status === 'published' && d.published_at) rows.push(['Approved by', `${d.decided_by_name || 'SAILS President'} · ${when(d.published_at)}`]);
  else if (d.status === 'returned' && d.decided_at) rows.push(['Returned by', `${d.decided_by_name || 'an officer'} · ${when(d.decided_at)}`]);
  return rows;
}

/* History: the database sends one entry per change {at, actor_name, action, from_status, to_status, changed, note}.
   This turns each into one plain sentence. */
const FIELD = { title: 'title', kind: 'kind', on_date: 'date', body: 'text', link: 'link', ref_no: 'reference number' };
export function historyLine(e) {
  const who = e.actor_name || 'Someone';
  if (e.action === 'INSERT') return `${who} created the document as a draft`;
  if (e.action === 'DELETE') return `${who} deleted the draft`;
  const a = e.from_status, b = e.to_status;
  if (a !== b) {
    if (b === 'review') return `${who} sent it to the VP Internal for review`;
    if (b === 'pending') return `${who} reviewed it and sent it to the President`;
    if (b === 'published') return `${who} approved and published it`;
    if (b === 'returned') return a === 'published' ? `${who} took it down${e.note ? ': ' + e.note : ''}` : `${who} returned it${e.note ? ': ' + e.note : ''}`;
    if (b === 'draft') return `${who} moved it back to draft`;
    return `${who} changed the status to ${STATUS_LABEL[b] || b}`;
  }
  const f = (e.changed || []).map(k => FIELD[k]).filter(Boolean);
  return f.length ? `${who} edited the ${f.join(', ')}` : `${who} saved the document`;
}
export const historyLines = events => (events || []).map(e => ({ at: e.at, text: historyLine(e) }));

/* The history function is missing until v99 is run. */
export const historyNotReady = e => /v2_archive_history|schema cache|could not find the function/i.test(e?.message || '');
