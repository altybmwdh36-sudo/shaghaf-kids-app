# Architecture decisions

1. Rebuild in an isolated V2 directory and branch; never overwrite the legacy app during development.
2. Do not assume every free source supports direct in-app playback.
3. Keep provider discovery separate from media playback.
4. Default publication policy is human approval after automated screening.
5. Prefer a small number of tested sources over many unreliable integrations.
6. The existing Supabase project is not modified until schema, backup and migration plan are reviewed.
