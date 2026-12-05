import test from 'node:test';
import assert from 'node:assert/strict';
import { mdToHtml } from '../src/app/md.js';

test('markup in model output is escaped, never rendered', () => {
  const h = mdToHtml('<script>alert(1)</script> <img src=x onerror=alert(1)> [click](javascript:alert(1))');
  assert.ok(!h.includes('<script') && !h.includes('<img') && !h.includes('<a '));
  assert.match(h, /&lt;script&gt;/);
});
test('lists, bold and numbered steps', () => {
  assert.match(mdToHtml('- one\n- **two**'), /^<ul><li>one<\/li><li><b>two<\/b><\/li><\/ul>$/);
  assert.match(mdToHtml('1. a\n2. b'), /^<ol><li>a<\/li><li>b<\/li><\/ol>$/);
});
test('tables become real tables and pad short rows', () => {
  const h = mdToHtml('| Fund | Spent |\n|---|---|\n| General | 500 |\n| Events |');
  assert.match(h, /<th>Fund<\/th><th>Spent<\/th>/);
  assert.match(h, /<td>General<\/td><td>500<\/td>/);
  assert.match(h, /<td>Events<\/td><td><\/td>/);
});
test('paragraphs keep line breaks and quotes are escaped', () => {
  assert.equal(mdToHtml('a "b"\nc'), '<p>a &quot;b&quot;<br>c</p>');
});
