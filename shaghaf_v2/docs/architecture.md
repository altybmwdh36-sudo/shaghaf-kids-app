# Shaghaf V2 architecture

## Current temporary test request path
Flutter search UI -> new `shaghaf-discover-v2` Edge Function -> Wikimedia Commons API -> direct file inspection -> normalized result -> Android video_player.

The temporary path bypasses the moderation queue, content classification, and administrator approval. It does not call the old `free-media-search` or `youtube-search` functions.

## Technical checks still required
- Query and result limits, timeouts, and provider isolation.
- HTTPS URLs on the expected media host.
- A direct HTTPS media response rather than a landing page.
- Network timeouts and valid direct-media byte-range response.
- Real Android playback testing; server MIME validation alone does not prove codec compatibility.

## Temporary-mode restriction
This mode is for private engineering tests only. It is not a public child-safe feed. Restore a separately tested content-safety and administrator-approval workflow before public release.

## Isolation
The V2 branch does not modify the legacy app, default branch, legacy Supabase project, or release 22.
