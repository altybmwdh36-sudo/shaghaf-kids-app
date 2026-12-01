// Live free-source video discovery for Shaghaf.
// Direct suggestions bypass manager approval and the legacy publication queue.
// Metadata safety, supported playback URLs, private caching, and request accounting remain enabled.
// Basic child-safety and URL validation remains mandatory.
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-forwarded-for",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status,
  headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "no-store" },
});
const blockedTerms = [
  "porn", "xxx", "adult", "sex", "sexual", "nude", "naked", "sexy", "gore", "torture", "beheading",
  "اباحي", "اباحية", "جنسي", "جنس", "عري", "تعري", "اغراء", "ايحاءات", "ملابس داخلية",
  "مقاطع فاضحه", "صور فاضحه", "للكبار فقط", "دموي", "ذبح", "تعذيب", "احتيال", "نصب", "ربح مضمون",
];
const normalize = (value: string) => value.toLowerCase().normalize("NFKC")
  .replace(/[\u064B-\u065F\u0670]/g, "").replace(/[أإآ]/g, "ا")
  .replace(/ة/g, "ه").replace(/[ـ]/g, " ")
  .replace(/[^\p{L}\p{N}]+/gu, " ").replace(/\s+/g, " ").trim();
const unsafe = (value: string) => {
  const text = " " + normalize(value) + " ";
  // Match complete words/phrases only; substring matches can reject safe titles.
  return blockedTerms.some((term) => {
    const needle = normalize(term);
    return needle.length > 0 && text.includes(" " + needle + " ");
  });
};

// Public providers index most records with English metadata. Translate common
// Arabic topic words into provider-friendly English search terms so the Arabic
// first-run feed does not return an empty list simply because of language.
const providerQuery = (query: string): string => {
  if (!/[\u0600-\u06FF]/.test(query)) return query;
  const mappings: Array<[RegExp, string]> = [
    [/علوم|علمية|علم/i, "science"],
    [/فضاء|فلك|كواكب|نجوم/i, "space astronomy planets"],
    [/تعليم|تعليمي|دراسة|مدرسة|طلاب|اطفال/i, "education learning"],
    [/اختراع|ابتكار|هندسة|تقنية/i, "inventions engineering technology"],
    [/تاريخ|حضارة|ثقافة/i, "history culture"],
    [/طبيعة|حيوان|حيوانات|بيئة/i, "nature wildlife environment"],
    [/طب|صحة|جسم|طبي/i, "medicine health human body"],
    [/قرآن|قران|اسلام|اسلامي|اخلاق|انبياء|قصص/i, "religion history educational documentary"],
    [/رياضة|كرة|لاعبين/i, "sports"],
  ];
  const terms = mappings.filter(([pattern]) => pattern.test(query)).map(([, term]) => term);
  return [...new Set(terms)].join(" ") || "science education documentary";
};
const clean = (value: unknown, max = 700) =>
  typeof value === "string" ? value.replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim().slice(0, max) : "";
type Video = { title: string; description: string; category: string; thumbnail: string; videoUrl: string; source: string };
const requestJson = async (url: string, timeoutMs = 12000) => {
  const response = await fetch(url, { signal: AbortSignal.timeout(timeoutMs), headers: { "User-Agent": "Mozilla/5.0 (compatible; ShaghafKidsPlatform/1.0; +https://github.com/altybmwdh36-sudo/shaghaf-kids-app)", "Accept": "application/json" } });
  if (!response.ok) throw new Error("upstream " + response.status);
  return await response.json();
};

const YOU_MCP_URL = "https://api.you.com/mcp/free";
const YOU_MCP_VERSION = "2025-03-26";

function parseMcpResponse(raw: string): any {
  const value = raw.trim();
  if (!value) return null;
  try { return JSON.parse(value); } catch { /* streamable HTTP may return SSE */ }
  for (const event of value.split(/\r?\n\r?\n/)) {
    const data = event.split(/\r?\n/)
      .filter((line) => line.startsWith("data:"))
      .map((line) => line.slice(5).trim())
      .join("\n");
    if (!data || data === "[DONE]") continue;
    try { return JSON.parse(data); } catch { /* inspect the next event */ }
  }
  return null;
}

