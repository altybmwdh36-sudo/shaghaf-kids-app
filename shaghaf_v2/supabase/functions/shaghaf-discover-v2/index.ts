// Shaghaf V2 experimental discovery endpoint.
// Moderation and administrator approval are intentionally bypassed here.
// Transport, supported-format, and reuse-rights checks remain enabled.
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
const allowedMime = new Set(["video/mp4", "video/webm"]);
const maxBytes = 700 * 1024 * 1024;
const allowedLicense = /^(CC0(?: 1\.0)?|CC BY(?:-SA)?(?: [1-4]\.\d)?|Public domain|PD)/i;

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
  return [
    metaText(meta, "LicenseShortName", 120),
    metaText(meta, "UsageTerms", 160),
    metaText(meta, "LicenseUrl", 300),
  ].filter(Boolean).join(" — ");
}
function isAllowedLicense(meta: Record<string, unknown>): boolean {
  return allowedLicense.test(metaText(meta, "LicenseShortName", 120)) ||
    /public domain/i.test(metaText(meta, "UsageTerms", 160));
}
async function inspectDirectMedia(
  rawUrl: string,
  declaredBytes: number,
): Promise<{ url: string; mime: string; bytes: number } | null> {
  let parsed: URL;
  try { parsed = new URL(rawUrl); } catch { return null; }
  if (parsed.protocol !== "https:" || parsed.hostname !== "upload.wikimedia.org" ||
      parsed.username || parsed.password || declaredBytes <= 0 || declaredBytes > maxBytes) return null;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 9000);
  try {
    let response = await fetch(parsed, {
      method: "HEAD", redirect: "follow", signal: controller.signal,
      headers: { "User-Agent": "ShaghafV2/2.0 (media playback validation)" },
    });
    if (!response.ok || !response.headers.get("content-type")) {
      response = await fetch(parsed, {
        method: "GET", redirect: "follow", signal: controller.signal,
        headers: {
          "Range": "bytes=0-0",
          "User-Agent": "ShaghafV2/2.0 (media playback validation)",
        },
      });
      await response.body?.cancel();
    }
    const finalUrl = new URL(response.url || parsed.href);
    const mime = (response.headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
    const contentRange = response.headers.get("content-range") || "";
    const rangeMatch = contentRange.match(/\/(\d+)$/);
    const headerBytes = Number(response.headers.get("content-length"));
    const bytes = rangeMatch ? Number(rangeMatch[1]) :
      (Number.isFinite(headerBytes) && headerBytes > 1 ? headerBytes : declaredBytes);
    if (!response.ok || finalUrl.protocol !== "https:" ||
        finalUrl.hostname !== "upload.wikimedia.org" ||
        !allowedMime.has(mime) || !Number.isFinite(bytes) ||
        bytes <= 0 || bytes > maxBytes) return null;
    return { url: finalUrl.href, mime, bytes };
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  let body: Record<string, unknown>;
  try { body = await request.json(); } catch { return json({ error: "invalid_json" }, 400); }

  const query = text(body.query, 120);
  const requestedLimit = Number(body.limit);
  const limit = Number.isFinite(requestedLimit)
    ? Math.max(1, Math.min(10, Math.floor(requestedLimit))) : 8;
  if (query.length < 2) return json({ error: "query_too_short" }, 400);

  const api = new URL("https://commons.wikimedia.org/w/api.php");
  api.search = new URLSearchParams({
    action: "query", generator: "search",
    gsrsearch: `filetype:video ${query}`, gsrnamespace: "6",
    gsrlimit: String(limit * 3), prop: "imageinfo",
    iiprop: "url|mime|size|extmetadata", iiurlwidth: "640",
    format: "json", formatversion: "2",
  }).toString();

  try {
    const response = await fetch(api, {
      headers: { "User-Agent": "ShaghafV2/2.0 (educational video discovery)" },
      signal: AbortSignal.timeout(12000),
    });
    if (!response.ok) return json({ error: "source_unavailable", source_status: response.status }, 502);
    const payload = await response.json();
    const pages = Array.isArray(payload?.query?.pages) ? payload.query.pages : [];
    const results = [];

    for (const page of pages) {
      if (results.length >= limit) break;
      const info = page?.imageinfo?.[0];
      const meta = info?.extmetadata ?? {};
      const sourceMime = text(info?.mime, 80).toLowerCase();
      const declaredBytes = Number(info?.size);
      if (!info?.url || !sourceMime.startsWith("video/") ||
          !isAllowedLicense(meta) || !Number.isFinite(declaredBytes)) continue;
      const checked = await inspectDirectMedia(text(info.url, 2000), declaredBytes);
      if (!checked) continue;

      results.push({
        id: `commons:${page.pageid}`,
        provider: "wikimedia_commons",
        title: text(page.title, 300).replace(/^File:/, ""),
        description: metaText(meta, "ImageDescription", 1000).replace(/<[^>]*>/g, " "),
        landing_page_url: text(info.descriptionurl, 2000),
        playable_url: checked.url,
        mime_type: checked.mime,
        size_bytes: checked.bytes,
        license: licenseFrom(meta),
        attribution: metaText(meta, "Artist", 500).replace(/<[^>]*>/g, " "),
        thumbnail_url: text(info.thumburl, 2000),
      });
    }
    return json({
      mode: "experimental_unmoderated",
      provider: "wikimedia_commons",
      count: results.length,
      results,
      notice: "Moderation and administrator approval are temporarily disabled; technical and rights checks remain active.",
    });
  } catch {
    return json({ error: "discovery_failed" }, 502);
  }
});
