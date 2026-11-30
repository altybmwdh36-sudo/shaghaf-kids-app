import { createClient } from "npm:@supabase/supabase-js@2";
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders, "Content-Type": "application/json" },
});
const clean = (value: unknown, max = 1200) =>
  typeof value === "string" ? value.replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim().slice(0, max) : "";

const blockedTerms = [
  "porn", "porno", "xxx", "adult", "adult video", "adult only", "18 plus", "sex", "sexual", "sexually explicit",
  "erotic", "hentai", "onlyfans", "nude", "nudes", "naked", "sexy", "seductive", "lingerie",
  "underwear model", "suggestive content",
  "اباحي", "إباحي", "إباحية", "اباحية", "الاباحية", "الجنس", "جنس", "جنسي", "الجنسي", "جنسية", "جنسيه", "الجنسية",
  "مثير جنسيا", "مثير جنسيًا", "محتوى جنسي", "مقاطع جنسية", "العري", "التعري", "صور عارية", "مقاطع عارية", "مشاهد إباحية", "أفلام إباحية", "مقاطع فاضحة", "عري", "تعري", "تعري كامل", "للكبار فقط",
  "محتوى للكبار", "أفلام للكبار", "ملابس مثيرة", "مشاهد ساخنة", "ايحاءات", "إيحاءات", "اغراء", "إغراء", "ملابس داخلية",
  "gore", "graphic violence", "beheading", "torture", "execution",
  "دموي", "دماء", "مشاهد عنف", "ذبح", "تعذيب", "إعدام",
  "guaranteed profit", "double your money", "free money", "claim your prize",
  "verify your account", "investment guaranteed", "click this link",
  "احتيال", "نصب", "ربح سريع", "روابط مشبوهة", "بطاقة بنكية", "اربح المال بسرعة", "ربح مضمون", "استثمار مضمون", "ضاعف أموالك", "أرسل بياناتك",
  "ضاعف اموالك", "اضغط الرابط", "ارسل بياناتك", "كلمة المرور",
  "جائزة مجانية", "اربح هاتف", "تحويل الاموال", "علاج سحري",
];
const normalize = (value: string) => value.toLocaleLowerCase()
  .normalize("NFKC")
  .replace(/[\u064B-\u065F\u0670]/g, "")
  .replace(/[أإآ]/g, "ا")
  .replace(/ة/g, "ه")
  .replace(/[ـ]/g, " ")
  .replace(/[^a-z0-9\u0600-\u06FF]+/g, " ")
  .replace(/\s+/g, " ")
  .trim();