async function youMcpPost(message: Record<string, unknown>, sessionId = ""): Promise<{ payload: any; sessionId: string }> {
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
    "Accept": "application/json, text/event-stream",
    "MCP-Protocol-Version": YOU_MCP_VERSION,
  };
  if (sessionId) headers["Mcp-Session-Id"] = sessionId;
  const response = await fetch(YOU_MCP_URL, {
    method: "POST",
    headers,
    body: JSON.stringify(message),
    signal: AbortSignal.timeout(18000),
  });
  const nextSession = response.headers.get("Mcp-Session-Id") || sessionId;
  const raw = await response.text();
  if (!response.ok) throw new Error("You.com MCP HTTP " + response.status);
  return { payload: parseMcpResponse(raw), sessionId: nextSession };
}

function youtubeIdFromUrl(value: string): string {
  try {
    const url = new URL(value);
    const host = url.hostname.toLowerCase().replace(/^www\./, "");
    if (host === "youtu.be") return url.pathname.split("/").filter(Boolean)[0] ?? "";
    if (host !== "youtube.com" && host !== "m.youtube.com") return "";
    if (url.pathname === "/watch") return url.searchParams.get("v") ?? "";
    const match = url.pathname.match(/^\/(?:shorts|embed|live)\/([A-Za-z0-9_-]{6,})/);
    return match?.[1] ?? "";
  } catch { return ""; }
}

async function youSearchVideos(originalQuery: string, translatedQuery: string): Promise<Video[]> {
  const query = clean(originalQuery + " " + translatedQuery + " site:youtube.com/watch OR site:youtu.be", 300);
  if (query.length < 5) return [];
  const initialized = await youMcpPost({
    jsonrpc: "2.0",
    id: 1,
    method: "initialize",
    params: {
      protocolVersion: YOU_MCP_VERSION,
      capabilities: {},
      clientInfo: { name: "shaghaf-free-media-search", version: "1.0.0" },
    },
  });
  if (initialized?.payload?.error) throw new Error("You.com MCP initialization failed");
  await youMcpPost({
    jsonrpc: "2.0",
    method: "notifications/initialized",
    params: {},
  }, initialized.sessionId);
  const called = await youMcpPost({
    jsonrpc: "2.0",
    id: 2,
    method: "tools/call",
    params: {
      name: "you-search",
      arguments: { query, count: 10, safesearch: "strict" },
      _meta: {
        "com.you.com/search": {
          count: 10,
          country: "YE",
          language: "AR",
          safesearch: "strict",
        },
      },
    },
  }, initialized.sessionId);
  const result = called?.payload?.result;
  if (called?.payload?.error || result?.isError) throw new Error("You.com search tool failed");
  let data: any = result?.structuredContent ?? null;
  if (!data && Array.isArray(result?.content)) {
    const textPart = result.content.find((part: any) => part?.type === "text" && typeof part?.text === "string");
    if (textPart) {
      try { data = JSON.parse(textPart.text); } catch { data = null; }
    }
  }
  const rows = Array.isArray(data?.results?.web) ? data.results.web :
    Array.isArray(data?.web) ? data.web : [];
  const videos: Video[] = [];
  for (const row of rows) {
    const pageUrl = clean(row?.url, 1200);
    const title = clean(row?.title, 180);
    const snippets = Array.isArray(row?.snippets) ? row.snippets.join(" ") : "";
    const description = clean(row?.description ?? snippets, 600);
    if (!pageUrl || !title || !safeVideoText(title, description)) continue;
    const youtubeId = youtubeIdFromUrl(pageUrl);
    if (youtubeId) {
      videos.push({
        title,
        description,
        category: "فيديوهات تعليمية وثقافية",
        thumbnail: "https://img.youtube.com/vi/" + youtubeId + "/hqdefault.jpg",
        videoUrl: "https://www.youtube.com/watch?v=" + youtubeId,
        source: "You.com / YouTube",
      });
      continue;
    }
    if (asVideo(pageUrl) && /\.(mp4|m4v|webm|ogv)(?:$|\?)/i.test(pageUrl)) {
      videos.push({
        title,
        description,
        category: "فيديوهات من نتائج البحث",
        thumbnail: clean(row?.thumbnail_url ?? row?.image, 1000),
        videoUrl: pageUrl,
        source: "You.com Search",
      });
    }
  }
  return videos;
}

const asVideo = (value: unknown): value is string => typeof value === "string" && value.startsWith("https://");
const safeVideoText = (title: string, description: string) => title.length > 0 && !unsafe(title + " " + description);

