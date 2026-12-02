# V2 release gates

## Temporary engineering-test gate
- Flutter analyze and unit/widget tests pass.
- Deno type-check passes for the new Edge Function.
- Search returns actual source items with separate landing and direct-media URLs.
- Server confirms HTTPS, expected host, MP4/WebM MIME, byte-range support, bounded size and reuse-license metadata.
- At least one real result is tested on the target Android device; normal playback and seeking are verified.
- Build artifact, if produced, is tied to the exact tested commit and V2 backend configuration.

## Public release gate — not yet enabled
A public child-facing release remains blocked until:
- Content-safety screening is restored and tested.
- Administrator review and approval are restored and tested.
- RLS and authorization tests prove pending/rejected items cannot be publicly read.
- Source terms, licenses and attribution are reviewed.
- Unsupported, malformed, expired, inaccessible and non-direct media fail safely.
- No service-role or other secret key is present in the APK.
