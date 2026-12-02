# Shaghaf V2 — isolated experimental rebuild

This directory contains the V2 implementation. The legacy app, default branch, old Supabase project, and release 22 remain untouched.

## Current experimental mode
- Arabic-first Flutter interface with live search and an in-app Android video player.
- Direct parallel search across Wikimedia Commons, Internet Archive, and NASA Image and Video Library.
- Public search interfaces; no API key or Supabase project is required by the mobile search path.
- Each source is isolated: one provider failing does not cancel results from the others.
- Content filtering, license gates, review queues, and administrator approval are disabled in this private test path.
- Results are direct MP4/WebM video media where the source exposes a direct file URL.

## Build and test the Android app
```sh
cd shaghaf_v2/app
flutter create --platforms=android --project-name shaghaf_app .
flutter pub get
flutter analyze --fatal-warnings
flutter test --reporter expanded
flutter build apk --release
```

GitHub Actions runs these checks and publishes the release APK as the artifact `shaghaf-v2-release-apk`.

## Current limitations
- A public API may return no matching videos for a particular query.
- Direct file availability and Android codec support vary by item.
- NASA and Internet Archive source APIs may change or apply fair-use rate limits.
- This internal test path is not a public child-safe release.

## Structure
- `app/`: Flutter client and player.
- `supabase/functions/shaghaf-discover-v2/`: retained standalone experimental server adapter; the mobile client currently searches public providers directly.
- `docs/`: architecture and experimental mode notes.
