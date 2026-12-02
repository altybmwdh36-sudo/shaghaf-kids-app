-- Shaghaf V2: moderation-first media catalog.
create extension if not exists pgcrypto;

create table if not exists public.shaghaf_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.media_candidates (
  id uuid primary key default gen_random_uuid(),
  provider text not null check (length(provider) between 2 and 80),
  provider_item_id text not null,
  title text not null check (length(title) between 1 and 300),
  description text not null default '',
  landing_page_url text not null,
  direct_media_url text,
  detected_mime_type text,
  license_name text,
  attribution text,
  source_metadata jsonb not null default '{}'::jsonb,
  validation_status text not null default 'pending'
    check (validation_status in ('pending','valid','invalid')),
  moderation_status text not null default 'pending'
    check (moderation_status in ('pending','approved','rejected')),
  validation_error text,
  discovered_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  unique(provider, provider_item_id),
  check (landing_page_url ~ '^https://'),
  check (direct_media_url is null or direct_media_url ~ '^https://')
);

create table if not exists public.published_media (
  id uuid primary key default gen_random_uuid(),
  candidate_id uuid not null unique references public.media_candidates(id),
  title text not null,
  description text not null default '',
  provider text not null,
  landing_page_url text not null,
  playable_url text not null check (playable_url ~ '^https://'),
  mime_type text not null,
  license_name text,
  attribution text,
  published_at timestamptz not null default now(),
  is_active boolean not null default true
);

create table if not exists public.moderation_events (
  id bigint generated always as identity primary key,
  candidate_id uuid not null references public.media_candidates(id) on delete cascade,
  actor_id uuid references auth.users(id),
  action text not null check (action in ('approved','rejected','returned_for_review')),
  note text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists media_candidates_queue_idx
  on public.media_candidates(moderation_status, discovered_at desc);
create index if not exists published_media_feed_idx
  on public.published_media(is_active, published_at desc);

create or replace function public.is_shaghaf_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.shaghaf_admins a
    where a.user_id = (select auth.uid())
  );
$$;

alter table public.shaghaf_admins enable row level security;
alter table public.media_candidates enable row level security;
alter table public.published_media enable row level security;
alter table public.moderation_events enable row level security;

-- Admin identity is managed by the project owner through trusted SQL only.
create policy "admins can read admin roster"
on public.shaghaf_admins for select to authenticated
using (public.is_shaghaf_admin());

create policy "admins manage candidates"
on public.media_candidates for all to authenticated
using (public.is_shaghaf_admin())
with check (public.is_shaghaf_admin());

create policy "public reads active approved media"
on public.published_media for select to anon, authenticated
using (is_active = true);

create policy "admins manage published media"
on public.published_media for all to authenticated
using (public.is_shaghaf_admin())
with check (public.is_shaghaf_admin());

create policy "admins read moderation events"
on public.moderation_events for select to authenticated
using (public.is_shaghaf_admin());

create policy "admins write moderation events"
on public.moderation_events for insert to authenticated
with check (public.is_shaghaf_admin() and actor_id = (select auth.uid()));

revoke all on public.shaghaf_admins, public.media_candidates,
  public.published_media, public.moderation_events from anon, authenticated;
grant select on public.published_media to anon, authenticated;
grant select on public.shaghaf_admins, public.media_candidates,
  public.moderation_events to authenticated;
-- Published rows are created only by the approval function; do not grant
-- direct client writes, even to admins, which could bypass the review gate.
grant insert, update, delete on public.media_candidates to authenticated;
grant insert on public.moderation_events to authenticated;

create or replace function public.approve_media_candidate(
  p_candidate_id uuid,
  p_mime_type text,
  p_note text default ''
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_candidate public.media_candidates%rowtype;
  v_published_id uuid;
  v_actor uuid := auth.uid();
begin
  if v_actor is null or not public.is_shaghaf_admin() then
    raise exception 'administrator_required' using errcode = '42501';
  end if;

  if lower(p_mime_type) not in ('video/mp4', 'application/vnd.apple.mpegurl',
                                'application/x-mpegurl', 'video/webm') then
    raise exception 'unsupported_media_type' using errcode = '22023';
  end if;

  select * into v_candidate
  from public.media_candidates
  where id = p_candidate_id
  for update;

  if not found then
    raise exception 'candidate_not_found' using errcode = 'P0002';
  end if;

  if v_candidate.validation_status <> 'valid'
     or v_candidate.moderation_status <> 'pending'
     or v_candidate.direct_media_url is null
     or v_candidate.direct_media_url = v_candidate.landing_page_url
     or nullif(trim(v_candidate.license_name), '') is null then
    raise exception 'candidate_not_ready_for_approval' using errcode = '22023';
  end if;

  insert into public.published_media (
    candidate_id, title, description, provider, landing_page_url,
    playable_url, mime_type, license_name, attribution
  ) values (
    v_candidate.id, v_candidate.title, v_candidate.description,
    v_candidate.provider, v_candidate.landing_page_url,
    v_candidate.direct_media_url, lower(p_mime_type),
    v_candidate.license_name, v_candidate.attribution
  ) returning id into v_published_id;

  update public.media_candidates
  set moderation_status = 'approved', reviewed_by = v_actor,
      reviewed_at = now()
  where id = p_candidate_id;

  insert into public.moderation_events(candidate_id, actor_id, action, note)
  values (p_candidate_id, v_actor, 'approved', coalesce(p_note, ''));

  return v_published_id;
end;
$$;

revoke all on function public.approve_media_candidate(uuid, text, text) from public, anon;
grant execute on function public.approve_media_candidate(uuid, text, text) to authenticated;