async function peerTube(q: string): Promise<Video[]> {
  const instances = ["https://framatube.org", "https://tilvids.com", "https://peertube.tv"];
  const terms = [...new Set([q, q.split(/\s+/)[0] ?? "education"].filter((v) => v.length >= 2))];
  const searches = await Promise.allSettled(instances.map(async (host) => {
    for (const term of terms) {
      const url = new URL(host + "/api/v1/search/videos");
      url.search = new URLSearchParams({ search: term, start: "0", count: "8", sort: "-publishedAt" }).toString();
      const data = await requestJson(url.toString(), 10000);
      const rows = Array.isArray(data?.data) ? data.data : [];
      if (!rows.length) continue;
      const resolved = await Promise.all(rows.slice(0, 5).map(async (row: any) => {
        const title = clean(row?.name, 180);
        const description = clean(row?.description, 500);
        if (!safeVideoText(title, description) || row?.nsfw === true || row?.isLive === true) return null;
        let details = row;
        if ((!Array.isArray(details?.files) || !details.files.length) &&
            (!Array.isArray(details?.streamingPlaylists) || !details.streamingPlaylists.length)) {
          const id = clean(row?.uuid ?? row?.id, 100);
          if (id) {
            try { details = await requestJson(host + "/api/v1/videos/" + encodeURIComponent(id), 10000); }
            catch { details = row; }
          }
        }
        const playlists = Array.isArray(details?.streamingPlaylists) ? details.streamingPlaylists : [];
        const playlist = playlists.find((p: any) =>
          asVideo(p?.playlistUrl) && /\.m3u8(?:$|\?)/i.test(String(p.playlistUrl)));
        const files = [
          ...(Array.isArray(details?.files) ? details.files : []),
          ...playlists.flatMap((p: any) => Array.isArray(p?.files) ? p.files : []),
        ];
        // The Android player needs a directly addressable media path.
        // A MIME type alone is not enough: some PeerTube API URLs are web pages,
        // not playable streams. Keep only direct MP4 files or HLS playlists.
        const file = files.filter((f: any) => asVideo(f?.fileUrl) &&
          /\.mp4(?:$|\?)/i.test(String(f.fileUrl)))
          .sort((a: any, b: any) => (a?.resolution?.id ?? 9999) - (b?.resolution?.id ?? 9999))[0];
        const videoUrl = file?.fileUrl ?? playlist?.playlistUrl;
        if (!asVideo(videoUrl)) return null;
        const rawThumbnail = clean(row?.thumbnailPath ?? details?.thumbnailPath, 1000);
        const thumbnail = rawThumbnail.startsWith("https://") ? rawThumbnail :
          rawThumbnail.startsWith("/") ? host + rawThumbnail : "";
        return {
          title, description, category: "فيديوهات تعليمية وثقافية",
          thumbnail, videoUrl, source: "PeerTube",
        } as Video;
      }));
      const valid = resolved.filter((v): v is Video => v !== null);
      if (valid.length) return valid;
    }
    return [];
  }));
  return searches.flatMap((r) => r.status === "fulfilled" ? r.value : []);
}

async function pexels(q: string): Promise<Video[]> {
  const key = Deno.env.get("PEXELS_API_KEY");
  if (!key) return [];
  const url = new URL("https://api.pexels.com/v1/videos/search");
  url.search = new URLSearchParams({ query: q, per_page: "12", page: "1" }).toString();
  const response = await fetch(url.toString(), {
    signal: AbortSignal.timeout(12000),
    headers: { Authorization: key, Accept: "application/json" },
  });
  if (!response.ok) throw new Error("Pexels upstream " + response.status);
  const data = await response.json();
  const videos = Array.isArray(data?.videos) ? data.videos : [];
  return videos.flatMap((row: any) => {
    const title = clean(row?.user?.name ? "Video by " + row.user.name : "Pexels video", 180);
    const photographer = clean(row?.user?.name, 100);
    const pageUrl = clean(row?.url, 500);
    const description = "فيديو من Pexels. المصور: " + (photographer || "غير محدد") +
      (pageUrl.startsWith("https://") ? " • صفحة الفيديو: " + pageUrl : " • https://www.pexels.com");
    const files = Array.isArray(row?.video_files) ? row.video_files : [];
    const file = files.filter((f: any) =>
      String(f?.file_type ?? "").toLowerCase().includes("video/mp4") &&
      asVideo(f?.link)).sort((a: any, b: any) => (a.width ?? 9999) - (b.width ?? 9999))[0];
    if (!file || unsafe(title)) return [];
    const picture = Array.isArray(row?.video_pictures) ? row.video_pictures[0]?.picture : "";
    return [{
      title, description, category: "فيديوهات قصيرة وإبداعية",
      thumbnail: asVideo(picture) ? picture : "",
      videoUrl: file.link, source: "Pexels",
    } as Video];
  });
}

