import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pageHead } from '../src/app/pagehead.js';

test('shows a trail with the last item as the current page', () => {
  const h = pageHead({ trail: ['Admin', 'Student access'], title: 'Student access', desc: 'PINs and locked accounts.' });
  assert.match(h, /aria-label="Breadcrumb"/);
  assert.match(h, /<li>Admin<\/li>/);
  assert.match(h, /<li aria-current="page">Student access<\/li>/);
  assert.match(h, /<h2 class="ph-title">Student access<\/h2>/);
});
test('escapes every part', () => {
  const h = pageHead({ trail: ['<b>x</b>', 'a"b'], title: '<script>alert(1)</script>', desc: "<img src=x onerror=1>" });
  assert.ok(!/<script|<img|<b>/.test(h));
});
test('no trail for a single item and no empty description', () => {
  const h = pageHead({ trail: ['Only'], title: 'Only' });
  assert.ok(!h.includes('ph-crumbs') && !h.includes('ph-desc'));
});
