# Provider adapter contract

## Temporary V2 test path

The current test adapter searches Wikimedia Commons and returns normalized direct-media descriptors. Content moderation, the human review queue and administrator approval are deliberately bypassed until discovery and playback are proven.

The endpoint still performs technical and rights checks: HTTPS, expected media host, direct media response, MP4/WebM MIME, HTTP byte-range support, bounded file size, and item-level reuse-license metadata. These checks are not content moderation.

## Media descriptor requirements

- Stable provider and item identifiers.
- Separate canonical landing page and direct media URL.
- Supported MIME type and bounded file size.
- Item-specific reuse license and attribution metadata.
- Actual HTTP byte-range response, not merely a thumbnail or successful search result.

The Flutter client repeats basic URL and MIME checks, but server validation is authoritative. Neither MIME metadata nor byte-range support proves that a codec will play on every Android device.

## Future provider onboarding

Before enabling another provider, verify its documented API, terms, item-level license, direct-media behavior, redirects, range support, MIME, codec compatibility, attribution requirements, rate limits and Android playback.

## Release restriction

The temporary feed is for private engineering tests only. Restore content-safety screening and administrator approval before any public child-facing release.
