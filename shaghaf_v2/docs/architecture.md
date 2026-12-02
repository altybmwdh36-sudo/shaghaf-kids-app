# Shaghaf V2 architecture

## Request path
Flutter client -> authenticated Supabase Edge Function -> provider adapters -> normalized candidate records -> validation -> automated moderation -> pending review -> administrator approval -> published feed -> player.

## Media contract
A candidate is not playable merely because it has a thumbnail or a URL. The server must record:
- canonical source/provider and source item identifier
- landing page URL and direct media URL as separate fields
- declared MIME type, detected media type, duration when available
- license/usage metadata and attribution
- validation status, moderation status, reviewer and timestamps

The client receives only approved published records with a server-issued playable descriptor. Unsupported, inaccessible, ambiguous, or non-direct URLs are rejected or opened as an external source only when explicitly allowed by product policy (default: reject).

## Security
- RLS denies public reads of pending/rejected content.
- Admin role is verified server-side; never trusted from client flags or local storage.
- Edge Functions validate JWT and input schemas, apply rate limits and bounded provider timeouts.
- Secrets are stored in Supabase secrets, never committed or embedded in APK.
- Audit log records moderation and publication changes.

## Reliability
- Per-provider timeout, circuit breaker and error classification.
- Cache normalized search responses; deduplicate by provider + source ID.
- Retry only transient errors with bounded backoff.
- Player state distinguishes invalid URL, unsupported codec/container, HTTP denial, timeout and decoder failure.