async function pixabay(q: string): Promise<Video[]> {
  const key = Deno.env.get("PIXABAY_API_KEY");
  if (!key) return [];
  const url = new URL("https://pixabay.com/api/videos/");
  url.search = new URLSearchParams({ key, q, per_page: "12", safesearch: "true", order: "popular" }).toString();
  const data = await requestJson(url.toString(), 12000);
  const hits = Array.isArray(data?.hits) ? data.hits : [];
  return hits.flatMap((row: any) => {
    const title = clean(row?.tags || "Pixabay video", 180);
    const pageUrl = clean(row?.pageURL, 500);
    const description = "فيديو من Pixabay؛ راجع ترخيص المحتوى وشروط الاستخدام." +
      (pageUrl.startsWith("https://") ? " • صفحة المصدر: " + pageUrl : " • https://pixabay.com");
    if (unsafe(title)) return [];
    const variants = [row?.videos?.small, row?.videos?.medium, row?.videos?.large];
    const file = variants.find((v: any) => asVideo(v?.url) && /\.mp4(?:$|\?)/i.test(v.url));
    if (!file) return [];
    return [{
      title, description, category: "فيديوهات قصيرة وإبداعية",
      thumbnail: asVideo(row?.userImageURL) ? row.userImageURL : "",
      videoUrl: file.url, source: "Pixabay",
    } as Video];
  });
}

const cacheHeaders = (key: string) => ({
  apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json",
});
async function readSearchCache(hash: string): Promise<any | null> {
  const base = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!base || !key) return null;
  try {
    const url = new URL(base + "/rest/v1/free_media_search_cache");
    url.search = new URLSearchParams({
      select: "response_json,expires_at",
      query_hash: "eq." + hash,
      expires_at: "gt." + new Date().toISOString(),
      limit: "1",
    }).toString();
    const response = await fetch(url.toString(), { headers: cacheHeaders(key), signal: AbortSignal.timeout(5000) });
    if (!response.ok) return null;
    const rows = await response.json();
    return Array.isArray(rows) && rows.length ? rows[0]?.response_json ?? null : null;
  } catch { return null; }
}
async function writeSearchCache(hash: string, query: string, payload: unknown, ttlMs = 30 * 60 * 1000): Promise<void> {
  const base = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!base || !key) return;
  try {
    await fetch(base + "/rest/v1/free_media_search_cache", {
      method: "POST",
      headers: { ...cacheHeaders(key), Prefer: "resolution=merge-duplicates,return=minimal" },
      body: JSON.stringify({
        query_hash: hash, query_text: query, response_json: payload,
        expires_at: new Date(Date.now() + ttlMs).toISOString(),
      }),
      signal: AbortSignal.timeout(5000),
    });
  } catch { /* cache failure must never block discovery */ }
}
async function queryHash(value: string): Promise<string> {
  const bytes = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
}


type SearchUsageGate = { allowed: boolean; request_id: string; requests_today: number };
async function beginSearchUsage(clientHash: string, hash: string): Promise<SearchUsageGate> {
  const base = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!base || !key) throw new Error("Search accounting is not configured");
  const response = await fetch(base + "/rest/v1/rpc/shaghaf_begin_search", {
    method: "POST",
    headers: cacheHeaders(key),
    body: JSON.stringify({ p_client_hash: clientHash, p_query_hash: hash, p_daily_limit: 120 }),
    signal: AbortSignal.timeout(6000),
  });
  if (!response.ok) throw new Error("Search quota service returned HTTP " + response.status);
  const payload = await response.json();
  const row = Array.isArray(payload) ? payload[0] : payload;
  if (!row || typeof row.allowed !== "boolean" || typeof row.request_id !== "string") {
    throw new Error("Search quota service returned an invalid response");
  }
  return row as SearchUsageGate;
}
async function finishSearchUsage(
  requestId: string, diagnostics: unknown[], resultCount: number, cacheHit: boolean, status: string,
): Promise<void> {
  const base = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!base || !key) return;
  try {
    await fetch(base + "/rest/v1/shaghaf_search_usage?id=eq." + encodeURIComponent(requestId), {
      method: "PATCH",
      headers: { ...cacheHeaders(key), Prefer: "return=minimal" },
      body: JSON.stringify({
        source_diagnostics: diagnostics,
        result_count: resultCount,
        cache_hit: cacheHit,
        status,
        completed_at: new Date().toISOString(),
      }),
      signal: AbortSignal.timeout(5000),
    });
  } catch (error) {
    console.error("Could not update Shaghaf search usage metrics:", String(error));
  }
}

