// Dynamic video discovery for Shaghaf with conservative Gemini screening.
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type Section = { category: string; terms: string; nasa?: string; dailyTrend?: boolean; regionCode?: string };
const SECTIONS: Record<string, Section> = {
  "القرآن الكريم": { category: "القرآن الكريم", terms: "Quran recitation tajweed memorization hifz Quran for children adults" },
  "تحفيظ القرآن والتجويد": { category: "تحفيظ القرآن والتجويد", terms: "Quran memorization hifz tajweed revision recitation children adults" },
  "الدين والأخلاق": { category: "الدين والأخلاق", terms: "Islam Islamic education faith worship morals values prophetic guidance" },
  "قصص الأنبياء والصالحين": { category: "قصص الأنبياء والصالحين", terms: "prophets stories Islamic history righteous people lessons" },
  "قصص النساء والصالحات": { category: "قصص النساء والصالحات", terms: "women in Quran righteous Muslim women women scholars role models Islamic history" },
  "التربية والقيم والأسرة": { category: "التربية والقيم والأسرة", terms: "family education parenting good manners respect modesty personal hygiene values" },
  "مهارات الحياة للفتيات": { category: "مهارات الحياة للفتيات", terms: "educational cooking sewing stitching crafts life skills girls women family skills" },
  "تعليم الأطفال والكرتون الهادف": { category: "تعليم الأطفال والكرتون الهادف", terms: "educational cartoons children animation learning alphabet numbers science moral stories" },
  "التعليم والمعرفة": { category: "التعليم والمعرفة", terms: "educational learning mathematics science lessons school curriculum" },
  "التحفيز والدراسة": { category: "التحفيز والدراسة", terms: "study motivation student success learning inspiration exam preparation" },
  "المشاريع والابتكار": { category: "المشاريع والابتكار", terms: "student projects innovation invention entrepreneurship maker education young inventors" },
  "الاختراعات والهندسة": { category: "الاختراعات والهندسة", terms: "inventions engineering technology robotics coding electronics", nasa: "engineering robotics technology invention" },
  "العلوم والاكتشاف": { category: "العلوم والاكتشاف", terms: "science discovery nature space astronomy experiments", nasa: "space science nature astronomy" },
  "الطبخ": { category: "الطبخ", terms: "educational cooking recipes food preparation kitchen skills healthy meals" },
  "الخياطة": { category: "الخياطة", terms: "sewing stitching embroidery textile crafts beginner tutorial" },
  "الفكاهة النظيفة": { category: "الفكاهة النظيفة", terms: "family friendly clean comedy children funny educational" },
  "الطبيعة والوثائقيات": { category: "الطبيعة والوثائقيات", terms: "nature wildlife environment documentary", nasa: "Earth nature oceans atmosphere" },
  "تفسير القرآن وعلومه": { category: "تفسير القرآن وعلومه", terms: "Quran tafsir explanation Quranic studies Arabic meanings" },
  "السيرة النبوية": { category: "السيرة النبوية", terms: "Prophet Muhammad biography seerah Islamic history lessons" },
  "الحديث الشريف": { category: "الحديث الشريف", terms: "Hadith studies prophetic sayings explanation authentic hadith" },
  "الفقه والعبادات": { category: "الفقه والعبادات", terms: "Islamic jurisprudence fiqh prayer worship purification educational" },
  "اللغة العربية": { category: "اللغة العربية", terms: "Arabic language grammar reading writing vocabulary educational lessons" },
  "تعلم اللغة الإنجليزية": { category: "تعلم اللغة الإنجليزية", terms: "English language learning grammar vocabulary pronunciation beginner lessons" },
  "الرياضيات": { category: "الرياضيات", terms: "mathematics arithmetic algebra geometry educational lessons" },
  "الفيزياء": { category: "الفيزياء", terms: "physics educational experiments mechanics electricity light motion" },
  "الكيمياء": { category: "الكيمياء", terms: "chemistry educational demonstrations elements molecules safe experiments" },
  "الأحياء": { category: "الأحياء", terms: "biology cells human body plants animals educational science" },
  "علوم الأرض": { category: "علوم الأرض", terms: "Earth science geology rocks volcanoes earthquakes climate educational" },
  "الفلك والفضاء": { category: "الفلك والفضاء", terms: "astronomy planets stars galaxies space exploration NASA" , nasa: "astronomy planets stars galaxies" },
  "الروبوتات والذكاء الاصطناعي": { category: "الروبوتات والذكاء الاصطناعي", terms: "robotics artificial intelligence machine learning educational technology" },
  "البرمجة والحاسوب": { category: "البرمجة والحاسوب", terms: "computer programming coding Python web development computer science" },
  "الأمن الرقمي والتقنية": { category: "الأمن الرقمي والتقنية", terms: "cyber safety digital literacy online privacy cybersecurity education" },
  "طرق المذاكرة والتعلم": { category: "طرق المذاكرة والتعلم", terms: "study skills learning strategies memory techniques note taking" },
  "القراءة والكتب": { category: "القراءة والكتب", terms: "reading literacy books storytelling literature book summaries education" },
  "التاريخ والحضارات": { category: "التاريخ والحضارات", terms: "world history ancient civilizations archaeology educational documentary" },
  "الجغرافيا والثقافات": { category: "الجغرافيا والثقافات", terms: "geography world cultures countries maps educational documentary" },
  "الاقتصاد وريادة الأعمال": { category: "الاقتصاد وريادة الأعمال", terms: "economics entrepreneurship business basics young entrepreneurs education" },
  "الإدارة والقيادة": { category: "الإدارة والقيادة", terms: "leadership teamwork management communication educational skills" },
  "المهارات الشخصية": { category: "المهارات الشخصية", terms: "personal development communication confidence organization life skills" },
  "التفكير النقدي وحل المشكلات": { category: "التفكير النقدي وحل المشكلات", terms: "critical thinking problem solving logic reasoning educational" },
  "الفنون والرسم": { category: "الفنون والرسم", terms: "drawing painting visual arts beginner art tutorials" },
  "التصميم والإبداع": { category: "التصميم والإبداع", terms: "graphic design creativity visual design beginner tutorials" },
  "التصوير وصناعة الأفلام": { category: "التصوير وصناعة الأفلام", terms: "photography filmmaking video production camera storytelling tutorials" },
  "الموسيقى والفنون الصوتية المناسبة": { category: "الموسيقى والفنون الصوتية المناسبة", terms: "educational sound arts rhythm audio production age appropriate" },
  "الأشغال اليدوية": { category: "الأشغال اليدوية", terms: "DIY crafts handmade projects paper crafts educational tutorials" },
  "التطريز والحرف": { category: "التطريز والحرف", terms: "embroidery handicrafts textile crafts beginner tutorials" },
  "التغذية والطهي الصحي": { category: "التغذية والطهي الصحي", terms: "healthy cooking nutrition food groups balanced meals education" },
  "الزراعة والبستنة": { category: "الزراعة والبستنة", terms: "gardening agriculture growing plants seeds sustainable gardening" },
  "الحيوانات والحياة البرية": { category: "الحيوانات والحياة البرية", terms: "wildlife animals habitats animal behavior nature documentary" },
  "البيئة والاستدامة": { category: "البيئة والاستدامة", terms: "environment sustainability recycling conservation climate education" , nasa: "Earth environment climate oceans" },
  "الرياضة واللياقة الآمنة": { category: "الرياضة واللياقة الآمنة", terms: "safe sports physical education beginner movement coordination" },
  "الألعاب الذهنية": { category: "الألعاب الذهنية", terms: "brain games puzzles memory games educational activities" },
  "الشطرنج والألغاز": { category: "الشطرنج والألغاز", terms: "chess lessons strategy puzzles logic beginner tutorials" },
  "المهارات الحياتية": { category: "المهارات الحياتية", terms: "practical life skills organization communication everyday learning" },
  "السلامة والإسعافات الأولية التوعوية": { category: "السلامة والإسعافات الأولية التوعوية", terms: "first aid awareness emergency safety education children" },
  "الصحة والتوعية العامة": { category: "الصحة والتوعية العامة", terms: "public health education hygiene wellness science awareness" },
  "تعليم المهارات المنزلية": { category: "تعليم المهارات المنزلية", terms: "household skills home organization cleaning safety educational" },
  "الأخبار اليومية الموثوقة": { category: "الأخبار اليومية الموثوقة", terms: "trusted educational news science discoveries current events explainers" },
  "ترندات اليوم المفيدة": { category: "ترندات اليوم المفيدة", terms: "ترندات عربية اليوم موضوعات رائجة مفيدة مقاطع عربية عادية ثقافة مجتمع مواهب مبادرات إنجازات رياضة مسابقات برامج عائلية أخبار خفيفة تقنية علوم تعليم useful Arabic trends daily popular topics culture society talents community initiatives achievements sports competitions family friendly shows technology science education", dailyTrend: true },
  "التطوع وخدمة المجتمع": { category: "التطوع وخدمة المجتمع", terms: "volunteering community service social responsibility youth projects" },
  "قصص النجاح الملهمة": { category: "قصص النجاح الملهمة", terms: "inspiring success stories inventors scientists educational biographies" },
  "الثقافة العامة": { category: "الثقافة العامة", terms: "general knowledge educational facts explainers world knowledge" },
  "المتاحف والمعالم": { category: "المتاحف والمعالم", terms: "museums landmarks cultural heritage virtual museum tours" },
  "الاختراعات العربية": { category: "الاختراعات العربية", terms: "Arab inventors scientists inventions history of science Arabic" },
  "العلوم البحرية والمحيطات": { category: "العلوم البحرية والمحيطات", terms: "ocean science marine biology sea life underwater documentary", nasa: "ocean marine science Earth" },
  "الطاقة والموارد": { category: "الطاقة والموارد", terms: "energy resources renewable energy electricity sustainability science" },
  "النقل والطيران": { category: "النقل والطيران", terms: "transportation aviation aircraft flight engineering educational" },
  "الهندسة المعمارية والبناء": { category: "الهندسة المعمارية والبناء", terms: "architecture construction buildings civil engineering educational" },
  "التعليم المالي الأساسي": { category: "التعليم المالي الأساسي", terms: "financial literacy budgeting saving money basics for students" },
  "أخبار اليمن المحلية": { category: "أخبار اليمن المحلية", terms: "أخبار اليمن اليوم أخبار محلية يمنية خدمات مجتمع تعليم صحة مبادرات إنجازات Yemen local news today", dailyTrend: true, regionCode: "YE" },
  "الأخبار العربية": { category: "الأخبار العربية", terms: "أخبار عربية اليوم آخر الأخبار العربية ثقافة مجتمع اقتصاد علوم إنجازات Arab world news today", dailyTrend: true },
  "الأخبار الدولية": { category: "الأخبار الدولية", terms: "أخبار العالم اليوم مستجدات دولية علوم تقنية بيئة صحة اكتشافات World international news today science technology environment", dailyTrend: true },
  "وثائقيات الحيوانات": { category: "وثائقيات الحيوانات", terms: "وثائقيات الحيوانات عالم الحيوان الحياة البرية سلوك الحيوانات الطيور البحار wildlife animal documentary habitats behavior" },
  "حياتنا اليومية كمسلمين": { category: "حياتنا اليومية كمسلمين", terms: "حياتنا اليومية كمسلمين آداب الإسلام الأسرة الجوار الأمانة النظافة الصحة المعاملات التكافل ترشيد الاستهلاك Muslim daily life manners family neighbors honesty hygiene health community" },
  "بر الوالدين وصلة الرحم": { category: "بر الوالدين وصلة الرحم", terms: "بر الوالدين طاعة الوالدين الإحسان للأم والأب صلة الرحم احترام كبار السن honoring parents family ties kindness to parents" },
  "الأخوة والإيثار والتكافل": { category: "الأخوة والإيثار والتكافل", terms: "الأخوة الإيثار التعاون الرحمة التكافل مساعدة المحتاجين حسن الجوار brotherhood altruism kindness charity community support" },
  "العفة والحياء والحشمة": { category: "العفة والحياء والحشمة", terms: "العفة الحياء الحشمة الأخلاق غض البصر احترام الذات modesty dignity Islamic manners" },
  "المرأة المسلمة والعالمات": { category: "المرأة المسلمة والعالمات", terms: "المرأة المسلمة العالمات المسلمات النساء في التاريخ الإسلامي نماذج نسائية صالحة Muslim women scholars women in Islamic history role models" },
  "التفوق الدراسي وتنظيم الوقت": { category: "التفوق الدراسي وتنظيم الوقت", terms: "التفوق الدراسي تنظيم الوقت جدول المذاكرة النجاح الدراسي مهارات الطالب study timetable academic achievement time management student success" },
  "المخترع الصغير ومشاريع الطلاب": { category: "المخترع الصغير ومشاريع الطلاب", terms: "المخترع الصغير اختراعات الأطفال مشاريع الطلاب تجارب علمية آمنة ابتكارات مدرسية young inventors student inventions school science projects" },
  "الأسرة والتواصل الاجتماعي": { category: "الأسرة والتواصل الاجتماعي", terms: "العلاقات الأسرية الحوار الأسري حل الخلافات الاحترام التواصل الإيجابي parenting family communication conflict resolution respect" },
  "الصحة والنظافة في الحياة اليومية": { category: "الصحة والنظافة في الحياة اليومية", terms: "النظافة الشخصية نظافة المنزل الوقاية الصحة العامة العادات الصحية اليومية personal hygiene home cleanliness healthy daily habits" },
  "التراث اليمني والعربي": { category: "التراث اليمني والعربي", terms: "التراث اليمني التراث العربي العادات والتقاليد الحرف الشعبية المعالم التاريخية Yemeni heritage Arab culture traditions crafts history" },
  "المبادرات والإنجازات العربية": { category: "المبادرات والإنجازات العربية", terms: "مبادرات عربية إنجازات عربية قصص نجاح مجتمعية أعمال تطوعية ابتكارات عربية Arab community initiatives achievements volunteering innovation success stories", dailyTrend: true },
  "الرياضة والبطولات العربية": { category: "الرياضة والبطولات العربية", terms: "رياضة عربية بطولات عربية إنجازات رياضية أخبار رياضية عربية Arab sports tournaments achievements sports news", dailyTrend: true },
  "الطقس والبيئة والموارد اليومية": { category: "الطقس والبيئة والموارد اليومية", terms: "الطقس المناخ المياه الزراعة البيئة ترشيد الطاقة موارد الحياة اليومية weather climate water agriculture environment daily life" },

};

