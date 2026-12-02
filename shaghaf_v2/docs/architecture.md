# Shaghaf V2 architecture

## Current mobile request path
Flutter search UI -> parallel public API calls -> Wikimedia Commons + Internet Archive + NASA Image and Video Library -> normalized video results -> Android `video_player`.

The three providers are called independently. A provider error is isolated and does not discard results from the other providers. The mobile search path does not depend on Supabase or a private API key.

## Test-mode behavior
- Content classification and category filtering are disabled.
- License and attribution metadata are not acceptance gates.
- Human review and administrator approval are not part of this test path.
- Provider host allowlists and WebM-only restrictions are absent.
- Only direct video media is passed to the player; actual codec support depends on Android.

## Scope and limitations
This is an internal engineering test, not a public child-safe feed. Provider availability, API rate limits, file availability, and Android codec support can affect results and playback.

## Isolation
The V2 branch does not modify the legacy app, default branch, legacy Supabase project, or release 22.
