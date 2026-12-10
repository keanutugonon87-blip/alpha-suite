// RETIRED on 11 Dec 2026 at the owner's request. This was the first-generation Alpha Treasury QR function.
// Current QR cards are built and checked inside the database (v2_member_token, v2_resolve_token).
// The original source is kept in the repository at supabase/retired/qr-token/index.ts.
const CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

Deno.serve((req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  return new Response(JSON.stringify({ error: "retired", message: "This function was retired. Use the SAILS app." }), {
    status: 410,
    headers: { "Content-Type": "application/json", ...CORS },
  });
});
