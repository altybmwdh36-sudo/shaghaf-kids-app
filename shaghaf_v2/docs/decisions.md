# Architecture decisions

1. Rebuild in an isolated V2 directory and branch; never overwrite the legacy app during development.
2. Do not assume every free source supports direct in-app playback.
3. Keep provider discovery separate from media playback.
4. Temporarily bypass content moderation and administrator approval only in the private V2 test path, as requested, to isolate search and playback.
5. Keep technical transport and reuse-rights checks active during testing.
6. Do not reuse the legacy `free-media-search` or `youtube-search` functions.
7. Restore content-safety screening and administrator approval before any public child-facing release.
8. The existing Supabase project is not modified; V2 requires a separate project.
