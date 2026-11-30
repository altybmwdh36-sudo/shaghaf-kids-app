-- Private 24-hour cache for external free-media search responses.
-- Only the Edge Function service role can read or write this table.
create table if not exists public.free_media_search_cache (
  query_hash text primary key check (query_hash ~ '^[0-9a-f]{64}$'),
  query_text text not null,
  response_json jsonb not null,
  expires_at timestamptz not null,
  updated_at timestamptz not null default now()
);

create index if not exists free_media_search_cache_expires_at_idx
  on public.free_media_search_cache (expires_at);

alter table public.free_media_search_cache enable row level security;
revoke all on table public.free_media_search_cache from public, anon, authenticated;
grant all on table public.free_media_search_cache to service_role;
