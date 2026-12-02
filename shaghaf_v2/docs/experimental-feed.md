# Experimental feed (temporary)

This mode deliberately bypasses the candidate queue, content moderation, and administrator approval so that source discovery and Android playback can be tested independently.

## Still enforced
- HTTPS and the expected Wikimedia upload host.
- Direct media response rather than a landing-page URL.
- Video MIME metadata is retained; the client is not restricted to WebM.
- Network timeout and direct byte-range response validation.
- License and attribution are metadata only; neither is a discovery gate.

These are transport, playback, and basic rights checks, not the content moderation workflow.

## Deliberately disabled
- Automated content classification.
- Human review and administrator approval.
- Pending/approved/rejected publication states.

## Scope
The endpoint is an experimental test path and must not be treated as a public child-safe production feed. Keep it restricted to internal testing. Once playback is confirmed, replace this mode with the separately designed moderation and approval pipeline before public release.

## Provider limitation
The first adapter is Wikimedia Commons only. Search results are not guaranteed to exist, to be available in every region, or to play on every Android decoder. The endpoint checks direct HTTPS media delivery; actual device playback must still be tested in the Flutter player.