async function internetArchive(q: string): Promise<Video[]> {
  const url = new URL("https://archive.org/advancedsearch.php");
  url.search = new URLSearchParams({
    q: `mediatype:movies AND (${q.replace(/[()+\[\]{}"]/g, " ")})`,
    fl: "identifier,title,description",
    rows: "6",
    page: "1",
    output: "json",
  }).toString();
  const data = await requestJson(url.toString());
  const docs = Array.isArray(data?.response?.docs) ? data.response.docs : [];
  const results = await Promise.all(docs.slice(0, 3).map(async (doc: any) => {
    const id = clean(doc?.identifier, 120);
    const title = clean(doc?.title, 180);
    const description = clean(doc?.description, 600);
    if (!id || !title || unsafe(title + " " + description)) return null;
    try {
      const metadata = await requestJson("https://archive.org/metadata/" + encodeURIComponent(id));
      const files = Array.isArray(metadata?.files) ? metadata.files : [];
      const file = files.find((f: any) => {
        const name = String(f?.name ?? "").toLowerCase();
        const format = String(f?.format ?? "").toLowerCase();
        return name.endsWith(".mp4") && !name.includes("_512kb") &&
          (format.includes("mpeg4") || format.includes("h.264") || format === "unknown");
      }) ?? files.find((f: any) => String(f?.name ?? "").toLowerCase().endsWith(".mp4"));
      if (!file?.name) return null;
      return {
        title, description, category: "وثائقيات وتعليم",
        thumbnail: "https://archive.org/services/img/" + encodeURIComponent(id),
        videoUrl: "https://archive.org/download/" + encodeURIComponent(id) + "/" + String(file.name).split("/").map(encodeURIComponent).join("/"),
        source: "Internet Archive",
      } as Video;
    } catch { return null; }
  }));
  return results.filter((v): v is Video => v !== null);
}

async function wikimedia(q: string): Promise<Video[]> {
  const url = new URL("https://commons.wikimedia.org/w/api.php");
  url.search = new URLSearchParams({
    action: "query", generator: "search", gsrsearch: `filetype:video ${q}`,
    gsrnamespace: "6", gsrlimit: "8", prop: "imageinfo",
    iiprop: "url|mime", iiurlwidth: "640", format: "json", origin: "*",
  }).toString();
  const data = await requestJson(url.toString());
  const pages = Object.values(data?.query?.pages ?? {}) as any[];
  return pages.flatMap((page) => {
    const title = clean(page?.title, 180).replace(/^File:/i, "");
    const info = page?.imageinfo?.[0];
    const mime = String(info?.mime ?? "").toLowerCase();
    const videoUrl = clean(info?.url, 1000);
    if (!title || !videoUrl.startsWith("https://") || !mime.startsWith("video/") ||
        !/\.(mp4|webm|ogv)(?:$|\?)/i.test(videoUrl) || unsafe(title)) return [];
    return [{
      title, description: "ملف فيديو من Wikimedia Commons؛ تحقق من صفحة الملف لمعرفة الترخيص وشروط الاستخدام.",
      category: "مواد تعليمية مفتوحة", thumbnail: clean(info?.thumburl, 1000),
      videoUrl, source: "Wikimedia Commons",
    }];
  });
}

