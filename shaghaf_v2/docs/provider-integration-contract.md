# Provider integration contract

No provider is approved merely because it offers free search or a public API.
Each adapter must pass this checklist before it can be enabled:

1. **Rights:** document the exact license for each returned item, required attribution, reuse limits, and any child-directed restrictions. Missing or ambiguous rights metadata means reject.
2. **Identity:** retain provider ID and stable source item ID for deduplication and takedown.
3. **Two URLs:** keep the source landing page separate from a direct media URL. A web page, embed page, thumbnail, or redirector is never a player URL.
4. **Probe:** server-side request with bounded timeout; inspect final URL after redirects, HTTP status, content type, and a small byte-range response. Reject HTML, login walls, expired signatures, and unsupported formats.
5. **Playback:** test the actual media on the Android player using a licensed sample. A successful search or HEAD response is not proof of playback.
6. **Safety:** automated screening is a pre-filter, not final approval. All items remain pending until an authorized human reviewer approves them.
7. **Operations:** rate limits, cache, deduplication, provider-specific error codes, monitoring, and a kill switch are mandatory.

## Normalized lifecycle

discovered -> rights_checked -> media_probed -> safety_screened -> pending_review -> approved -> published

Any failed gate moves the candidate to rejected with a reason code. Rejected and pending records are never returned by the public feed.

## Adapter isolation

Every source has its own adapter, tests, timeout, and configuration. The app and player know only the normalized contract. Provider-specific response fields must not cross the adapter boundary.

## Initial source evaluation

Potential sources may be researched independently (for example, Wikimedia Commons, Internet Archive, NASA, Library of Congress, or individual PeerTube instances). None is pre-approved. Licensing varies by item, and a provider's web page is not evidence of direct Android playback. No source should be integrated until a representative item passes all gates above.
