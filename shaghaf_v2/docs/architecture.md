# Shaghaf V2 architecture

## Current temporary test request path
Flutter search UI -> `shaghaf-discover-v2` Edge Function -> Wikimedia Commons public API -> direct video URL metadata -> Android `video_player`.

## Disabled during this test
- Content classification and category filtering.
- License and attribution requirements as acceptance conditions.
- Human review, administrator approval, and pending/approved/rejected states.
- Provider-host allowlists, WebM-only restrictions, byte-range probes, and server-side file-size rejection.

## Remaining operational requirements
- The endpoint must be configured and deployed in a separate V2 Supabase project.
- The app needs its V2 function URL and public anon key at build time.
- Only video media results are returned because this is a video playback test.
- The player still requires a usable HTTPS media URL and a codec supported by the Android device.

## Scope
This is an internal engineering test, not a public child-safe release. The current discovery adapter searches Wikimedia Commons only; additional providers have not yet been integrated.

## Isolation
The V2 branch does not modify the legacy app, default branch, legacy Supabase project, or release 22.
