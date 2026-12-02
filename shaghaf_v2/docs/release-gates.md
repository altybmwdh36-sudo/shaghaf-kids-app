# V2 release gates

A release is blocked unless all are true:
- Flutter analyze and unit/widget tests pass.
- Database migrations apply cleanly to a fresh test project.
- RLS tests prove anonymous users cannot read pending or rejected content.
- Admin approval tests prove only authorized administrators can publish.
- Provider adapter tests cover malformed JSON, empty URL, redirects, HTML landing pages, unsupported MIME types, timeouts and rate limits.
- Player tests cover supported MP4/HLS samples and graceful failure for unsupported sources.
- End-to-end test confirms a candidate cannot appear in the feed before moderation and approval.
- No API secret is present in source, build artifacts or client configuration.
- Build artifact is produced from the exact tested commit.
