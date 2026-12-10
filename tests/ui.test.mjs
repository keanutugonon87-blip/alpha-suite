import test from 'node:test';
import assert from 'node:assert/strict';
import { tag, statusTag, emptyState, TONES } from '../src/app/ui.js';

test('tag escapes the label and keeps only known tones', () => {
  assert.equal(tag('Approved', 'ok'), '<span class="tag ok">Approved</span>');
  assert.equal(tag('Draft'), '<span class="tag">Draft</span>');
  assert.equal(tag('<b>x</b>', 'bad'), '<span class="tag bad">&lt;b&gt;x&lt;/b&gt;</span>');
  assert.equal(tag('x', 'hot"><script>'), '<span class="tag">x</span>');
  assert.deepEqual(TONES, ['', 'ok', 'warn', 'bad']);
});

test('statusTag reads a screen table and survives unknown or odd keys', () => {
  const ST = { open: ['Waiting', 'warn'], done: ['Done', 'ok'] };
  assert.equal(statusTag(ST, 'open'), '<span class="tag warn">Waiting</span>');
  assert.equal(statusTag(ST, 'done', 'Active before approvals'), '<span class="tag ok">Active before approvals</span>');
  assert.equal(statusTag(ST, 'mystery'), '<span class="tag">mystery</span>');
  assert.equal(statusTag(ST, '__proto__'), '<span class="tag">__proto__</span>');
  assert.equal(statusTag(ST, 'constructor'), '<span class="tag">constructor</span>');
  assert.equal(statusTag(undefined, 'open'), '<span class="tag">open</span>');
  assert.equal(statusTag(ST, '<i>'), '<span class="tag">&lt;i&gt;</span>');
});

test('emptyState shows a title, an optional hint, and escapes both', () => {
  assert.equal(emptyState('No requests yet'), '<div class="empty"><b>No requests yet</b></div>');
  assert.equal(emptyState('No requests yet', 'They show here once sent.'), '<div class="empty"><b>No requests yet</b>They show here once sent.</div>');
  assert.equal(emptyState('<x>', '&'), '<div class="empty"><b>&lt;x&gt;</b>&amp;</div>');
});
