-- Persist discovered free-source video metadata in Shaghaf.
-- Only the service role writes; app users can read active discovered entries.
create table if not exists public.shaghaf_discovered_videos (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text not null default '',
  category text not null default 'محتوى مفتوح',
  thumbnail_url text not null default '',
  video_url text not null unique,
  source_name text not null default 'مصدر مجاني',
  is_active boolean not null default true,
  first_discovered_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists shaghaf_discovered_videos_active_seen_idx
  on public.shaghaf_discovered_videos (is_active, last_seen_at desc);

alter table public.shaghaf_discovered_videos enable row level security;
drop policy if exists "active discovered videos are readable" on public.shaghaf_discovered_videos;
create policy "active discovered videos are readable"
  on public.shaghaf_discovered_videos for select to anon, authenticated
  using (is_active = true);

grant select on table public.shaghaf_discovered_videos to anon, authenticated;