async function nasa(q: string): Promise<Video[]> {
  const url = new URL("https://images-api.nasa.gov/search");
  url.search = new URLSearchParams({ q, media_type: "video", page_size: "6" }).toString();
  const data = await requestJson(url.toString());
  const items = Array.isArray(data?.collection?.items) ? data.collection.items : [];
  const results = await Promise.all(items.slice(0, 3).map(async (item: any) => {
    const meta = item?.data?.[0] ?? {};
    const title = clean(meta?.title, 180);
    const description = clean(meta?.description, 600);
    if (!title || unsafe(title + " " + description) || !item?.href) return null;
    try {
      const assets = await requestJson(String(item.href));
      const candidates = Array.isArray(assets) ? assets.filter((x: any) =>
        typeof x === "string" && /\.(mp4|m4v)$/i.test(x) && /~orig|~large|~medium/i.test(x)) : [];
      const videoUrl = candidates[0] ?? (Array.isArray(assets) ? assets.find((x: any) => typeof x === "string" && /\.(mp4|m4v)$/i.test(x)) : null);
      if (!videoUrl || !String(videoUrl).startsWith("https://")) return null;
      const preview = Array.isArray(item?.links) ? item.links.find((x: any) => x?.rel === "preview")?.href : "";
      return {
        title, description, category: "الفضاء والعلوم",
        thumbnail: typeof preview === "string" ? preview : "",
        videoUrl: String(videoUrl), source: "NASA",
      } as Video;
    } catch { return null; }
  }));
  return results.filter((v): v is Video => v !== null);
}

async function libraryOfCongress(q: string): Promise<Video[]> {
  // Public JSON API; no API key. Only return items with a directly playable MP4 derivative.
  const searchUrl = new URL("https://www.loc.gov/film-and-videos/");
  searchUrl.search = new URLSearchParams({ q, fo: "json", at: "results", c: "6" }).toString();
  const searchData = await requestJson(searchUrl.toString());
  const records = Array.isArray(searchData?.results) ? searchData.results : [];
  const results = await Promise.all(records.slice(0, 4).map(async (record: any) => {
    const title = clean(record?.title, 180);
    const description = clean(record?.description, 600);
    const itemId = clean(record?.id, 500);
    if (!title || !itemId || unsafe(title + " " + description)) return null;
    try {
      const itemUrl = new URL(itemId.startsWith("http") ? itemId : "https://www.loc.gov" + itemId);
      itemUrl.protocol = "https:";
      itemUrl.search = new URLSearchParams({ fo: "json", at: "resources" }).toString();
      const detail = await requestJson(itemUrl.toString());
      const resources = Array.isArray(detail?.resources) ? detail.resources : [];
      let videoUrl = "";
      let thumbnail = clean(record?.image, 1000);
      for (const resource of resources) {
        const candidates: unknown[] = [];
        const visit = (value: any, depth = 0) => {
          if (depth > 6 || value == null) return;
          if (typeof value === "string") {
            if (value.startsWith("https://") && /\.mp4(?:$|\?)/i.test(value)) candidates.push(value);
            return;
          }
          if (Array.isArray(value)) { for (const entry of value.slice(0, 30)) visit(entry, depth + 1); return; }
          if (typeof value === "object") {
            // LOC nests access restrictions inside files[]. Never expose a restricted derivative.
            if (value.rights_restricted === true || value.download_restricted === true ||
                value.canDownload === false) return;
            for (const [key, child] of Object.entries(value)) {
              if (["video_stream", "video", "download", "filename", "derivativeUrl", "files", "streams"].includes(key)) {
                visit(child, depth + 1);
              }
            }
          }
        };
        if (resource?.rights_restricted === true || resource?.download_restricted === true) continue;
        visit(resource);
        if (candidates.length) { videoUrl = String(candidates[0]); break; }
        if (!thumbnail) thumbnail = clean(resource?.thumbnail_url ?? resource?.image, 1000);
      }
      if (!videoUrl) return null;
      return {
        title, description, category: "التاريخ والثقافة والوثائقيات",
        thumbnail: thumbnail.startsWith("https://") ? thumbnail : "",
        videoUrl, source: "Library of Congress",
      } as Video;
    } catch { return null; }
  }));
  return results.filter((v): v is Video => v !== null);
}

