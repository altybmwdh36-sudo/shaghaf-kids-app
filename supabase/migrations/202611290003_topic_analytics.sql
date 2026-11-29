-- Topic-level analytics for Shaghaf. Safe to re-run.
alter table public.shaghaf_video_views
  add column if not exists category text not null default 'غير مصنف';

create index if not exists shaghaf_video_views_category_date_idx
  on public.shaghaf_video_views(category, viewed_on desc);

create or replace function public.record_shaghaf_video_view(
  p_content_url text,
  p_viewer_token uuid,
  p_category text default 'غير مصنف'
) returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_inserted integer;
  v_category text := left(coalesce(nullif(trim(p_category), ''), 'غير مصنف'), 120);
begin
  if p_viewer_token is null or length(trim(coalesce(p_content_url,''))) < 8
     or length(p_content_url) > 2048 then
    return false;
  end if;
  if not exists (
    select 1 from public.videos
    where status = 'published' and video_url = p_content_url
  ) and p_content_url !~* '^https://(www[.]youtube[.]com|youtu[.]be)/' then
    return false;
  end if;
  insert into public.shaghaf_video_views(content_key, viewer_token_hash, category)
  values (md5(trim(p_content_url)), md5(p_viewer_token::text), v_category)
  on conflict (content_key, viewer_token_hash, viewed_on) do nothing;
  get diagnostics v_inserted = row_count;
  return v_inserted = 1;
end;
$$;

revoke all on function public.record_shaghaf_video_view(text, uuid, text) from public;
grant execute on function public.record_shaghaf_video_view(text, uuid, text) to anon, authenticated;
