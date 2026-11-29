-- Defense in depth for Shaghaf member search and a useful-content-first feed.
-- This migration only changes the search function and adds a reusable query guard.

create or replace function public.shaghaf_is_blocked_search(p_query text)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
declare
  v_query text;
  v_term text;
  v_blocked text[] := array[
    'porn','porno','xxx','adult','sex','sexual','erotic','nude','nudes','naked',
    'sexy','seductive','lingerie','underwear','hentai','onlyfans',
    'اباحي','اباحيه','اباحيات','الاباحي','الاباحيه','جنس','الجنس','جنسي','الجنسي','جنسيه','الجنسيه',
    'مثير جنسيا','مثير جنسي','محتوى جنسي','مقاطع جنسيه','عري','العري','تعري','التعري','تعري كامل','صور عاريه','مقاطع عاريه','مشاهد اباحيه','افلام اباحيه','للكبار فقط',
    'محتوي للكبار','ايحاءات','ايحائي','اغراء','ملابس داخليه','ملابس مثيره',
    'صور فاضحه','مقاطع فاضحه','افلام للكبار','مشاهد ساخنه',
    'gore','graphic violence','beheading','torture','execution',
    'دموي','ذبح','تعذيب','اعدام','مشاهد عنف شديد',
    'scam','fraud','phishing','guaranteed profit','double your money',
    'free money','claim your prize','investment guaranteed','click this link',
    'احتيال','نصب','ربح مضمون','استثمار مضمون','ضاعف اموالك',
    'اربح المال بسرعه','ربح سريع','روابط مشبوهه','اضغط الرابط','ارسل بياناتك','كلمه المرور','بطاقه بنكيه',
    'جائزه مجانيه','اربح هاتف','علاج سحري'
  ];
begin
  v_query := lower(coalesce(p_query, ''));
  v_query := translate(v_query, 'أإآةى', 'اااهي');
  v_query := regexp_replace(v_query, '[ًٌٍَُِّْٰـ]', '', 'g');
  v_query := regexp_replace(v_query, '[[:space:]]+', ' ', 'g');
  v_query := ' ' || trim(v_query) || ' ';

  foreach v_term in array v_blocked loop
    v_term := lower(translate(v_term, 'أإآةى', 'اااهي'));
    v_term := regexp_replace(v_term, '[ًٌٍَُِّْٰـ]', '', 'g');
    v_term := regexp_replace(v_term, '[^a-z0-9ء-ي]+', ' ', 'g');
    v_term := trim(v_term);
    if position(' ' || v_term || ' ' in v_query) > 0 then
      return true;
    end if;
  end loop;
  return false;
end;
$$;

revoke all on function public.shaghaf_is_blocked_search(text) from public;
grant execute on function public.shaghaf_is_blocked_search(text) to anon, authenticated;

create or replace function public.search_published_videos(
  p_query text default '',
  p_category text default null,
  p_limit integer default 30,
  p_offset integer default 0
)
returns table (
  id uuid,
  title text,
  description text,
  category text,
  language text,
  video_url text,
  created_at timestamptz
)
language sql
stable
security invoker
set search_path = public
as $$
  select v.id, v.title, v.description, v.category, v.language, v.video_url, v.created_at
  from public.videos v
  where v.status = 'published'
    and not public.shaghaf_is_blocked_search(p_query)
    and not public.shaghaf_is_blocked_search(v.title || ' ' || v.description)
    and (p_category is null or v.category = p_category)
    and (
      coalesce(trim(p_query), '') = ''
      or v.title ilike '%' || trim(p_query) || '%'
      or v.description ilike '%' || trim(p_query) || '%'
      or v.category ilike '%' || trim(p_query) || '%'
    )
  order by
    case
      when v.category in ('القرآن الكريم','تحفيظ القرآن والتجويد','الدين والأخلاق','قصص الأنبياء والصالحين','قصص النساء والصالحات') then 0
      when v.category in ('التربية والقيم والأسرة','مهارات الحياة للفتيات','تعليم الأطفال والكرتون الهادف','الطبخ','الخياطة') then 1
      when v.category in ('التعليم والمعرفة','التحفيز والدراسة','المشاريع والابتكار','الاختراعات والهندسة','العلوم والاكتشاف') then 2
      when v.category in ('الأخبار اليومية الموثوقة','ترندات اليوم المفيدة') then 3
      when v.category in ('الفكاهة النظيفة','الطبيعة والوثائقيات') then 4
      else 4
    end,
    v.created_at desc
  limit greatest(1, least(coalesce(p_limit, 30), 50))
  offset greatest(coalesce(p_offset, 0), 0);
$$;

grant execute on function public.search_published_videos(text, text, integer, integer) to anon, authenticated;
