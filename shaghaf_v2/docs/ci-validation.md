# V2 validation sequence

The CI workflow checks the Flutter client, unit/widget tests, Android debug compilation, and Deno type-checking of the new discovery function.

A successful CI run is necessary but not sufficient for the playback milestone. The live milestone also requires:
1. Deploying the new function to a separate V2 Supabase project.
2. Confirming that Wikimedia Commons returns actual WebM files for a test query.
3. Confirming direct-file HTTP 206 byte-range responses.
4. Installing the APK on the target Android device.
5. Playing a real result, pausing/resuming, and seeking without a platform source error.

No release APK should be presented as working until these checks are complete. The legacy branch, project and release 22 remain untouched.
