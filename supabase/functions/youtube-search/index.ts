// Public, bounded YouTube search proxy for Shaghaf.
// The API key is read only from Supabase Edge Function secrets.
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status,
  headers: { ...corsHeaders, "Content-Type": "application/json" },
});

const blockedTerms = [
  "porn", "xxx", "adult", "sex", "sexual", "nude", "naked", "sexy", "gore", "torture", "beheading",
  "اباحي", "اباحية", "جنسي", "جنس", "عري", "تعري", "اغراء", "ايحاءات", "ملابس داخلية",
  "مقاطع فاضحه", "صور فاضحه", "للكبار فقط", "دموي", "ذبح", "تعذيب", "احتيال", "نصب", "ربح مضمون",
];
const normalize = (value: string) => value.toLowerCase().normalize("NFKC")
  .replace(/[\u064B-\u065F\u0670]/g, "").replace(/[أإآ]/g, "ا")
  .replace(/ة/g, "ه").replace(/[ـ]/g, " ").replace(/\s+/g, " ").trim();
const looksUnsafe = (value: string) => {
  const text = normalize(value);
  return blockedTerms.some((term) => text.includes(normalize(term)));
};

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const apiKey = Deno.env.get("YOUTUBE_API_KEY");
    if (!apiKey) return json({ error: "YouTube search is not configured on Shaghaf server" }, 503);

    const body = await request.json().catch(() => ({}));
    const query = typeof body?.q === "string" ? body.q.trim().slice(0, 120) : "";
    if (query.length < 2 || looksUnsafe(query)) return json({ items: [] });
    const requested = Number(body?.maxResults ?? 15);
    const maxResults = Number.isFinite(requested) ? Math.max(1, Math.min(20, Math.floor(requested))) : 15;

    const url = new URL("https://www.googleapis.com/youtube/v3/search");
    url.search = new URLSearchParams({
      key: apiKey,
      part: "snippet",
      type: "video",
      q: query,
      maxResults: String(maxResults),
      safeSearch: "strict",
      videoEmbeddable: "true",
      relevanceLanguage: "ar",
      regionCode: "YE",
      order: "relevance",
    }).toString();

    const response = await fetch(url, { signal: AbortSignal.timeout(12000) });
    if (!response.ok) {
      const detail = (await response.text().catch(() => "")).slice(0, 200);
      const quotaExceeded = response.status === 429 ||
        (response.status === 403 && /quotaExceeded|quota exceeded/i.test(detail));
      if (quotaExceeded) {
        // YouTube quota resets at midnight Pacific Time. Tell the app when to retry,
        // so it can use free sources now and automatically return to YouTube later.
        const parts = new Intl.DateTimeFormat("en-US", {
          timeZone: "America/Los_Angeles",
          hour: "numeric",
          minute: "numeric",
          second: "numeric",
          hourCycle: "h23",
        }).formatToParts(new Date());
        const part = (type: string) => Number(parts.find((p) => p.type === type)?.value ?? 0);
        const elapsedSeconds = part("hour") * 3600 + part("minute") * 60 + part("second");
        const secondsUntilReset = 24 * 3600 - elapsedSeconds + 300;
        return json({
          items: [],
          source: "youtube",
          quotaExceeded: true,
          retryAt: Date.now() + secondsUntilReset * 1000,
        });
      }
      return json({ error: "YouTube search failed", status: response.status, detail }, 502);
    }
    const payload = await response.json();
    const items = (Array.isArray(payload?.items) ? payload.items : []).flatMap((item: any) => {
      const id = typeof item?.id?.videoId === "string" ? item.id.videoId : "";
      const title = typeof item?.snippet?.title === "string" ? item.snippet.title.replace(/<[^>]*>/g, " ").trim() : "";
      const description = typeof item?.snippet?.description === "string" ? item.snippet.description.replace(/<[^>]*>/g, " ").trim().slice(0, 700) : "";
      const thumbnail = item?.snippet?.thumbnails?.high?.url ?? item?.snippet?.thumbnails?.medium?.url ?? item?.snippet?.thumbnails?.default?.url ?? "";
      if (!id || !title || looksUnsafe(title + " " + description)) return [];
      return [{
        title,
        description,
        category: "مقترحات YouTube",
        thumbnail: typeof thumbnail === "string" && thumbnail.startsWith("https://") ? thumbnail : "",
        videoUrl: "https://www.youtube.com/watch?v=" + id,
      }];
    });

    return json({ items, source: "youtube", reviewedByShaghaf: false });
  } catch (_error) {
    return json({ error: "Unexpected YouTube search error" }, 500);
  }
});
