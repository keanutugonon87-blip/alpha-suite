import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const src = readFileSync(new URL('../supabase/functions/sails-ai/index.ts', import.meta.url), 'utf8');
const MAP = JSON.parse(/const ROLE_MODES[^=]*=\s*(\{.*\});/.exec(src)[1]);
const MODES = ['executive', 'treasury', 'secretary', 'records', 'policy', 'study'];

test('every role only gets known modes', () => { for (const [r, m] of Object.entries(MAP)) for (const x of m) assert.ok(MODES.includes(x), `${r}:${x}`); });
test('the money and records modes stay with the roles that own them', () => {
  for (const [r, m] of Object.entries(MAP)) {
    if (m.includes('treasury')) assert.ok(['treasurer', 'sails_president'].includes(r), r);
    if (m.includes('records') || m.includes('secretary')) assert.ok(['secretary', 'mayor', 'sails_president'].includes(r), r);
  }
});
test('the gateway never writes, never uses the service role for user data, and checks the mode on the server', () => {
  assert.ok(!/\.(insert|update|upsert|delete)\(/.test(src), 'no table writes');
  assert.match(src, /if \(!allowed\.includes\(mode\)\) return json\(\{ error: 'mode' \}, 403\)/);
  assert.match(src, /createClient\(URL_BASE, ANON, \{ global: \{ headers: \{ Authorization: `Bearer \$\{jwt\}` \} \}/);   // records are read through the user's own session
  assert.ok(!/GEMINI_API_KEY|SERVICE_ROLE/.test(readFileSync(new URL('../src/app/views/ai.js', import.meta.url), 'utf8')), 'no secrets in the client view');
});
