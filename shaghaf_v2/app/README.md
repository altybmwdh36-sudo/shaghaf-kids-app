# Shaghaf V2 app foundation

This directory contains the isolated Flutter client foundation.

## Current boundaries

- Arabic-first shell and safe empty feed.
- Provider-neutral source discovery contract in `lib/sources/source_contract.dart`.
- A source adapter returns metadata candidates only. It does not return a trusted playable URL.
- The trusted playable descriptor is accepted separately by `lib/media/playable_media.dart`.
- Provider failures are isolated; malformed candidates are discarded.
- No legacy search endpoint or legacy Supabase project is used by this V2 foundation.

## Local verification

Run from this directory with Flutter stable and Dart SDK 3.4 or later:

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
```

## Not implemented yet

No live provider adapters, Supabase client, Edge Function, moderation UI,
authentication, or video player is wired into this shell. Do not treat this
foundation as a releasable APK.
