-- Public aggregate only: expose the number of approved subscribers, never their records.
create or replace function public.get_shaghaf_subscriber_count()
returns bigint
language sql
stable
security definer
set search_path = public
as $$
  select count(*)::bigint from public.subscribers;
$$;

revoke all on function public.get_shaghaf_subscriber_count() from public;
grant execute on function public.get_shaghaf_subscriber_count() to anon, authenticated;
