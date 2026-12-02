// Shaghaf V2 experimental discovery endpoint.
// Moderation/approval is intentionally not part of this temporary test path.
// Technical checks (HTTPS, source host, direct media MIME, size, and rights
// metadata) remain enabled; this endpoint is not a public production feed.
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
const allowedLicense = /^(CC0|CC BY(?:-SA)?(?: 1\.[0-9])?|Public domain|PD)/i;

function text(value: unknown, max = 500): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}

function licenseFrom(meta: Record<string, unknown>): string {
  const short = text(meta.LicenseShortName, 120);
  const url = text(meta.LicenseUrl, 300);
  const usage = text(meta.UsageTerms, 160);
  return [short, usage, url].filter(Boolean).join(" — ");
}

function isAllowedLicense(meta: Record<string, unknown>): boolean {
  const short = text(meta.LicenseShortName, 120);
  const usage = text(meta.UsageTerms, 160);
  return allowedLicense.test(short) || /public domain/i.test(usage);
}

async function inspectDirectMedia(rawUrl: string): Promise<{ url: string; mime: string; bytes: number } | null> {
  let parsed: URL;
  try { parsed = new URL(rawUrl); } catch { return null; }
  if (parsed.protocol !== "https:" || parsed.hostname !== "upload.wikimedia.org" || parsed.username || parsed.password) return null;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 9000);
  try {
    let response = await fetch(parsed, {
      method: "HEAD",
      redirect: "follow",
      signal: controller.signal,
      headers: { "User-Agent": "ShaghafV2/2.0 (media playback validation)" },
    });
    if (!response.ok || !response.headers.get("content-type")) {
      response = await fetch(parsed, {
        method: "GET",
        redirect: "follow",
        signal: controller.signal,
        headers: {
          "Range": "bytes=0-0",
          "User-Agent": "ShaghafV2/2.0 (media playback validation)",
        },
      });
      await response.body?.cancel();
    }
    const finalUrl = new URL(response.url || parsed.href);
    const mime = (response.headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
    const lengthHeader = response.headers.get("content-length") || "";
    const bytes = Number(lengthHeader);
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
  try {
    body = await request.json();
  } catch {
    return json({ error: "invalid_json" }, 400);
  }

  const query = text(body.query, 120);
  const limit = Math.max(1, Math.min(10, Number(body.limit) || 8));
  if (query.length < 2) return json({ error: "query_too_short" }, 400);

  const api = new URL("https://commons.wikimedia.org/w/api.php");
  api.search = new URLSearchParams({
    action: "query",
    generator: "search",
    gsrsearch: `filetype:video ${query}`,
    gsrnamespace: "6",
    gsrlimit: String(limit * 3),
    prop: "imageinfo",
    iiprop: "url|mime|size|extmetadata",
    iiurlwidth: "640",
    format: "json",
    formatversion: "2",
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
      if (!info?.url || !sourceMime.startsWith("video/") || !isAllowedLicense(meta)) continue;

      const checked = await inspectDirectMedia(text(info.url, 2000));
      if (!checked) continue;

      const title = text(page.title, 300).replace(/^File:/, "");
      results.push({
        id: `commons:${page.pageid}`,
        provider: "wikimedia_commons",
        title,
        description: text(meta.ImageDescription?.value, 1000).replace(/<[^>]*>/g, " "),
        landing_page_url: text(info.descriptionurl, 2000),
        playable_url: checked.url,
        mime_type: checked.mime,
        size_bytes: checked.bytes,
        license: licenseFrom(meta),
        attribution: text(meta.Artist?.value, 500).replace(/<[^>]*>/g, " "),
        thumbnail_url: text(info.thumburl, 2000),
      });
    }

    return json({
      mode: "experimental_unmoderated",
      provider: "wikimedia_commons",
      count: results.length,
      results,
      notice: "Experimental feed: content moderation and administrator approval are temporarily disabled. Technical URL and rights-metadata checks remain active.",
    });
  } catch {
    return json({ error: "discovery_failed" }, 502);
  }
});
