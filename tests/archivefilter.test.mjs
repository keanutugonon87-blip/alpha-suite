import test from 'node:test';
import assert from 'node:assert/strict';
import { docYear, years, owners, filterDocs, linkHost, formatLine, detailRows, historyLine, historyLines, historyNotReady } from '../src/app/archivefilter.js';

const D = (o = {}) => ({ id: Math.random().toString(36).slice(2), kind: 'minutes', title: 'Minutes of the General Assembly', ref_no: 'MIN-2026-001', on_date: '2026-11-28', body: 'We discussed the Foundation Week budget.', link: null, status: 'published', created_by_name: 'Sec Retary', created_at: '2026-11-29T01:00:00Z', updated_at: '2026-11-29T01:00:00Z', ...o });

test('years and owners are listed once, newest year first', () => {
  const l = [D({ on_date: '2025-03-01' }), D(), D({ on_date: '2026-01-02', created_by_name: 'Ana Cruz' }), D({ on_date: null, created_by_name: null })];
  assert.deepEqual(years(l), ['2026', '2025']);
  assert.deepEqual(owners(l), ['Ana Cruz', 'Sec Retary']);
  assert.equal(docYear({ on_date: 'garbage' }), '');
});

test('search needs every word, in title, reference, kind, owner or text', () => {
  const a = D(), b = D({ id: 'b', kind: 'resolution', title: 'Resolution on uniforms', ref_no: 'RES-2026-004', body: 'Approved the new polo.', created_by_name: 'Ana Cruz' });
  const l = [a, b];
  assert.deepEqual(filterDocs(l, { q: 'uniforms' }).map(x => x.id), ['b']);
  assert.deepEqual(filterDocs(l, { q: 'res-2026-004' }).map(x => x.id), ['b']);
  assert.deepEqual(filterDocs(l, { q: 'ana' }).map(x => x.id), ['b']);
  assert.deepEqual(filterDocs(l, { q: 'foundation budget' }).map(x => x.id), [a.id]);
  assert.deepEqual(filterDocs(l, { q: 'foundation uniforms' }), []);
  assert.deepEqual(filterDocs(l, { q: 'RESOLUTION' }).map(x => x.id), ['b']);   // the kind name counts
  assert.equal(filterDocs(l, { q: '   ' }).length, 2);
});

test('filter by kind, year and owner together', () => {
  const l = [D({ id: '1' }), D({ id: '2', kind: 'resolution' }), D({ id: '3', on_date: '2025-05-05' }), D({ id: '4', created_by_name: 'Ana Cruz' })];
  assert.deepEqual(filterDocs(l, { kind: 'resolution' }).map(x => x.id), ['2']);
  assert.deepEqual(filterDocs(l, { year: '2025' }).map(x => x.id), ['3']);
  assert.deepEqual(filterDocs(l, { owner: 'Ana Cruz' }).map(x => x.id), ['4']);
  assert.deepEqual(filterDocs(l, { kind: 'minutes', year: 2026, owner: 'Sec Retary' }).map(x => x.id), ['1']);
  assert.deepEqual(filterDocs([], { q: 'x' }), []);
});

test('a link shows only its site name', () => {
  assert.equal(linkHost('https://www.drive.google.com/file/d/abc?usp=sharing'), 'drive.google.com');
  assert.equal(linkHost('http://example.com'), '');
  assert.equal(linkHost('not a url'), '');
  assert.equal(formatLine(D()), 'Text (40 letters)');
  assert.equal(formatLine(D({ body: '', link: 'https://drive.google.com/x' })), 'Link to drive.google.com');
  assert.equal(formatLine(D({ link: 'https://docs.google.com/x' })), 'Text (40 letters) and Link to docs.google.com');
});

test('details list who added, reviewed and approved it', () => {
  const when = x => '@' + x.slice(0, 10);
  const pub = D({ vpi_name: 'Vee Pee', vpi_at: '2026-11-30T02:00:00Z', decided_by_name: 'Pres Ident', published_at: '2026-12-01T03:00:00Z', updated_at: '2026-12-01T03:00:00Z' });
  const rows = Object.fromEntries(detailRows(pub, when));
  assert.equal(rows['Reference'], 'MIN-2026-001');
  assert.equal(rows['Added by'], 'Sec Retary · @2026-11-29');
  assert.equal(rows['Reviewed by'], 'Vee Pee · @2026-11-30');
  assert.equal(rows['Approved by'], 'Pres Ident · @2026-12-01');
  assert.equal(rows['Last changed'], '@2026-12-01');
  const draft = Object.fromEntries(detailRows(D({ status: 'draft' }), when));
  assert.equal(draft['Reviewed by'], undefined); assert.equal(draft['Approved by'], undefined); assert.equal(draft['Last changed'], undefined);
  const ret = Object.fromEntries(detailRows(D({ status: 'returned', decided_by_name: 'Pres Ident', decided_at: '2026-12-02T00:00:00Z' }), when));
  assert.equal(ret['Returned by'], 'Pres Ident · @2026-12-02');
});

test('history sentences', () => {
  assert.equal(historyLine({ actor_name: 'Sec', action: 'INSERT' }), 'Sec created the document as a draft');
  assert.equal(historyLine({ actor_name: 'Sec', action: 'DELETE' }), 'Sec deleted the draft');
  assert.equal(historyLine({ actor_name: 'Sec', action: 'UPDATE', from_status: 'draft', to_status: 'review' }), 'Sec sent it to the VP Internal for review');
  assert.equal(historyLine({ actor_name: 'Vee', action: 'UPDATE', from_status: 'review', to_status: 'pending' }), 'Vee reviewed it and sent it to the President');
  assert.equal(historyLine({ actor_name: 'Pres', action: 'UPDATE', from_status: 'pending', to_status: 'published' }), 'Pres approved and published it');
  assert.equal(historyLine({ actor_name: 'Pres', action: 'UPDATE', from_status: 'pending', to_status: 'returned', note: 'Fix the date' }), 'Pres returned it: Fix the date');
  assert.equal(historyLine({ actor_name: 'Pres', action: 'UPDATE', from_status: 'published', to_status: 'returned', note: 'Wrong file' }), 'Pres took it down: Wrong file');
  assert.equal(historyLine({ actor_name: 'Sec', action: 'UPDATE', from_status: 'draft', to_status: 'draft', changed: ['title', 'body'] }), 'Sec edited the title, text');
  assert.equal(historyLine({ action: 'UPDATE', from_status: 'draft', to_status: 'draft', changed: [] }), 'Someone saved the document');
  assert.deepEqual(historyLines([{ at: 'x', actor_name: 'A', action: 'INSERT' }]), [{ at: 'x', text: 'A created the document as a draft' }]);
  assert.deepEqual(historyLines(null), []);
});

test('knows when the history function is missing', () => {
  assert.equal(historyNotReady({ message: 'Could not find the function public.v2_archive_history(p_id) in the schema cache' }), true);
  assert.equal(historyNotReady({ message: 'Not allowed' }), false);
  assert.equal(historyNotReady(null), false);
});
