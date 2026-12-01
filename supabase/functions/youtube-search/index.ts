// YouTube Data API search is intentionally paused for Shaghaf.
// This endpoint must never spend the project's daily YouTube quota while
// the app uses free public-source discovery.
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 410) => new Response(JSON.stringify(body), {
  status,
  headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "no-store" },
});
Deno.serve((request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  return json({
    error: "YouTube Data API search is paused. Shaghaf currently uses free public video sources.",
    code: "YOUTUBE_API_PAUSED",
    items: [],
  }, 410);
});
