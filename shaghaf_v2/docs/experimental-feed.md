# Experimental feed (temporary)

The Flutter app searches three free public sources directly and in parallel: Wikimedia Commons, Internet Archive, and NASA Image and Video Library.

## Disabled in this test path
- Automated content classification and category filtering.
- License or attribution requirements as result-acceptance gates.
- Human review and administrator approval.
- Pending, approved, and rejected publication states.
- Provider host allowlists and WebM-only restrictions.

## Search and playback behavior
- Each provider is queried independently; a provider failure does not cancel the other results.
- The app accepts direct HTTPS video media with MP4/WebM formats exposed by the source.
- Playback depends on source availability and Android codec support.

## Scope
This is an internal engineering test only, not a public child-safe feed. Additional public sources can be integrated later through the same normalized provider contract.
