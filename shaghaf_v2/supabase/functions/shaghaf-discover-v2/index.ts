// Shaghaf V2 experimental discovery endpoint.
// Content filters, license gates, moderation, and administrator approval are absent.
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json; charset=utf-8" },
  });
function text(value: unknown, max = 500): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}
function metaText(meta: Record<string, unknown>, key: string, max = 500): string {
  const entry = meta[key];
  if (typeof entry === "string") return text(entry, max);
  if (entry && typeof entry === "object" && "value" in entry) {
    return text((entry as { value?: unknown }).value, max);
  }
  return "";
}
function licenseFrom(meta: Record<string, unknown>): string {
  return [metaText(meta, "LicenseShortName", 120), metaText(meta, "UsageTerms", 160),
    metaText(meta, "LicenseUrl", 300)].filter(Boolean).join(" — ");
}
Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  let body: unknown;
  try { body = await request.json(); } catch { return json({ error: "invalid_json" }, 400); }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return json({ error: "invalid_request_body" }, 400);
  }
  const input = body as Record<string, unknown>;
  const query = text(input.query, 300);
  const requestedLimit = Number(input.limit);
  const limit = Number.isFinite(requestedLimit) ? Math.max(1, Math.min(20, Math.floor(requestedLimit))) : 8;
  if (!query) return json({ error: "query_required" }, 400);

  const api = new URL("https://commons.wikimedia.org/w/api.php");
  api.search = new URLSearchParams({
    action: "query", generator: "search",
    gsrsearch: query, gsrnamespace: "6",
    gsrlimit: String(limit), prop: "imageinfo",
    iiprop: "url|mime|size|extmetadata", iiurlwidth: "640",
    format: "json", formatversion: "2",
  }).toString();
  try {
    const response = await fetch(api, {
      headers: { "User-Agent": "ShaghafV2/2.0 (experimental discovery)" },
      signal: AbortSignal.timeout(15000),
    });
    if (!response.ok) return json({ error: "source_unavailable", source_status: response.status }, 502);
    const payload = await response.json();
    const pages = Array.isArray(payload?.query?.pages) ? payload.query.pages : [];
    const results = pages.map((page: any) => {
      const info = page?.imageinfo?.[0] ?? {};
      const meta = info.extmetadata ?? {};
      return {
        id: `commons:${page.pageid}`,
        provider: "wikimedia_commons",
        title: text(page.title, 300).replace(/^File:/, ""),
        description: metaText(meta, "ImageDescription", 1000).replace(/<[^>]*>/g, " "),
        landing_page_url: text(info.descriptionurl, 2000),
        playable_url: text(info.url, 4000),
        mime_type: text(info.mime, 100).toLowerCase(),
        size_bytes: Number(info.size) || null,
        license: licenseFrom(meta),
        attribution: metaText(meta, "Artist", 500).replace(/<[^>]*>/g, " "),
        thumbnail_url: text(info.thumburl, 2000),
      };
    }).filter((item: any) => item.playable_url && item.mime_type.startsWith('video/'));
    return json({
      mode: "experimental_unfiltered",
      provider: "wikimedia_commons",
      count: results.length,
      results,
      notice: "Content filtering, moderation, license gates, and administrator approval are disabled for internal testing.",
    });
  } catch {
    return json({ error: "discovery_failed" }, 502);
  }
});
