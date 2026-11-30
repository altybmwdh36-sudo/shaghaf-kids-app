// Free-source fallback aggregator for Shaghaf.
// No API keys are required. External results are suggestions, not Shaghaf-reviewed content.
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status,
  headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "public, max-age=300" },
});
const blockedTerms = [
  "porn", "xxx", "adult", "sex", "sexual", "nude", "naked", "sexy", "gore", "torture", "beheading",
  "اباحي", "اباحية", "جنسي", "جنس", "عري", "تعري", "اغراء", "ايحاءات", "ملابس داخلية",
  "مقاطع فاضحه", "صور فاضحه", "للكبار فقط", "دموي", "ذبح", "تعذيب", "احتيال", "نصب", "ربح مضمون",
];
const normalize = (value: string) => value.toLowerCase().normalize("NFKC")
  .replace(/[\u064B-\u065F\u0670]/g, "").replace(/[أإآ]/g, "ا")
  .replace(/ة/g, "ه").replace(/[ـ]/g, " ").replace(/\s+/g, " ").trim();
const unsafe = (value: string) => {
  const text = normalize(value);
  return blockedTerms.some((term) => text.includes(normalize(term)));
};
const clean = (value: unknown, max = 700) =>
  typeof value === "string" ? value.replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim().slice(0, max) : "";
type Video = { title: string; description: string; category: string; thumbnail: string; videoUrl: string; source: string };
const requestJson = async (url: string) => {
  const response = await fetch(url, { signal: AbortSignal.timeout(6000), headers: { "User-Agent": "ShaghafKidsPlatform/1.0 (educational video discovery)" } });
  if (!response.ok) throw new Error("upstream " + response.status);
  return await response.json();
};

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
        if (resource?.rights_restricted === true || resource?.download_restricted === true) continue;
        const candidates: unknown[] = [];
        const visit = (value: any, depth = 0) => {
          if (depth > 5 || value == null) return;
          if (typeof value === "string") {
            if (value.startsWith("https://") && /\.mp4(?:$|\?)/i.test(value)) candidates.push(value);
            return;
          }
          if (Array.isArray(value)) { for (const entry of value.slice(0, 30)) visit(entry, depth + 1); return; }
          if (typeof value === "object") {
            for (const [key, child] of Object.entries(value)) {
              if (["video_stream", "video", "download", "filename", "derivativeUrl", "files"].includes(key)) visit(child, depth + 1);
            }
          }
        };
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

