# Shaghaf V2 — clean rebuild

This directory is the isolated V2 implementation. The legacy application at the repository root is intentionally untouched.

## Product rules
- Arabic-first, accessible Flutter application for learning, discovery and creativity.
- No unreviewed third-party video is shown to children.
- Every media item must pass source validation, automated safety screening and an administrator approval state before publication.
- Search providers are adapters behind one typed contract; no provider-specific fields leak into the player.
- The player accepts only verified playable media descriptors, never arbitrary search URLs.
- Secrets remain server-side. The mobile app contains only the Supabase public/publishable key.

## Architecture boundaries
- `app/`: Flutter client.
- `supabase/`: database migrations and Edge Functions.
- `docs/`: architecture decisions, threat model and release gates.

## Delivery gates
1. Scaffold and static analysis.
2. Database schema and least-privilege RLS.
3. Provider adapters and URL validation tests.
4. Moderation queue and administrator approval.
5. Player compatibility tests with real, licensed sample media.
6. End-to-end smoke tests, then signed release APK.

No production credentials or existing Supabase project settings are changed by this V2 foundation.
