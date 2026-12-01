-- Grant the machine-only discovery Edge Function permission to perform
-- the explicitly owner-requested one-time video inventory reset.
grant delete on table public.shaghaf_discovered_videos to service_role;
grant delete on table public.videos to service_role;
grant delete on table public.free_media_search_cache to service_role;