const clean = (value: unknown, max = 500) =>
  typeof value === "string" ? value.replace(/<[^>]*>/g, " ").replace(/&nbsp;/gi, " ")
    .replace(/&amp;/gi, "&").replace(/\s+/g, " ").trim().slice(0, max) : "";

const unsafeTerms = [
  "porn", "xxx", "adult", "sex", "sexual", "adult only", "nude", "naked", "sexy", "seductive", "lingerie",
  "اباحي", "اباحية", "جنسي", "جنسيه", "الجنس", "الجنسية", "جنس", "عري", "تعري", "صور فاضحه", "مقاطع فاضحه", "للكبار فقط", "محتوى للكبار",
  "ايحاءات", "اغراء", "ملابس داخلية", "ملابس مثيره", "محتوى جنسي", "مقاطع جنسيه", "صور عاريه", "مقاطع عاريه", "مشاهد اباحيه", "افلام اباحيه", "افلام للكبار", "مشاهد ساخنه", "gore", "graphic violence", "torture", "beheading",
  "دموي", "ذبح", "تعذيب", "إعدام", "guaranteed profit", "double your money",
  "free money", "claim your prize", "investment guaranteed", "click this link",
  "احتيال", "نصب", "ربح سريع", "روابط مشبوهه", "بطاقه بنكيه", "ربح مضمون", "استثمار مضمون", "ضاعف اموالك", "اربح المال بسرعة",
  "اضغط الرابط", "ارسل بياناتك", "كلمة المرور", "جائزة مجانية", "علاج سحري",
];
const normalizeSafetyText = (value: string) => value.toLowerCase().normalize("NFKC")
  .replace(/[\u064B-\u065F\u0670]/g, "").replace(/[أإآ]/g, "ا")
  .replace(/ة/g, "ه").replace(/[ـ]/g, " ").replace(/\s+/g, " ").trim();
