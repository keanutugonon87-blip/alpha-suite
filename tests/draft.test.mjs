import test from 'node:test';
import assert from 'node:assert/strict';
import { parseDraft } from '../src/app/draft.js';

const ok = 'Here is a draft for you to check.\nDRAFT_KIND: resolution\nDRAFT_TITLE: Approving the Foundation Day budget\nDRAFT_BODY:\nWHEREAS, the class needs a budget;\n\nRESOLVED, that the budget is approved.\nEND_DRAFT\nAdd the date before you save.';

test('a DRAFT block becomes a structured draft and leaves the chat text', () => {
  const r = parseDraft(ok);
  assert.equal(r.draft.kind, 'resolution');
  assert.equal(r.draft.title, 'Approving the Foundation Day budget');
  assert.match(r.draft.body, /^WHEREAS, the class needs a budget;\n\nRESOLVED/);
  assert.equal(r.text, 'Here is a draft for you to check.\n\nAdd the date before you save.');
});

test('only minutes, resolutions and letters can be drafted', () => {
  for (const k of ['post', 'finding', 'plan', 'letter_in', 'RESOLUTION', '']) {
    const r = parseDraft(ok.replace('resolution', k));
    assert.equal(r.draft, null, k);
  }
});

test('a thin or untitled block is not offered for saving', () => {
  assert.equal(parseDraft('DRAFT_KIND: minutes\nDRAFT_TITLE: x\nDRAFT_BODY:\nshort\nEND_DRAFT').draft, null);
  assert.equal(parseDraft('DRAFT_KIND: minutes\nDRAFT_BODY:\n' + 'a'.repeat(60)).draft, null);
});

test('ordinary answers pass through untouched', () => {
  const r = parseDraft('Open Reports to see it.');
  assert.deepEqual(r, { text: 'Open Reports to see it.', draft: null });
});

test('control characters are stripped and the length is capped', () => {
  const r = parseDraft('DRAFT_KIND: minutes\nDRAFT_TITLE: Meeting\u0007\nDRAFT_BODY:\n' + 'word '.repeat(1500) + '\nEND_DRAFT');
  assert.equal(r.draft.title, 'Meeting');
  assert.ok(r.draft.body.length <= 3000);
});
