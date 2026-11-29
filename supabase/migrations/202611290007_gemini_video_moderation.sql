-- Audit metadata for conservative automated video screening.
alter table public.videos
  add column if not exists moderation_provider text,
  add column if not exists moderation_result jsonb,
  add column if not exists moderation_checked_at timestamptz;

comment on column public.videos.moderation_result is
  'Automated screening result for administrator review; never a guarantee of child safety.';
