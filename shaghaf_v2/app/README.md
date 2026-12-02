# Shaghaf V2 Flutter client

This isolated Flutter client currently runs the temporary playback-first test flow.

## Current implementation
- Arabic-first search interface.
- Calls only the new `shaghaf-discover-v2` Edge Function.
- Displays normalized Wikimedia Commons results.
- Plays direct video media through Android `video_player`.
- Includes a seek bar so byte-range playback can be exercised.
- Moderation, review queues and administrator approval are bypassed in this private test mode.
- No provider host allowlist, WebM-only MIME list, or license gate is applied. The player still requires HTTPS video media.

## Configure
Pass the separate V2 function URL and its public anon JWT key as Dart defines:
```sh
flutter create --platforms=android --project-name shaghaf_app .
flutter pub get
flutter analyze --fatal-infos
flutter test --reporter expanded
```

For a release build, supply:
```sh
--dart-define=SHAGHAF_DISCOVER_URL=https://YOUR_V2_PROJECT.supabase.co/functions/v1/shaghaf-discover-v2
--dart-define=SUPABASE_ANON_KEY=YOUR_V2_ANON_JWT_KEY
```

Never embed a service-role key. Do not use the legacy Supabase project credentials.

## Not yet verified
The Edge Function is not deployed, CI has not reported a run, Flutter analysis/tests have not been executed in this environment, and no APK or real-device playback test exists yet. This is not a public child-safe release.
