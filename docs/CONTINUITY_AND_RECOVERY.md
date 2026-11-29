# Shaghaf continuity and recovery plan

## Objective
Keep the Android app usable during provider outages and make recovery possible without depending on a single external company. This is a resilience plan, not a promise of zero downtime or ten years of free hosting.

## Implemented in the app
- The first Flutter frame does not wait for Supabase initialization.
- The media feed stores a bounded on-device cache (up to 80 previously published video metadata records).
- When the backend is unavailable, the app attempts to show cached published entries rather than an empty error-only screen.
- The cache contains metadata and URLs, not video files. Playback still depends on the original media host and an internet connection.
- Only results returned by the published-only RPC/table query are cached. Pending and blocked rows are never requested for member cache.

## Free monitoring
The workflow `.github/workflows/monitor-shaghaf-backend.yml` checks the Supabase REST gateway every six hours and retries transient failures. GitHub scheduled workflows can be delayed or disabled and are not a 24/7 monitoring guarantee. Configure GitHub notification preferences to receive failed-workflow alerts. The workflow requires the existing repository Actions secret `SUPABASE_ANON_KEY`; never put a service-role key in the app or workflow.

## Recovery rules
1. If Supabase is temporarily down, leave the app running; cached feed metadata can remain visible. Do not disable RLS or make pending videos public to restore service.
2. If a video host fails, treat that video as unavailable and rely on other independently hosted, properly licensed sources. Never mirror copyrighted content without permission.
3. If Gemini or another moderation provider fails, pause automatic publication and queue candidates for administrator review. Previously published content remains readable.
4. Keep the repository as the source of truth for app and SQL migrations. Keep a dated copy of the database schema and export important database records regularly.
5. Before any schema migration, test it on a separate project or staging database when available; keep migrations additive and reversible where practical.
6. Keep all provider secrets server-side. Rotate a leaked key, update the relevant secret, and redeploy only the affected Edge Function.
7. Review provider free-tier quotas, inactivity/pause policies, storage, egress, API terms, and media licenses at least quarterly. A free tier can change or be discontinued at any time.

## Manual recovery checklist
- Confirm the Supabase project is active and its dashboard reports healthy.
- Confirm the `videos` table and `search_published_videos` RPC exist and the published-only RLS policy is intact.
- Confirm Edge Functions are deployed and their required secrets are present.
- Run the backend availability workflow manually from GitHub Actions.
- Install the latest successful APK on a real Android device and test app launch, cached feed, online refresh, search, and playback.
- Review administrator pending queue before enabling any automatic publishing again.

## Scaling and the ten-year goal
The current free stack is suitable for controlled testing, not a guaranteed ten-year high-traffic service. Supabase free quotas, GitHub Actions quotas, third-party API limits, and video bandwidth can be exhausted as usage grows. Before a large public launch, estimate active users, video delivery bandwidth, database size, backup/restore time, and provider costs. Introduce a paid provider only after the project owner approves it and the project has a sustainable revenue plan.