const containsBlockedTerm = (value: string) => {
  const text = normalize(value);
  return blockedTerms.some((term) => {
    const needle = normalize(term);
    return needle.length > 0 && (" " + text + " ").includes(" " + needle + " ");
  });
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!supabaseUrl || !anonKey || !token) {
    return json({ error: "Administrator authentication is required." }, 401);
  }
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: auth, error: authError } = await userClient.auth.getUser(token);
  if (authError || !auth.user) return json({ error: "Invalid administrator session." }, 401);
  const { data: profile } = await userClient.from("profiles").select("role")
    .eq("id", auth.user.id).maybeSingle();
  const { data: adminAllowed, error: adminGateError } = await userClient.rpc("is_shaghaf_admin");
  if (adminGateError || profile?.role !== "admin" || adminAllowed !== true) {
    return json({ error: "Administrator access is temporarily suspended." }, 403);
  }

  const apiKey = Deno.env.get("YOUTUBE_API_KEY");
  if (!apiKey) return json({ error: "YouTube API key is not configured on the server." }, 503);

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body." }, 400); }
  const q = clean(body.q, 100);
  const category = clean(body.category, 100) || "نتائج YouTube";
  const maxResults = Math.max(1, Math.min(Math.floor(Number(body.maxResults) || 5), 10));
  if (q.length < 2) return json({ error: "Search query is too short." }, 400);
  if (containsBlockedTerm(q)) {
    return json({ success: true, count: 0, videos: [], blocked: true,
      message: "تم حجب عبارة البحث لأنها قد تقود إلى محتوى غير مناسب." });
  }

  const freshDaily = body.freshDaily === true ||
    category === "الأخبار اليومية الموثوقة" || category === "ترندات اليوم المفيدة";
  const publishedAfter = freshDaily
    ? new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString()
    : undefined;
  const searchUrl = new URL("https://www.googleapis.com/youtube/v3/search");
  searchUrl.search = new URLSearchParams({
    key: apiKey, part: "snippet", type: "video", q,
    maxResults: String(Math.min(maxResults * 2, 20)),
    safeSearch: "strict", videoEmbeddable: "true",
    relevanceLanguage: "ar", regionCode: "YE",
    order: freshDaily ? "date" : "relevance",
    ...(publishedAfter ? { publishedAfter } : {}),
  }).toString();

  try {
    const response = await fetch(searchUrl, { signal: AbortSignal.timeout(15000) });
    const payload = await response.json();
    if (!response.ok) {
      return json({ error: "YouTube API request failed.",
        details: payload?.error?.message ?? "Unknown API error" },
        response.status === 403 ? 503 : 502);
    }

    const candidates = (Array.isArray(payload.items) ? payload.items : []).flatMap((item: any) => {
      const id = clean(item?.id?.videoId, 20);
      const snippet = item?.snippet ?? {};
      const title = clean(snippet.title, 180);
      const description = clean(snippet.description, 1200);
      if (!/^[A-Za-z0-9_-]{11}$/.test(id) || !title ||
          containsBlockedTerm(title + " " + description)) return [];
      return [{ id, title, description, snippet }];
    });

    if (candidates.length === 0) {
      return json({ success: true, count: 0, videos: [], source: "YouTube Data API",
        moderation: "Strict SafeSearch plus Arabic/English metadata screening for sexualized, violent and scam-related terms." });
    }

    // Check YouTube's video-level age restriction and embeddable status.
    const detailsUrl = new URL("https://www.googleapis.com/youtube/v3/videos");
    detailsUrl.search = new URLSearchParams({
      key: apiKey, part: "contentDetails,status",
      id: candidates.map((v: any) => v.id).join(","),
    }).toString();
    const detailsResponse = await fetch(detailsUrl, { signal: AbortSignal.timeout(15000) });
    if (!detailsResponse.ok) return json({ error: "Unable to verify video safety metadata." }, 502);
    const detailsPayload = await detailsResponse.json();
    const detailsById = new Map<string, any>(
      (Array.isArray(detailsPayload.items) ? detailsPayload.items : [])
        .map((v: any) => [String(v.id), v]),
    );

    const videos = candidates.flatMap((candidate: any) => {
      const details = detailsById.get(candidate.id);
      if (!details || details.status?.embeddable !== true) return [];
      if (details.contentDetails?.contentRating?.ytRating === "ytAgeRestricted") return [];
      const region = details.contentDetails?.regionRestriction;
      if (Array.isArray(region?.blocked) && region.blocked.includes("YE")) return [];
      if (Array.isArray(region?.allowed) && !region.allowed.includes("YE")) return [];

      const videoUrl = `https://www.youtube.com/watch?v=${candidate.id}`;
      return [{
        videoId: candidate.id,
        title: candidate.title,
        description: candidate.description,
        category,
        thumbnail: `https://i.ytimg.com/vi/${candidate.id}/hqdefault.jpg`,
        channelTitle: clean(candidate.snippet.channelTitle, 160) || "YouTube",
        publishedAt: clean(candidate.snippet.publishedAt, 40),
        url: videoUrl,
        watchUrl: videoUrl,
        embedUrl: `https://www.youtube.com/embed/${candidate.id}`,
      }];
    }).slice(0, maxResults);

    return json({
      success: true, count: videos.length, videos,
      source: "YouTube Data API",
      freshness: freshDaily ? "آخر 24 ساعة، مرتبة بالأحدث" : "حسب الصلة",
      moderation: "SafeSearch strict, Arabic/English metadata screening, YouTube age-restriction and embed-status checks.",
      safety: "These checks reduce risk but cannot inspect every frame, thumbnail, spoken word, or linked website. Do not treat search results as fully approved child-safe content; keep reporting and adult review available.",
    });
  } catch {
    return json({ error: "Unable to reach or verify YouTube Data API." }, 502);
  }
});
