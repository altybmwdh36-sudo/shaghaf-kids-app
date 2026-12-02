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
const allowedMime = new Set(["video/webm"]);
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
    // Require an actual byte-range response. This is a stronger playback
    // signal than trusting the source's MIME metadata or a successful HEAD.
    const response = await fetch(parsed, {
      method: "GET",
      redirect: "follow",
      signal: controller.signal,
      headers: {
        "Range": "bytes=0-0",
        "User-Agent": "ShaghafV2/2.0 (media playback validation)",
      },
    });
    const finalUrl = new URL(response.url || parsed.href);
    const mime = (response.headers.get("content-type") || "")
      .split(";")[0].trim().toLowerCase();
    const contentRange = response.headers.get("content-range") || "";
    const rangeMatch = contentRange.match(/^bytes 0-0\/(\d+)$/i);
    const actualBytes = rangeMatch ? Number(rangeMatch[1]) : 0;
    await response.body?.cancel();

    if (response.status !== 206 ||
        finalUrl.protocol !== "https:" ||
        finalUrl.hostname !== "upload.wikimedia.org" ||
        !allowedMime.has(mime) ||
        !Number.isFinite(actualBytes) ||
        actualBytes <= 0 || actualBytes > maxBytes ||
        actualBytes !== declaredBytes) return null;

    return { url: finalUrl.href, mime, bytes: actualBytes };
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const contentLength = Number(request.headers.get("content-length") || "0");
  if (contentLength > 4096) return json({ error: "request_too_large" }, 413);
  let body: unknown;
  try { body = await request.json(); } catch { return json({ error: "invalid_json" }, 400); }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return json({ error: "invalid_request_body" }, 400);
  }
  const input = body as Record<string, unknown>;
  const query = text(input.query, 120);
  const requestedLimit = Number(input.limit);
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
    const candidates = pages.slice(0, Math.min(limit * 2, 20));
    const checkedItems: Array<Record<string, unknown> | null> = [];
    // Keep provider traffic bounded: four direct-file probes at a time.
    for (let offset = 0; offset < candidates.length; offset += 4) {
      const batch = candidates.slice(offset, offset + 4);
      const checkedBatch = await Promise.all(batch.map(async (page: any) => {
        const info = page?.imageinfo?.[0];
        const meta = info?.extmetadata ?? {};
        const sourceMime = text(info?.mime, 80).toLowerCase();
        const declaredBytes = Number(info?.size);
        if (!info?.url || sourceMime !== "video/webm" ||
            !isAllowedLicense(meta) || !Number.isFinite(declaredBytes)) return null;
        const checked = await inspectDirectMedia(text(info.url, 2000), declaredBytes);
        if (!checked) return null;
        return {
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
        };
      }));
      checkedItems.push(...checkedBatch);
      if (checkedItems.filter((item) => item !== null).length >= limit) break;
    }
    const results = checkedItems.filter((item) => item !== null).slice(0, limit);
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
