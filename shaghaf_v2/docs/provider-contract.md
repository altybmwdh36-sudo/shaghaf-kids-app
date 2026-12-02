# Provider adapter contract

## Non-negotiable separation

A provider adapter discovers a source item and returns metadata only. Its result is
not a playable-media descriptor. A landing page is never passed to the video player.

## Required candidate fields

- Stable provider identifier and provider item identifier.
- Non-empty title and canonical HTTPS landing page.
- Description where available.
- License identifier and attribution where required by the source terms.
- Original source metadata needed for later rights review.

## Server-side validation gate

Before a candidate can enter the human review queue, the server must independently:

1. Resolve the provider item using that provider's documented interface.
2. Verify the source's current usage terms and item-specific license.
3. Resolve the media URL without accepting arbitrary client-supplied URLs.
4. Check HTTPS, redirects, response status, detected content type and byte-range behavior.
5. Reject HTML pages, login walls, expiring signatures that cannot be refreshed safely,
   unsupported codecs/containers, and URLs that resolve to a different unrelated host.
6. Store the validation result and evidence with a timestamp.

The Flutter source contract performs only basic metadata validation. It is not a
security boundary and cannot establish copyright permission or actual playback.

## Publication gate

Only the server-side approval function may create a published row. The candidate
must have passed server validation and have a recorded license. A human administrator
then reviews the content and its rights before approval. The app reads active
published rows only.

## Provider onboarding checklist

No provider is enabled until its terms, API stability, item-level license metadata,
direct-media behavior, redirect behavior, MIME detection, codec compatibility,
attribution requirements, rate limits and Android playback have all been tested.
