import test from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';
import { signOutClient } from '../src/app/signout.js';

const b = o => Buffer.from(JSON.stringify(o)).toString('base64url');
function setup(fetchImpl) {
  const store = new Map();
  const storage = { getItem: k => (store.has(k) ? store.get(k) : null), setItem: (k, v) => store.set(k, v), removeItem: k => store.delete(k) };
  const exp = Math.floor(Date.now() / 1000) + 3600;
  const jwt = `${b({ alg: 'HS256' })}.${b({ sub: 'u1', aud: 'authenticated', role: 'authenticated', exp, session_id: 's1' })}.sig`;
  store.set('alpha-auth', JSON.stringify({ access_token: jwt, refresh_token: 'r', token_type: 'bearer', expires_in: 3600, expires_at: exp, user: { id: 'u1', aud: 'authenticated' } }));
  const client = createClient('https://x.supabase.co', 'k', { auth: { persistSession: true, autoRefreshToken: false, storageKey: 'alpha-auth', storage }, global: { fetch: fetchImpl } });
  return { store, storage, client };
}

test('plain signOut leaves the phone signed in when the network call fails (the bug)', async () => {
  const { store, client } = setup(async () => { throw new TypeError('Failed to fetch'); });
  await client.auth.getSession();
  await client.auth.signOut();
  assert.equal(store.has('alpha-auth'), true);
});

test('signOutClient always clears the saved session, even when the server cannot be reached', async () => {
  const { store, storage, client } = setup(async () => { throw new TypeError('Failed to fetch'); });
  await client.auth.getSession();
  await signOutClient(client, storage);
  assert.equal(store.has('alpha-auth'), false);
});

test('signOutClient does not hang on a server that never answers', async () => {
  const { store, storage, client } = setup(() => new Promise(() => {}));
  await client.auth.getSession();
  const t0 = Date.now();
  await signOutClient(client, storage, 'alpha-auth', 150);
  assert.ok(Date.now() - t0 < 2000);
  assert.equal(store.has('alpha-auth'), false);
});

test('signOutClient still clears when the server answers normally', async () => {
  const { store, storage, client } = setup(async () => new Response(null, { status: 204 }));
  await client.auth.getSession();
  await signOutClient(client, storage);
  assert.equal(store.has('alpha-auth'), false);
});
