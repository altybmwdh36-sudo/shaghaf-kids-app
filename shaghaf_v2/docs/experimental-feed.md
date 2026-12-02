# Experimental feed (temporary)

This test path intentionally removes content filtering and administrator workflow so search and playback can be tested independently.

## Disabled
- Automated content classification and category filtering.
- License or attribution requirements as result-acceptance gates.
- Human review and administrator approval.
- Pending, approved, and rejected publication states.
- Wikimedia host allowlists, WebM-only restrictions, byte-range probes, and file-size rejection.

## Remaining playback requirements
- Search returns video media entries, not image entries.
- The app expects a usable HTTPS media URL and video MIME metadata.
- Actual playback depends on source availability and Android codec support.

## Scope
This is an internal engineering test only, not a public child-safe feed. Current source integration is Wikimedia Commons only; other providers are not yet connected.