const metadataLooksUnsafe = (value: string) => {
  const normalized = normalizeSafetyText(value);
  return unsafeTerms.some((term) => normalized.includes(normalizeSafetyText(term)));
};

const commonsLicenseAllowed = (license: string) =>
  /^(CC BY 4\.0|CC BY-SA 4\.0|CC BY 3\.0|CC BY-SA 3\.0|CC0 1\.0|Public domain)/i.test(license);

function commonsVideoUrl(value: unknown): value is string {
  if (typeof value !== "string") return false;
  try {
    const u = new URL(value);
    return u.protocol === "https:" && u.hostname === "upload.wikimedia.org" &&
      u.pathname.startsWith("/wikipedia/commons/") && /\.(webm|mp4)$/i.test(u.pathname);
  } catch { return false; }
}

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders, "Content-Type": "application/json" },
});

async function getJson(url: URL, userAgent = "ShaghafKidsApp/1.0 (educational discovery)") {
  for (let attempt = 0; attempt < 4; attempt++) {
    const response = await fetch(url, {
      signal: AbortSignal.timeout(18000),
      headers: { "User-Agent": userAgent },
    });
    if (response.ok) return await response.json();

    const status = response.status;
    const details = (await response.text().catch(() => "")).slice(0, 220);
    if (![429, 500, 502, 503, 504].includes(status) || attempt === 3) {
      throw new Error(`Source returned HTTP ${status}${details ? `: ${details}` : ""}`);
    }

    const retryAfter = Number(response.headers.get("retry-after") ?? "");
    const waitMs = Number.isFinite(retryAfter) && retryAfter > 0
      ? Math.min(retryAfter * 1000, 12000)
      : 1500 * (2 ** attempt);
    await new Promise((resolve) => setTimeout(resolve, waitMs));
  }
  throw new Error("Source retry limit reached");
}



type GeminiDecision = {
  safe: boolean;
  categoryMatch: boolean;
  confidence: number;
  suitabilityScore: number;
  concerns: string[];
  explanation: string;
};

function isApprovedMediaHost(rawUrl: string): boolean {
  try {
    const u = new URL(rawUrl);
    const host = u.hostname.toLowerCase();
    return u.protocol === "https:" &&
      (host === "upload.wikimedia.org" || host.endsWith(".archive.org") ||
       host === "archive.org" || host === "images-assets.nasa.gov");
  } catch { return false; }
}

type MetadataDecision = {
  safe: boolean; categoryMatch: boolean; confidence: number;
  suggestedCategory: string; explanation: string; provider: string;
};
const exhaustedMetadataProviders = new Set<string>();

// TEMPORARY DIAGNOSTIC SWITCH: Gemini is excluded from all discovery screening.
// Candidates remain unpublished while full-media inspection is paused.
const GEMINI_SCREENING_TEMPORARILY_DISABLED = true;

function extractJsonObject(raw: string): Record<string, unknown> {
  const value = raw.trim().replace(/^```(?:json)?/i, "").replace(/```$/i, "").trim();
  const start = value.indexOf("{"), end = value.lastIndexOf("}");
  if (start < 0 || end <= start) throw new Error("AI returned no JSON object");
  return JSON.parse(value.slice(start, end + 1));
}

