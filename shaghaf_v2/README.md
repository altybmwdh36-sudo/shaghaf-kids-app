# Shaghaf V2 — isolated experimental rebuild

This directory is the V2 implementation. The legacy app, default branch, old Supabase project, and release 22 remain untouched.

## Current experimental mode
- Arabic-first Flutter interface with live search and an in-app Android video player.
- A new Edge Function named `shaghaf-discover-v2` searches Wikimedia Commons.
- Content filtering, license gates, review queues, and administrator approval are disabled in the internal test path.
- Provider host allowlists, WebM-only restrictions, byte-range probes, and file-size rejection are removed. The player still needs a usable HTTPS video URL.
- The experimental path is for private testing only and is not a public child-safe release.

## Deploy the test endpoint
Use a separate V2 Supabase project. Do not use the legacy project:
```sh
supabase functions deploy shaghaf-discover-v2 --project-ref YOUR_V2_PROJECT_REF
```

## Build and test the Android app
```sh
cd shaghaf_v2/app
flutter create --platforms=android --project-name shaghaf_app .
flutter pub get
flutter analyze --fatal-infos
flutter test --reporter expanded
flutter build apk --release \
  --dart-define=SHAGHAF_DISCOVER_URL=https://YOUR_V2_PROJECT.supabase.co/functions/v1/shaghaf-discover-v2 \
  --dart-define=SUPABASE_ANON_KEY=YOUR_V2_ANON_JWT_KEY
```
The client needs the V2 function URL and that V2 project's public anon JWT key at build time. Never embed a service-role key.

## Not yet complete
- The Edge Function has not been deployed or tested against a live provider.
- No Android build or device playback test has been completed.
- Current source integration is Wikimedia Commons only; Android codec support still needs real-device verification.
- This internal test path is not suitable for public release.

## Structure
- `app/`: Flutter client and player.
- `supabase/functions/shaghaf-discover-v2/`: temporary direct-discovery endpoint.
- `supabase/migrations/`: future moderation schema only; it is not used by the experimental feed.
- `docs/`: architecture, provider contract and release gates.
