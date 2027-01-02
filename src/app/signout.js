/* Sign out for real. supabase-js keeps the saved session on the phone when its call to the server fails (weak signal, server hiccup),
   and the app then reloads straight back into the same account. This asks the server to end this device's session (waiting at most
   waitMs), then always removes the saved session from the device itself. Other devices stay signed in. Pure, so it can be tested. */
export async function signOutClient(client, storage, key = 'alpha-auth', waitMs = 2500) {
  let timer;
  try { await Promise.race([client.auth.signOut({ scope: 'local' }), new Promise(r => { timer = setTimeout(r, waitMs); })]); } catch { /* cleared below */ }
  clearTimeout(timer);
  try { storage.removeItem(key); } catch { /* storage blocked */ }
}