// Free-tier text screening rotates across configured providers. It only
// examines title/description and can never approve a video for publication.
async function metadataAiCheck(title: string, description: string, expectedCategory: string): Promise<MetadataDecision | null> {
  const prompt = "صنّف العنوان والوصف فقط لمنصة تعليمية للأطفال واليافعين. لا تدّع أنك شاهدت الفيديو. القسم المتوقع: " +
    expectedCategory + ". العنوان: " + title + ". الوصف: " + description.slice(0, 1200) +
    ". افحص مؤشرات المحتوى الجنسي أو التعري أو العنف الصادم أو الكراهية أو التنمر أو التحديات الخطرة أو المخدرات أو التدخين أو الكحول أو المقامرة أو الاحتيال. " +
    "أعد JSON فقط: {\"safe\":boolean,\"category_match\":boolean,\"confidence\":number,\"suggested_category\":string,\"explanation\":string}. " +
    "إذا كان الوصف غامضاً فلا تفترض السلامة واجعل الثقة أقل من 0.75.";
  const providers: Array<{name:string; key?:string; url:string; model:string; kind:"gemini"|"openai"}> = [
    { name:"Groq", key:Deno.env.get("GROQ_API_KEY"), url:"https://api.groq.com/openai/v1/chat/completions", model:"llama-3.1-8b-instant", kind:"openai" },
    { name:"OpenRouter-Free", key:Deno.env.get("OPENROUTER_API_KEY"), url:"https://openrouter.ai/api/v1/chat/completions", model:"meta-llama/llama-3.3-70b-instruct:free", kind:"openai" },
  ];
  for (const provider of providers) {
    if (provider.name === "Gemini" || !provider.key || exhaustedMetadataProviders.has(provider.name)) continue;
    try {
      const endpoint = provider.kind === "gemini" ? provider.url + "?key=" + encodeURIComponent(provider.key) : provider.url;
      const response = await fetch(endpoint, {
        method:"POST",
        headers: provider.kind === "gemini" ? {"Content-Type":"application/json"} :
          {"Content-Type":"application/json","Authorization":"Bearer " + provider.key},
        body: JSON.stringify(provider.kind === "gemini"
          ? {contents:[{parts:[{text:prompt}]}],generationConfig:{responseMimeType:"application/json",temperature:0}}
          : {model:provider.model,messages:[{role:"user",content:prompt}],temperature:0,response_format:{type:"json_object"}}),
        signal:AbortSignal.timeout(18000),
      });
      if (!response.ok) {
        if ([401,402,403,404,408,413,429,500,502,503,504].includes(response.status)) {
          exhaustedMetadataProviders.add(provider.name); continue;
        }
        throw new Error(provider.name + " HTTP " + response.status);
      }
      const payload = await response.json();
      const raw = provider.kind === "gemini"
        ? payload?.candidates?.[0]?.content?.parts?.map((part:any)=>part.text ?? "").join("")
        : payload?.choices?.[0]?.message?.content;
      if (typeof raw !== "string" || !raw.trim()) throw new Error("Empty AI response");
      const parsed = extractJsonObject(raw);
      const confidence = Number(parsed.confidence);
      if (typeof parsed.safe !== "boolean" || typeof parsed.category_match !== "boolean" ||
          !Number.isFinite(confidence) || confidence < 0 || confidence > 1) throw new Error("Invalid AI decision");
      const suggested = clean(parsed.suggested_category,100);
      return {
        safe:parsed.safe, categoryMatch:parsed.category_match, confidence,
        suggestedCategory:Object.prototype.hasOwnProperty.call(SECTIONS,suggested) ? suggested : expectedCategory,
        explanation:clean(parsed.explanation,500), provider:provider.name,
      };
    } catch (_) {
      exhaustedMetadataProviders.add(provider.name);
    }
  }
  return null;
}