async function peertube(q: string): Promise<Video[]> {
  // Search one established public PeerTube instance; do not crawl unknown instances.
  const url = new URL("https://diode.zone/api/v1/search/videos");
  url.search = new URLSearchParams({ search: q, nsfw: "false", nsfwFlagsExcluded: "1", include: "8", count: "8", sort: "-match" }).toString();
  const data = await requestJson(url.toString());
  const videos = Array.isArray(data?.data) ? data.data : [];
  return videos.flatMap((item: any) => {
    const title = clean(item?.name, 180);
    const description = clean(item?.description, 600);
    const videoUrl = clean(item?.files?.find((f: any) => f?.fileUrl)?.fileUrl ?? item?.url, 1000);
    const thumbnail = clean(item?.thumbnailPath, 1000);
    if (!title || item?.nsfw === true || Number(item?.nsfwFlags ?? 0) !== 0 || unsafe(title + " " + description) || !videoUrl.startsWith("https://")) return [];
    return [{
      title, description, category: "فيديوهات مجتمعية",
      thumbnail: thumbnail.startsWith("https://") ? thumbnail : "",
      videoUrl, source: "PeerTube",
    }];
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const body = await request.json().catch(() => ({}));
    const q = typeof body?.q === "string" ? body.q.trim().slice(0, 100) : "";
    if (q.length < 2 || unsafe(q)) return json({ items: [], source: "free-sources", sourceStatus: [] });

    // Ordered fallback: use the first source that has useful results, then
    // continue down the list only until we have enough options.
    const providers = [
      { name: "NASA", search: nasa },
      { name: "Wikimedia Commons", search: wikimedia },
      { name: "Internet Archive", search: internetArchive },
      { name: "Library of Congress", search: libraryOfCongress },
    ];
    const items: Video[] = [];
    const sourceStatus: Array<{ source: string; status: string; count: number }> = [];
    for (const provider of providers) {
      try {
        const found = await provider.search(q);
        items.push(...found);
        sourceStatus.push({
          source: provider.name,
          status: found.length > 0 ? "available" : "no_results",
          count: found.length,
        });
      } catch (error) {
        const message = error instanceof Error ? error.message : "";
        const limited = message.includes("429");
        sourceStatus.push({
          source: provider.name,
          status: limited ? "rate_limited" : "unavailable",
          count: 0,
        });
      }
      if (items.length >= 12) break;
    }
    const unique = new Map<string, Video>();
    for (const item of items) {
      if (!unique.has(item.videoUrl)) unique.set(item.videoUrl, item);
    }
    const output = [...unique.values()].slice(0, 20).map((item) => ({
      ...item, reviewedByShaghaf: false,
    }));
    return json({
      items: output,
      source: "free-sources",
      sourceStatus,
      reviewedByShaghaf: false,
    });
  } catch {
    return json({ error: "Free media discovery failed", items: [], sourceStatus: [] }, 200);
  }
});

  // Search one established public PeerTube instance; do not crawl unknown instances.
  const url = new URL("https://diode.zone/api/v1/search/videos");
  url.search = new URLSearchParams({ search: q, nsfw: "false", nsfwFlagsExcluded: "1", include: "8", count: "8", sort: "-match" }).toString();
  const data = await requestJson(url.toString());
  const videos = Array.isArray(data?.data) ? data.data : [];
  return videos.flatMap((item: any) => {
    const title = clean(item?.name, 180);
    const description = clean(item?.description, 600);
    const videoUrl = clean(item?.files?.find((f: any) => f?.fileUrl)?.fileUrl ?? item?.url, 1000);
    const thumbnail = clean(item?.thumbnailPath, 1000);
    if (!title || item?.nsfw === true || Number(item?.nsfwFlags ?? 0) !== 0 || unsafe(title + " " + description) || !videoUrl.startsWith("https://")) return [];
    return [{
      title, description, category: "فيديوهات مجتمعية",
      thumbnail: thumbnail.startsWith("https://") ? thumbnail : "",
      videoUrl, source: "PeerTube",
    }];
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const body = await request.json().catch(() => ({}));
    const q = typeof body?.q === "string" ? body.q.trim().slice(0, 100) : "";
    if (q.length < 2 || unsafe(q)) return json({ items: [], source: "free-sources", sourceStatus: [] });

    // Ordered fallback: use the first source that has useful results, then
    // continue down the list only until we have enough options.
    const providers = [
      { name: "NASA", search: nasa },
      { name: "Wikimedia Commons", search: wikimedia },
      { name: "Internet Archive", search: internetArchive },
      { name: "PeerTube", search: peertube },
    ];
    const items: Video[] = [];
    const sourceStatus: Array<{ source: string; status: string; count: number }> = [];
    for (const provider of providers) {
      try {
        const found = await provider.search(q);
        items.push(...found);
        sourceStatus.push({
          source: provider.name,
          status: found.length > 0 ? "available" : "no_results",
          count: found.length,
        });
      } catch (error) {
        const message = error instanceof Error ? error.message : "";
        const limited = message.includes("429");
        sourceStatus.push({
          source: provider.name,
          status: limited ? "rate_limited" : "unavailable",
          count: 0,
        });
      }
      if (items.length >= 12) break;
    }
    const unique = new Map<string, Video>();
    for (const item of items) {
      if (!unique.has(item.videoUrl)) unique.set(item.videoUrl, item);
    }
    const output = [...unique.values()].slice(0, 20).map((item) => ({
      ...item, reviewedByShaghaf: false,
    }));
    return json({
      items: output,
      source: "free-sources",
      sourceStatus,
      reviewedByShaghaf: false,
    });
  } catch {
    return json({ error: "Free media discovery failed", items: [], sourceStatus: [] }, 200);
  }
});