// Public discovery endpoint. Results are suggestions only; the app labels them
// as unreviewed and they must not be treated as Shaghaf-published content.
Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return json({ error: "Method not allowed", items: [] }, 405);
  }

  try {
    const body = await request.json().catch(() => ({}));
    const rawQuery = typeof body?.q === "string" ? body.q : "";
    const q = clean(rawQuery, 160);
    if (q.length < 2) {
      return json({ error: "Search query must contain at least 2 characters", items: [] }, 400);
    }
    if (unsafe(q)) {
      return json({ error: "This search is not allowed", items: [] }, 400);
    }

    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const clientIp = (request.headers.get("cf-connecting-ip") ??
      request.headers.get("x-forwarded-for")?.split(",")[0] ??
      request.headers.get("x-real-ip") ?? "unknown").trim().slice(0, 100);
    const clientHash = await queryHash(clientIp + "|" + (serviceKey ?? "shaghaf-search"));
    const hash = await queryHash("shaghaf-free-search-v2|" + normalize(q));
    const usage = await beginSearchUsage(clientHash, hash);
    if (!usage.allowed) {
      return json({
        error: "تم بلوغ حد البحث اليومي لهذا الاتصال. حاول لاحقاً.",
        code: "SEARCH_DAILY_LIMIT",
        requestsToday: usage.requests_today,
        dailyLimit: 120,
        items: [],
      }, 429);
    }

    const cached = await readSearchCache(hash);
    if (cached && Array.isArray(cached.items)) {
      await finishSearchUsage(
        usage.request_id, cached.sourceDiagnostics ?? [], cached.items.length, true, "cache_hit",
      );
      return json({
        ...cached,
        cached: true,
        cache: "shared-30-minute-cache",
        usage: { requestsToday: usage.requests_today, dailyLimit: 120 },
      });
    }

    const diagnosticMode = true;
    const searchQuery = providerQuery(q);
    const sourceNames = ["Internet Archive", "Wikimedia Commons", "NASA", "Library of Congress", "PeerTube", "Pexels", "Pixabay", "You.com Search"];
    // You.com MCP repeatedly failed its handshake in live tests. Keep it visible
    // in diagnostics but do not spend another outbound request until repaired.
    const providers = await Promise.allSettled([
      internetArchive(searchQuery),
      wikimedia(searchQuery),
      nasa(searchQuery),
      libraryOfCongress(searchQuery),
      peerTube(searchQuery),
      pexels(searchQuery),
      pixabay(searchQuery),
    ]);
    const sourceDiagnostics = providers.map((provider, index) => ({
      source: sourceNames[index],
      status: provider.status === "fulfilled" ? "ok" : "error",
      results: provider.status === "fulfilled" ? provider.value.length : 0,
      ...(provider.status === "rejected" ? { error: clean(String(provider.reason?.message ?? provider.reason), 180) } : {}),
    }));
    sourceDiagnostics.push({ source: "You.com Search", status: "disabled", results: 0, error: "Paused after repeated MCP handshake failures" });
    const items: Video[] = [];
    const seen = new Set<string>();
    for (const provider of providers) {
      if (provider.status !== "fulfilled") continue;
      for (const item of provider.value) {
        const url = item.videoUrl.trim();
        const peerTubeStream = item.source === "PeerTube";
        const youtubeWatchUrl = youtubeIdFromUrl(url).length > 0;
        if (!url.startsWith("https://") || (!peerTubeStream && !youtubeWatchUrl &&
            !/\\.(mp4|m4v|webm|ogv|m3u8)(?:$|\\?)/i.test(url))) continue;
        if (unsafe(item.title + " " + item.description)) continue;
        if (seen.has(url)) continue;
        seen.add(url);
        items.push(item);
      }
    }

    const payload = {
      items: items.slice(0, 40),
      sourcesChecked: sourceNames,
      sourceDiagnostics,
      reviewed: false,
      diagnosticMode,
      moderationApplied: false,
      delivery: "direct-live",
      persistenceDisabled: true,
      cache: "shared-30-minute-cache",
      cached: false,
      usage: { requestsToday: usage.requests_today, dailyLimit: 120 },
      safetyNotice: "نتائج مباشرة مقترحة؛ لم تخضع لمراجعة بشرية أو فحص كامل للصورة والصوت. استمر تطبيق فلترة البيانات الوصفية وروابط التشغيل.",
    };
    await finishSearchUsage(usage.request_id, sourceDiagnostics, payload.items.length, false, "completed");
    if (payload.items.length > 0) {
      await writeSearchCache(hash, q, payload, 30 * 60 * 1000);
    } else {
      await writeSearchCache(hash, q, payload, 60 * 1000);
    }
    return json(payload);
  } catch (error) {
    console.error("Free media search failed:", String(error));
    return json({ error: "تعذر تنفيذ البحث حالياً. لم يتم استدعاء المصادر عند فشل خدمة الحصص.", items: [] }, 503);
  }
});
