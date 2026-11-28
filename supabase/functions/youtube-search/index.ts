const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders, "Content-Type": "application/json" },
});
const clean = (value: unknown, max = 1200) =>
  typeof value === "string" ? value.replace(/<[^>]*>/g, " ").replace(/\\s+/g, " ").trim().slice(0, max) : "";

// Basic metadata screening is only a precaution; SafeSearch is not a guarantee
// that every returned video is suitable for every child.
const blockedTerms = [
  "porn", "xxx", "adult", "sexual", "erotic", "nude", "naked",
  "اباحي", "إباحي", "جنس", "جنسي", "عري", "تعري",
  "gore", "graphic violence", "beheading", "قتل", "دموي", "تعذيب",
];
const looksUnsuitable = (title: string, description: string) => {
  const text = (title + " " + description).toLocaleLowerCase();
  return blockedTerms.some((term) => text.includes(term));
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  // Supabase's Edge Function gateway validates the project's anon/publishable
  // caller key. No admin login is required for this temporary search test.
  if (!req.headers.get("Authorization") && !req.headers.get("apikey")) {
    return json({ error: "Missing Supabase request credentials." }, 401);
  }

  const apiKey = Deno.env.get("YOUTUBE_API_KEY");
  if (!apiKey) return json({ error: "YouTube API key is not configured on the server." }, 503);

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body." }, 400); }
  const q = clean(body.q, 100);
  const category = clean(body.category, 100) || "نتائج YouTube";
  const maxResults = Math.max(1, Math.min(Math.floor(Number(body.maxResults) || 5), 10));
  if (q.length < 2) return json({ error: "Search query is too short." }, 400);

  const searchUrl = new URL("https://www.googleapis.com/youtube/v3/search");
  searchUrl.search = new URLSearchParams({
    key: apiKey,
    part: "snippet",
    type: "video",
    q,
    maxResults: String(maxResults),
    safeSearch: "strict",
    videoEmbeddable: "true",
    relevanceLanguage: "ar",
    regionCode: "YE",
    order: "relevance",
  }).toString();

  try {
    const response = await fetch(searchUrl, { signal: AbortSignal.timeout(15000) });
    const payload = await response.json();
    if (!response.ok) {
      return json({
        error: "YouTube API request failed.",
        details: payload?.error?.message ?? "Unknown API error",
      }, response.status === 403 ? 503 : 502);
    }

    const items = Array.isArray(payload.items) ? payload.items : [];
    const videos = items.flatMap((item: any) => {
      const id = clean(item?.id?.videoId, 20);
      const snippet = item?.snippet ?? {};
      const title = clean(snippet.title, 180);
      const description = clean(snippet.description, 1200);
      if (!/^[A-Za-z0-9_-]{11}$/.test(id) || !title || looksUnsuitable(title, description)) return [];
      const videoUrl = `https://www.youtube.com/watch?v=${id}`;
      return [{
        videoId: id,
        title,
        description,
        category,
        thumbnail: `https://i.ytimg.com/vi/${id}/hqdefault.jpg`,
        channelTitle: clean(snippet.channelTitle, 160) || "YouTube",
        publishedAt: clean(snippet.publishedAt, 40),
        url: videoUrl,
        watchUrl: videoUrl,
        embedUrl: `https://www.youtube.com/embed/${id}`,
      }];
    });

    return json({
      success: true,
      count: videos.length,
      videos,
      source: "YouTube Data API",
      moderation: "Temporary direct-search test. Results are not saved or published to the shared Shaghaf database.",
      safety: "SafeSearch strict and basic title/description screening are enabled; they cannot guarantee that every video is child-appropriate. Adult supervision is recommended.",
    });
  } catch {
    return json({ error: "Unable to reach YouTube Data API." }, 502);
  }
});
