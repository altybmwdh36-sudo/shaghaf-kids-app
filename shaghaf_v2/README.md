# Shaghaf V2 — isolated experimental rebuild

This directory is the V2 implementation. The legacy app, default branch, old Supabase project, and release 22 remain untouched.

## Current experimental mode
- Arabic-first Flutter interface with live search and an in-app Android video player.
- A new Edge Function named `shaghaf-discover-v2` searches Wikimedia Commons.
- Content moderation, candidate queues, and administrator approval are bypassed temporarily to isolate discovery and playback.
- Technical checks remain: HTTPS, direct media host, supported MP4/WebM MIME, bounded size, and reuse-license metadata.
- The experimental path is for private testing only and is not a public child-safe release.

## Configure the client
Build with:
```sh
flutter pub get
flutter analyze --fatal-infos
flutter test --reporter expanded
flutter build apk --release \
  --dart-define=SHAGHAF_DISCOVER_URL=https://YOUR_V2_PROJECT.supabase.co/functions/v1/shaghaf-discover-v2 \
  --dart-define=SUPABASE_ANON_KEY=YOUR_V2_PUBLIC_ANON_KEY
```
Do not use the legacy project's credentials. Create/configure a separate V2 Supabase project and deploy the new function before expecting search to work.

## Not yet complete
- The new Edge Function has not been deployed or tested against a live provider.
- No Android build or device playback test has been completed.
- Wikimedia Commons may return no matching files, and device codec support still needs real-device verification.
- Moderation and approval must be restored and tested before any public release.

## Structure
- `app/`: Flutter client and player.
- `supabase/functions/shaghaf-discover-v2/`: new temporary discovery endpoint.
- `supabase/migrations/`: database design artifacts; the old moderation schema is not called by the temporary feed.
- `docs/`: architecture and test/release gates.
