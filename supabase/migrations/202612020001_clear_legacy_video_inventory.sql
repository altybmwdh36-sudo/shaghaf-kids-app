-- One-time reset requested by the project owner on 2026-12-02.
-- Remove every stored video row, including pending/held and published inventory,
-- discovered external entries, and provider response cache. Preserve member,
-- profile, notes, and aggregate browsing analytics data.
delete from public.shaghaf_discovered_videos;
delete from public.videos;
delete from public.free_media_search_cache;