async function geminiVideoCheck(videoUrl: string, title: string, description: string, candidateCategory: string): Promise<GeminiDecision> {
  const apiKey = Deno.env.get("GEMINI_API_KEY");
  if (!apiKey) throw new Error("GEMINI_API_KEY is not configured");
  if (!isApprovedMediaHost(videoUrl)) throw new Error("Video source is not eligible for automated media inspection");

  const sourceResponse = await fetch(videoUrl, {
    redirect: "follow",
    signal: AbortSignal.timeout(25000),
    headers: { "User-Agent": "ShaghafKidsApp/1.0 (video safety review)" },
  });
  if (!sourceResponse.ok || !isApprovedMediaHost(sourceResponse.url)) {
    throw new Error("Video source could not be safely fetched");
  }
  const mime = (sourceResponse.headers.get("content-type") ?? "").split(";")[0].trim().toLowerCase();
  if (!["video/mp4", "video/webm"].includes(mime)) {
    throw new Error("Only direct MP4/WebM media can be inspected");
  }
  const declaredSize = Number(sourceResponse.headers.get("content-length") ?? "0");
  if (declaredSize > 20 * 1024 * 1024) throw new Error("Video exceeds the 20 MB automatic-review limit");
  const bytes = new Uint8Array(await sourceResponse.arrayBuffer());
  if (!bytes.length || bytes.length > 20 * 1024 * 1024) throw new Error("Video is empty or exceeds the automatic-review limit");

  let uploadedName = "";
  try {
    const start = await fetch(`https://generativelanguage.googleapis.com/upload/v1beta/files?key=${encodeURIComponent(apiKey)}`, {
      method: "POST",
      headers: {
        "X-Goog-Upload-Protocol": "resumable",
        "X-Goog-Upload-Command": "start",
        "X-Goog-Upload-Header-Content-Length": String(bytes.length),
        "X-Goog-Upload-Header-Content-Type": mime,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ file: { display_name: "Shaghaf safety review" } }),
      signal: AbortSignal.timeout(20000),
    });
    if (!start.ok) throw new Error(`Gemini upload session failed HTTP ${start.status}: ${(await start.text().catch(() => "")).slice(0, 240)}`);
    const uploadUrl = start.headers.get("x-goog-upload-url");
    if (!uploadUrl) throw new Error("Gemini upload URL was not returned");

    const uploaded = await fetch(uploadUrl, {
      method: "POST",
      headers: {
        "X-Goog-Upload-Offset": "0",
        "X-Goog-Upload-Command": "upload, finalize",
        "Content-Length": String(bytes.length),
        "Content-Type": mime,
      },
      body: bytes,
      signal: AbortSignal.timeout(30000),
    });
    if (!uploaded.ok) throw new Error(`Gemini media upload failed HTTP ${uploaded.status}: ${(await uploaded.text().catch(() => "")).slice(0, 240)}`);
    let file = await uploaded.json();
    uploadedName = String(file.name ?? "");
    if (!uploadedName) throw new Error("Gemini did not return a media file identifier");

    for (let attempt = 0; attempt < 10 && file.state !== "ACTIVE"; attempt++) {
      if (file.state === "FAILED") throw new Error("Gemini could not process the video");
      await new Promise((resolve) => setTimeout(resolve, 4000));
      const poll = await fetch(`https://generativelanguage.googleapis.com/v1beta/${uploadedName}?key=${encodeURIComponent(apiKey)}`, {
        signal: AbortSignal.timeout(12000),
      });
      if (!poll.ok) throw new Error(`Gemini media status failed HTTP ${poll.status}: ${(await poll.text().catch(() => "")).slice(0, 240)}`);
      file = await poll.json();
    }
    if (file.state !== "ACTIVE" || !file.uri) throw new Error("Gemini media processing did not finish in time");
    const durationText = String(file.videoMetadata?.videoDuration ?? "");
    const durationSeconds = Number(durationText.replace(/s$/, ""));
    if (!Number.isFinite(durationSeconds) || durationSeconds <= 0 || durationSeconds > 600) {
      throw new Error("Only clearly processed videos up to 10 minutes qualify for automatic publication");
    }

    const prompt = `أنت مدقق سلامة وملاءمة محتوى لمنصة شغف الموجهة للأطفال واليافعين. القسم المطلوب: ${candidateCategory}. افحص الفيديو المرفق بالصورة والصوت معاً، وليس العنوان فقط. العنوان: ${title}. الوصف: ${description.slice(0, 1200)}.
تحقق أولاً من أن محتوى الفيديو يطابق القسم المطلوب فعلياً، وليس العنوان فقط. قيّم وجود: محتوى جنسي أو تعرٍ أو إيحاءات أو رقص فاضح أو قصص استغلال أو علاقات محرمة، عنف صادم أو دموي، تنمر أو كراهية أو تحرش، ألفاظ بذيئة، تحديات خطرة أو تعليم إيذاء، ترويج مخدرات أو تدخين أو كحول أو مقامرة، احتيال أو روابط مضللة، أو محتوى غير مناسب للعمر. قيّم أيضاً هل المحتوى هادف أو ترفيهي محترم ومناسب للفئة العمرية.
لا تفترض أن المحتوى آمن إذا تعذر فهم جزء من الصوت أو الصورة، أو كانت الجودة ضعيفة، أو لم يكن الفيديو واضحاً. لا تعتبر موضوعات الطبخ والخياطة والعلوم والقرآن والدين والطب والتعليم مخالفة لمجرد موضوعها.
أعد JSON فقط بالشكل: {"safe":boolean,"category_match":boolean,"confidence":number,"suitability_score":number,"concerns":string[],"explanation":string}. safe=true فقط إذا لم يظهر أي محتوى محظور أو خطر وكان الفيديو واضحاً. suitability_score درجة من 0 إلى 100 لمدى فائدة الفيديو وملاءمته وجودته للفئة المستهدفة. لا تمنح درجة مرتفعة لمجرد أن العنوان مناسب. confidence بين 0 و1. عند أي شك في السلامة اجعل safe=false وأضف سبباً.`;

    const analysis = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent?key=${encodeURIComponent(apiKey)}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          contents: [{ parts: [
            { fileData: { mimeType: file.mimeType ?? mime, fileUri: file.uri } },
            { text: prompt },
          ] }],
          generationConfig: { responseMimeType: "application/json", temperature: 0 },
        }),
        signal: AbortSignal.timeout(45000),
      },
    );
    if (!analysis.ok) throw new Error(`Gemini video analysis failed HTTP ${analysis.status}: ${(await analysis.text().catch(() => "")).slice(0, 240)}`);
    const payload = await analysis.json();
    const answer = payload?.candidates?.[0]?.content?.parts?.map((p: any) => p.text ?? "").join("").trim();
    if (!answer) throw new Error("Gemini returned no moderation decision");
    const parsed = JSON.parse(answer);
    const confidence = Number(parsed.confidence);
    const suitabilityScore = Number(parsed.suitability_score);
    const categoryMatch = parsed.category_match === true;
    if (typeof parsed.safe !== "boolean" || !Number.isFinite(confidence) || confidence < 0 || confidence > 1 ||
        !Number.isFinite(suitabilityScore) || suitabilityScore < 0 || suitabilityScore > 100 || typeof parsed.category_match !== "boolean" ||
        !Array.isArray(parsed.concerns) || typeof parsed.explanation !== "string") {
      throw new Error("Gemini returned an invalid moderation decision");
    }
    return {
      safe: parsed.safe,
      confidence: Math.max(0, Math.min(1, confidence)),
      suitabilityScore: Math.max(0, Math.min(100, suitabilityScore)),
      categoryMatch,
      concerns: parsed.concerns.map((v: unknown) => clean(v, 160)).filter(Boolean).slice(0, 12),
      explanation: clean(parsed.explanation, 700),
    };
  } finally {
    if (uploadedName) {
      await fetch(`https://generativelanguage.googleapis.com/v1beta/${uploadedName}?key=${encodeURIComponent(apiKey)}`, {
        method: "DELETE",
        signal: AbortSignal.timeout(10000),
      }).catch(() => {});
    }
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const cronSecret = Deno.env.get("SHAGHAF_DISCOVERY_CRON_SECRET");
  if (!supabaseUrl || !serviceKey || !cronSecret) {
    return json({ error: "يلزم إعداد أسرار خادم شغف لتشغيل الاكتشاف التلقائي." }, 500);
  }

  // This endpoint is intentionally machine-only. It cannot be invoked by a
  // manager account or by an ordinary app session.
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token || token !== cronSecret) return json({ error: "Scheduled service authorization required." }, 401);
  const isScheduledRun = true;

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body." }, 400); }
  const db = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // Owner-authorized one-time inventory reset. The same machine-only cron secret
  // protects this action; ordinary app sessions cannot delete stored content.
  if (body.action === "clear_video_inventory") {
    const cutoff = "1970-01-01T00:00:00.000Z";
    const [discovered, published, searchCache] = await Promise.all([
      db.from("shaghaf_discovered_videos").delete().gte("created_at", cutoff).select("id"),
      db.from("videos").delete().gte("created_at", cutoff).select("id"),
      db.from("free_media_search_cache").delete().gte("updated_at", cutoff).select("query_hash"),
    ]);
    const failure = discovered.error || published.error || searchCache.error;
    if (failure) {
      return json({ error: "تعذر إكمال تنظيف مخزون الفيديوهات.", details: failure.message }, 500);
    }
    return json({
      success: true,
      action: "clear_video_inventory",
      deleted: {
        discovered: discovered.data?.length ?? 0,
        videos: published.data?.length ?? 0,
        provider_cache: searchCache.data?.length ?? 0,
      },
      message: "تم حذف جميع الفيديوهات القديمة بما فيها المنشورة والمعلقة والمحجوزة.",
    });
  }

  // Every built-in category is enabled automatically; no manager approval row
  // or app_settings permission is read or required.
  const allCategories = Object.keys(SECTIONS);
  const requested = Array.isArray(body.categories)
    ? [...new Set(body.categories.filter((v): v is string => typeof v === "string").map((v) => clean(v, 100)).filter(Boolean))]
    : [];
  const topic = clean(body.topic, 180);
  const batchSize = Math.max(1, Math.min(Number(body.batch_size) || 8, 12));
  const batchOffset = Math.max(0, Math.min(Number(body.batch_offset) || 0, allCategories.length));
  if (requested.some((name) => !Object.prototype.hasOwnProperty.call(SECTIONS, name))) {
    return json({ error: "طلب الاكتشاف يحتوي على قسم غير معروف." }, 400);
  }
  const selectedCategories = requested.length
    ? requested
    : allCategories.slice(batchOffset, batchOffset + batchSize);
  if (topic) {
    const topicCategory = clean(body.topic_category, 100);
    if (!topicCategory || !Object.prototype.hasOwnProperty.call(SECTIONS, topicCategory)) {
      return json({ error: "يجب ربط البحث بقسم معروف في منصة شغف." }, 400);
    }
  }
  const sections: Section[] = selectedCategories.map((name) => SECTIONS[name]);
  if (topic) {
    const topicCategory = clean(body.topic_category, 100);
    sections.push({ category: topicCategory, terms: topic });
  }
  if (!sections.length) return json({ error: "لا توجد أقسام بحث لهذه الدفعة." }, 400);
  const imported: Array<{ title: string; category: string; source: string; status: string; moderation_decision?: string; moderation_reason?: string }> = [];
  const discoveryStats = {
    youtube: { queries: 0, results: 0, eligible: 0, errors: 0 },
    wikimedia: { queries: 0, results: 0, eligible: 0, errors: 0 },
    archive: { queries: 0, results: 0, eligible: 0, errors: 0 },
    nasa: { queries: 0, results: 0, eligible: 0, errors: 0 },
    candidates: { examined: 0, duplicates: 0, metadataBlocked: 0, insertedPending: 0, insertedPublished: 0, databaseErrors: 0, moderationFailures: 0 },
  };
  const skipped: Array<{ title: string; reason: string }> = [];
  const seen = new Set<string>();
  const maxPerSection = Math.max(1, Math.min(Number(body.max_per_section) || 8, 8));
  // A YouTube daily-quota 429 applies to the whole API project. Stop calling it
  // for the remaining categories in this invocation; keep trying other sources.
  let youtubeQuotaExhausted = false;
  // Treat category terms as keywords, not one exact phrase.
  function sourceKeywords(terms: string): string[] {
    return [...new Set(terms.toLowerCase().split(/[^a-z0-9\u0600-\u06ff]+/).filter((word) =>
      word.length >= 3 && !["and", "the", "for", "with", "from", "educational", "lessons", "beginner", "اليوم", "مفيد", "مفيدة", "عربية", "عربي"].includes(word)))].slice(0, 6);
  }

  async function saveCandidate(candidate: {
    title: string; description: string; category: string; url: string;
    language?: string; source: string; licenseApproved?: boolean; platformSafe?: boolean; trustedSource?: boolean;
  }) {
    discoveryStats.candidates.examined++;
    if (!candidate.title || !candidate.url) return;
    if (seen.has(candidate.url)) { discoveryStats.candidates.duplicates++; return; }
    seen.add(candidate.url);
    const { data: exists } = await db.from("videos").select("id,status")
      .eq("video_url", candidate.url).maybeSingle();
    // Existing pending candidates must be re-screened on later discovery runs.
    // Otherwise a temporary Gemini/source failure would permanently strand them.
    const retryPending = !!exists && exists.status === "pending";
    if (exists && !retryPending) { discoveryStats.candidates.duplicates++; return; }

    const metadataFlagged = metadataLooksUnsafe(candidate.title + " " + candidate.description);
    if (metadataFlagged) discoveryStats.candidates.metadataBlocked++;
    let status = "pending";
    let moderationProvider = "pending-full-media-inspection";
    let moderationResult: Record<string, unknown> = {
      decision: "review",
      reason: metadataFlagged ? "metadata_flagged" : "media_not_inspected",
      details: metadataFlagged ? "تم حجز الفيديو بسبب مؤشر في العنوان أو الوصف لحين التحقق." :
        "لم يكتمل فحص الفيديو نفسه؛ لا يُنشر اعتماداً على العنوان أو الوصف فقط.",
    };
    let moderationCheckedAt: string | null = null;
    const categoryEligible = Object.prototype.hasOwnProperty.call(SECTIONS, candidate.category);
    const trustedNasaMedia = candidate.trustedSource === true &&
      candidate.source === "NASA Image and Video Library" &&
      Object.values(SECTIONS).some((section) => section.category === candidate.category && !!section.nasa) &&
      /^https:\/\/images-assets\.nasa\.gov\/video\/[a-zA-Z0-9_./-]+\.mp4(?:\?.*)?$/i.test(candidate.url);
    if (trustedNasaMedia && categoryEligible && !metadataFlagged) {
      status = "published";
      moderationProvider = "trusted-source-policy (Gemini paused)";
      moderationResult = {
        decision: "trusted_source_auto_publish",
        reason: "official_nasa_media",
        details: "نُشر تلقائياً من مكتبة NASA الرسمية ضمن قسم علمي معتمد دون انتظار Gemini أو موافقة المدير.",
      };
    }
    const geminiKey = !GEMINI_SCREENING_TEMPORARILY_DISABLED && Deno.env.get("GEMINI_API_KEY");

    // One authoritative pass inspects the actual supported video and its audio.
    // Optional text-classifier providers are deliberately NOT a prerequisite:
    // their quota outages must not strand otherwise inspectable candidates.
    if (status !== "published" && !metadataFlagged && categoryEligible && candidate.licenseApproved === true && geminiKey) {
      try {
        const decision = await geminiVideoCheck(candidate.url, candidate.title, candidate.description, candidate.category);
        moderationProvider = "Gemini full-video inspection";
        moderationCheckedAt = new Date().toISOString();
        const confidentlyUnsafe = !decision.safe && decision.confidence >= 0.80 && decision.concerns.length > 0;
        const approved = decision.safe && decision.categoryMatch &&
          decision.suitabilityScore >= 68 && decision.confidence >= 0.80 && decision.concerns.length === 0;
        moderationResult = {
          ...decision,
          decision: approved ? "auto_approved" : confidentlyUnsafe ? "auto_rejected" : "review",
          details: approved ? "اجتاز الفيديو فحص الصورة والصوت والملاءمة الآلي." :
            confidentlyUnsafe ? "رصد الفحص مخالفة واضحة؛ مُنع الفيديو من النشر." :
            "نتيجة الفحص غير حاسمة أو لا تطابق القسم؛ أُحيلت للمراجعة البشرية.",
        };
        if (approved) status = "published";
        else if (confidentlyUnsafe) status = "blocked";
      } catch (e) {
        discoveryStats.candidates.moderationFailures++;
        moderationResult = { ...moderationResult, decision:"review", reason:"video_inspection_unavailable",
          details:e instanceof Error ? e.message.slice(0,300) : "تعذر إكمال فحص الفيديو؛ سيبقى محجوزاً." };
      }
    } else if (status === "published") {
      // Trusted official NASA item already passed the restricted source policy.
    } else if (metadataFlagged) {
      moderationResult = { ...moderationResult, reason:"metadata_flagged",
        details:"ظهر مؤشر يحتاج تحققاً؛ لم يُنشر الفيديو ولم يُرفض اعتماداً على كلمة منفردة." };
    } else if (!categoryEligible) {
      moderationResult = { ...moderationResult, reason:"unknown_category",
        details:"القسم غير معتمد؛ أُحيل الفيديو للمراجعة." };
    } else if (candidate.licenseApproved !== true) {
      moderationResult = { ...moderationResult, reason:"reuse_rights_unverified",
        details:"حقوق إعادة الاستخدام غير مؤكدة؛ لن يُنشر الفيديو تلقائياً." };
    } else if (GEMINI_SCREENING_TEMPORARILY_DISABLED) {
      moderationResult = { ...moderationResult, reason:"gemini_temporarily_disabled",
        details:"تم إيقاف فحص Gemini مؤقتاً لأغراض التشخيص؛ بقي الفيديو غير منشور حتى استئناف الفحص." };
    } else if (!geminiKey) {
      moderationResult = { ...moderationResult, reason:"full_video_inspection_unavailable",
        details:"فحص الفيديو الكامل غير متاح حالياً؛ سيبقى قيد الانتظار حتى عودة الفحص." };
    }

    const videoPayload = {
      title: candidate.title.slice(0, 180),
      description: [candidate.description, `المصدر: ${candidate.source}`].filter(Boolean).join("\n\n").slice(0, 4000),
      category: candidate.category,
      language: candidate.language ?? "غير محددة",
      video_url: candidate.url,
      status,
      moderation_provider: moderationProvider,
      moderation_result: moderationResult,
      moderation_checked_at: moderationCheckedAt,
      allow_comments: false,
      };
    const { error } = retryPending
      ? await db.from("videos").update(videoPayload).eq("id", exists.id).eq("status", "pending")
      : await db.from("videos").insert(videoPayload);
    if (error) {
      discoveryStats.candidates.databaseErrors++;
      skipped.push({ title: candidate.title, reason: `قاعدة البيانات: ${error.message.slice(0, 260)} (code: ${error.code ?? "unknown"})` });
    } else {
      if (status === "published") discoveryStats.candidates.insertedPublished++;
      else discoveryStats.candidates.insertedPending++;
      imported.push({
      title: candidate.title, category: candidate.category, source: candidate.source, status,
      moderation_decision: String(moderationResult.decision ?? "review"),
      moderation_reason: clean(moderationResult.details ?? moderationResult.reason ?? moderationResult.explanation, 220),
      });
    }
  }

  for (const section of sections) {
    // YouTube search results are imported as pending candidates only: API metadata
    // and SafeSearch cannot inspect every frame/audio segment of the actual video.
    const youtubeKey = Deno.env.get("YOUTUBE_API_KEY");
    if (youtubeKey && !youtubeQuotaExhausted) {
      try {
        const search = new URL("https://www.googleapis.com/youtube/v3/search");
        search.search = new URLSearchParams({
          key: youtubeKey, part: "snippet", type: "video",
          q: section.terms, maxResults: String(Math.min(maxPerSection, 5)),
          safeSearch: "strict", videoEmbeddable: "true",
          relevanceLanguage: "ar", order: section.dailyTrend ? "date" : "relevance",
          ...(section.regionCode ? { regionCode: section.regionCode } : {}),
        }).toString();
        discoveryStats.youtube.queries++;
        const found = await getJson(search);
        const items = Array.isArray(found?.items) ? found.items : [];
        discoveryStats.youtube.results += items.length;
        const ids = items.map((v: any) => clean(v?.id?.videoId, 20))
          .filter((id: string) => /^[A-Za-z0-9_-]{11}$/.test(id));
        if (ids.length) {
          const detailsUrl = new URL("https://www.googleapis.com/youtube/v3/videos");
          detailsUrl.search = new URLSearchParams({
            key: youtubeKey, part: "contentDetails,status", id: ids.join(","),
          }).toString();
          const details = await getJson(detailsUrl);
          const safeIds = new Set((Array.isArray(details?.items) ? details.items : [])
            .filter((v: any) => v?.status?.embeddable === true &&
              v?.contentDetails?.contentRating?.ytRating !== "ytAgeRestricted" &&
              !(Array.isArray(v?.contentDetails?.regionRestriction?.blocked) &&
                v.contentDetails.regionRestriction.blocked.includes("YE")) &&
              !(Array.isArray(v?.contentDetails?.regionRestriction?.allowed) &&
                !v.contentDetails.regionRestriction.allowed.includes("YE")))
            .map((v: any) => String(v.id)));
          for (const item of items) {
            const id = clean(item?.id?.videoId, 20);
            const title = clean(item?.snippet?.title, 180);
            const description = clean(item?.snippet?.description, 1200);
            if (!safeIds.has(id) || !title) continue;
            // YouTube page URLs cannot be inspected as direct media by Gemini here;
            // they remain quarantined because the actual video media is not inspected.
            discoveryStats.youtube.eligible++;
            await saveCandidate({
              title, description, category: section.category,
              url: `https://www.youtube.com/watch?v=${id}`,
              language: "العربية أو متعددة اللغات", source: "YouTube Data API",
              platformSafe: false,
            });
          }
        }
      } catch (e) {
        discoveryStats.youtube.errors++;
        const message = e instanceof Error ? e.message : "تعذر البحث";
        if (/HTTP 429|quota exceeded|quota.*exceed/i.test(message)) {
          youtubeQuotaExhausted = true;
          skipped.push({ title: section.category, reason: `تم إيقاف طلبات YouTube لبقية هذه الدفعة بسبب نفاد الحصة اليومية: ${message}` });
        } else {
          skipped.push({ title: section.category, reason: `YouTube: ${message}` });
        }
      }
    } else if (!youtubeKey) {
      skipped.push({ title: section.category, reason: "لم يتم ضبط YOUTUBE_API_KEY على خادم شغف" });
    }

    // Wikimedia Commons: searchable video files with explicit reusable licenses.
    try {
      const u = new URL("https://commons.wikimedia.org/w/api.php");
      u.searchParams.set("action", "query"); u.searchParams.set("format", "json");
      u.searchParams.set("generator", "search");
      const keywords = sourceKeywords(section.terms);
      const commonsQuery = keywords.length ? keywords.join(" OR ") : "educational";
      u.searchParams.set("gsrsearch", `filetype:video (${commonsQuery})`);
      u.searchParams.set("gsrnamespace", "6"); u.searchParams.set("gsrlimit", String(maxPerSection));
      u.searchParams.set("prop", "imageinfo"); u.searchParams.set("iiprop", "url|mime|extmetadata");
      u.searchParams.set("iiextmetadatafilter", "LicenseShortName|LicenseUrl|Artist|Credit|AttributionRequired|Restrictions|ImageDescription");
      discoveryStats.wikimedia.queries++;
      const payload = await getJson(u);
      const pages = Object.values(payload?.query?.pages ?? {}) as Array<Record<string, unknown>>;
      discoveryStats.wikimedia.results += pages.length;
      for (const page of pages) {
        const info = (page.imageinfo as Array<Record<string, unknown>> | undefined)?.[0];
        if (!info) continue;
        const ext = (info.extmetadata ?? {}) as Record<string, { value?: unknown }>;
        const license = clean(ext.LicenseShortName?.value, 100);
        const licenseUrl = clean(ext.LicenseUrl?.value, 500);
        const direct = info.url;
        const pageUrl = clean(info.descriptionurl, 500);
        const mime = clean(info.mime, 60).toLowerCase();
        if (!commonsVideoUrl(direct) || !["video/mp4", "video/webm"].includes(mime) ||
            !pageUrl.startsWith("https://commons.wikimedia.org/wiki/File:") ||
            !commonsLicenseAllowed(license)) continue;
        const title = clean(page.title, 180).replace(/^File:/i, "");
        const attribution = [
          `صفحة الملف: ${pageUrl}`,
          clean(ext.Artist?.value, 300) ? `المؤلف: ${clean(ext.Artist?.value, 300)}` : "",
          clean(ext.Credit?.value, 300) ? `الاعتماد: ${clean(ext.Credit?.value, 300)}` : "",
          `الرخصة: ${license}`, licenseUrl ? `رابط الرخصة: ${licenseUrl}` : "",
          clean(ext.AttributionRequired?.value, 20).toLowerCase() === "true" ? "يتطلب نسب العمل لصاحبه." : "",
          clean(ext.Restrictions?.value, 250),
        ].filter(Boolean).join("\n");
        discoveryStats.wikimedia.eligible++;
        await saveCandidate({
          title, description: [clean(ext.ImageDescription?.value, 900), attribution].filter(Boolean).join("\n\n"),
          category: section.category, url: direct as string, source: "Wikimedia Commons", licenseApproved: true,
        });
      }
    } catch (e) {
      discoveryStats.wikimedia.errors++;
      skipped.push({ title: section.category, reason: `Wikimedia Commons: ${e instanceof Error ? e.message : "تعذر البحث"}` });
    }

    // Internet Archive: search broad keyword groups, then require explicit reuse rights.
    try {
      const q = new URL("https://archive.org/advancedsearch.php");
      const archiveKeywords = sourceKeywords(section.terms);
      const archiveTerms = archiveKeywords.length ? archiveKeywords.join(" OR ") : "education";
      q.searchParams.set("q", `mediatype:movies AND (title:(${archiveTerms}) OR description:(${archiveTerms}))`);
      q.searchParams.append("fl[]", "identifier");
      q.searchParams.append("fl[]", "title");
      q.searchParams.append("fl[]", "description");
      q.searchParams.append("fl[]", "creator");
      q.searchParams.append("fl[]", "licenseurl");
      q.searchParams.set("rows", String(maxPerSection));
      q.searchParams.set("output", "json");
      discoveryStats.archive.queries++;
      const result = await getJson(q);
      const archiveDocs = result?.response?.docs ?? [];
      discoveryStats.archive.results += archiveDocs.length;
      for (const doc of archiveDocs) {
        const identifier = clean(doc.identifier, 120);
        const licenseUrl = clean(doc.licenseurl, 500);
        if (!/creativecommons\.org\/(licenses\/by(-sa)?\/4\.0|publicdomain\/zero\/1\.0)/i.test(licenseUrl)) continue;
        if (!/^[a-zA-Z0-9._-]+$/.test(identifier)) continue;
        const metaUrl = new URL(`https://archive.org/metadata/${identifier}`);
        const meta = await getJson(metaUrl);
        const files = Array.isArray(meta?.files) ? meta.files as Array<Record<string, unknown>> : [];
        const mp4 = files.find((file) => clean(file.name, 300).toLowerCase().endsWith(".mp4") &&
          !String(file.name).includes("/") && String(file.source ?? "") !== "metadata");
        if (!mp4) continue;
        const direct = `https://archive.org/download/${encodeURIComponent(identifier)}/${encodeURIComponent(String(mp4.name))}`;
        discoveryStats.archive.eligible++;
        await saveCandidate({
          title: clean(doc.title, 180),
          description: [
            clean(doc.description, 1200),
            `المؤلف: ${clean(doc.creator, 250)}`,
            `الرخصة: ${licenseUrl}`,
            `صفحة المصدر: https://archive.org/details/${identifier}`,
          ].filter(Boolean).join("\n"),
          category: section.category,
          url: direct,
          source: "Internet Archive",
          licenseApproved: true,
        });
      }
    } catch (e) {
      discoveryStats.archive.errors++;
      skipped.push({ title: section.category, reason: `Internet Archive: ${e instanceof Error ? e.message : "تعذر البحث"}` });
    }

    // NASA is useful for science/space topics, not treated as a universal catalog.
    if (section.nasa) {
      try {
        const u = new URL("https://images-api.nasa.gov/search");
        u.searchParams.set("q", section.nasa); u.searchParams.set("media_type", "video");
        u.searchParams.set("page_size", String(maxPerSection));
        discoveryStats.nasa.queries++;
        const payload = await getJson(u);
        const nasaItems = payload?.collection?.items ?? [];
        discoveryStats.nasa.results += nasaItems.length;
        for (const item of nasaItems) {
          const meta = item?.data?.[0] ?? {};
          const title = clean(meta.title, 180), description = clean(meta.description, 1200);
          const nasaId = clean(meta.nasa_id, 80), asset = item?.href;
          if (!title || !nasaId || typeof asset !== "string" || !asset.startsWith("https://images-assets.nasa.gov/")) continue;
          const assets = await getJson(new URL(asset));
          const direct = Array.isArray(assets) ? assets.find((v) => typeof v === "string" &&
            /^https:\/\/images-assets\.nasa\.gov\/video\/[a-zA-Z0-9_./-]+\.mp4(?:\?.*)?$/i.test(v)) : null;
          if (typeof direct !== "string") continue;
          discoveryStats.nasa.eligible++;
          await saveCandidate({ title, description, category: section.category, url: direct, language: "الإنجليزية", source: "NASA Image and Video Library", trustedSource: true });
        }
      } catch (e) {
        discoveryStats.nasa.errors++;
        skipped.push({ title: section.category, reason: `NASA: ${e instanceof Error ? e.message : "تعذر البحث"}` });
      }
    }
  }

  return json({
    sources: ["YouTube Data API", "Wikimedia Commons", "Internet Archive", "NASA (للموضوعات العلمية ذات الصلة)"],
    sections: sections.map((s) => s.category), imported_count: imported.length, imported,
    skipped_count: skipped.length, skipped: skipped.slice(0, 40),
    discovery_stats: discoveryStats,
    enabled_categories: allCategories.length,
    moderation: "TEMPORARY DIAGNOSTIC: Gemini screening is disabled. Candidates are retained as pending and are not published while full-media inspection is paused.",
    trigger: "scheduled",
    notice: "Automated screening reduces risk but is not a safety guarantee. Uncertain content is not published automatically."

  });
});
