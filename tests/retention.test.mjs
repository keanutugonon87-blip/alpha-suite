import test from 'node:test';
import assert from 'node:assert/strict';
import { PRINT_DOCS, CONFIRM_WORD, daysUntil, printedRecently, retentionBanner, approvalState, logLine, listRows } from '../src/app/retention.js';

const NOW = Date.parse('2026-12-31T00:00:00+08:00');

test('days until a date', () => {
  assert.equal(daysUntil('2027-01-10', '2026-12-31'), 10);
  assert.equal(daysUntil('2026-12-30', '2026-12-31'), -1);
  assert.ok(Number.isNaN(daysUntil('nope', '2026-12-31')));
});
test('printed copies count for 12 months', () => {
  assert.equal(printedRecently('2026-06-01T00:00:00Z', NOW), true);
  assert.equal(printedRecently('2025-06-01T00:00:00Z', NOW), false);
  assert.equal(printedRecently(null, NOW), false);
});
test('banner: nothing coming up shows nothing', () => {
  assert.equal(retentionBanner(null, NOW), null);
  assert.equal(retentionBanner({ due: [], upcoming: [], today: '2026-12-31' }, NOW), null);
});
test('banner: 6 months and 3 months', () => {
  const six = retentionBanner({ months: 24, today: '2026-12-31', due: [], upcoming: [{ review_on: '2027-05-01' }], last_printed: null }, NOW);
  assert.equal(six.stage, 6); assert.equal(six.level, 'warn'); assert.match(six.text, /Start printing/);
  const three = retentionBanner({ months: 24, today: '2026-12-31', due: [], upcoming: [{ review_on: '2027-02-15' }, { review_on: '2027-05-01' }], last_printed: '2026-12-01T00:00:00Z' }, NOW);
  assert.equal(three.stage, 3); assert.equal(three.level, 'bad'); assert.match(three.text, /2 former students reach/); assert.match(three.text, /Hard copies are logged/);
});
test('banner: past the review date', () => {
  const b = retentionBanner({ months: 24, today: '2026-12-31', due: [{ id: 1 }], upcoming: [], last_printed: null }, NOW);
  assert.equal(b.level, 'bad'); assert.match(b.text, /1 former student is past the 2-year/); assert.match(b.text, /Print the hard copies/);
});
test('approval needs printed copies, a student, a note and the typed word', () => {
  const ok = { selected: ['a'], typed: 'remove', note: 'Batch 1', printed: true };
  assert.equal(approvalState(ok).ok, true);
  assert.equal(approvalState({ ...ok, printed: false }).ok, false);
  assert.equal(approvalState({ ...ok, selected: [] }).ok, false);
  assert.equal(approvalState({ ...ok, note: ' a ' }).ok, false);
  assert.equal(approvalState({ ...ok, typed: 'yes' }).ok, false);
  assert.match(approvalState({ ...ok, typed: '' }).why, new RegExp(CONFIRM_WORD));
  assert.equal(approvalState().ok, false);
});
test('log lines', () => {
  assert.match(logLine({ kind: 'printed', by_name: 'Juan', documents: ['Financial statements'], note: 'AY done' }), /Juan logged printed copies: Financial statements \(AY done\)/);
  assert.match(logLine({ kind: 'anonymized', by_name: 'Juan', member_count: 1 }), /1 former student\b/);
  assert.match(logLine({ kind: 'anonymized', by_name: 'Juan', member_count: 3 }), /3 former students/);
  assert.match(logLine({ kind: 'reminder', stage: 3, member_count: 2 }), /3 months before/);
  assert.equal(logLine(null), '');
});
test('list rows put due students first', () => {
  const rows = listRows({ due: [{ name: 'A', review_on: '2026-01-01' }], upcoming: [{ name: 'B', review_on: '2027-03-01', class: '1-Alpha' }] });
  assert.deepEqual(rows.map(r => [r.name, r.status]), [['A', 'Due for review'], ['B', 'Coming up']]);
  assert.equal(rows[1].class, '1-Alpha');
  assert.deepEqual(listRows(null), []);
});
test('there are print choices', () => { assert.ok(PRINT_DOCS.length >= 4); assert.ok(PRINT_DOCS.includes('Financial statements')); });
