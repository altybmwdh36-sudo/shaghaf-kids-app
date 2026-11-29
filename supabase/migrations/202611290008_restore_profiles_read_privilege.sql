-- Restore the minimum table privilege required by the admin sign-in flow.
-- The existing RLS policy still restricts rows to the signed-in user's own
-- profile or profiles visible to an authenticated Shaghaf administrator.
grant select on table public.profiles to authenticated;
