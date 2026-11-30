-- Disable all in-app administrator identities and permissions.
-- The project owner retains control through the Supabase project dashboard/service role.
create or replace function public.is_shaghaf_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select false;
$$;

comment on function public.is_shaghaf_admin() is
'In-app administrator access is disabled. Platform automation uses a server-only cron secret and service role.';
