# Shaghaf V2 Flutter client

The Flutter client searches public video providers directly; it does not require a Supabase URL, anon key, or API key for discovery.

## Search providers
- Wikimedia Commons public API.
- Internet Archive Advanced Search and item metadata API.
- NASA Image and Video Library API.

The providers are queried independently in parallel. A failure at one provider does not discard successful results from another. Search results are normalized into a common video descriptor and passed to Android `video_player`.

## Build
```sh
flutter create --platforms=android --project-name shaghaf_app .
flutter pub get
flutter analyze --fatal-warnings
flutter test --reporter expanded
flutter build apk --release
```

GitHub Actions uploads the release APK as `shaghaf-v2-release-apk`.

## Not yet verified
A successful CI build does not replace testing search and playback on the target Android device. Some direct files may be unavailable or use codecs unsupported by the device. This internal test path is not a public child-safe release.
