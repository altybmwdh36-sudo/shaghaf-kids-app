-- Owner-requested one-time removal of all previously stored Shaghaf video inventory.
-- This intentionally clears published, pending, draft and blocked rows, plus discovered
-- feed inventory and cached search payloads. It does not disable live provider search.
delete from public.videos;
delete from public.shaghaf_discovered_videos;
delete from public.free_media_search_cache;
