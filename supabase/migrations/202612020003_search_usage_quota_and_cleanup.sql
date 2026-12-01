-- Search quota, cache-hit and per-provider usage accounting for Shaghaf.
-- No raw client IP is stored; the Edge Function stores a salted SHA-256 hash only.
create table if not exists public.shaghaf_search_usage (
  id uuid primary key default gen_random_uuid(),
  client_hash text not null check (client_hash ~ '^[0-9a-f]{64}$'),
  query_hash text not null check (query_hash ~ '^[0-9a-f]{64}$'),
  cache_hit boolean not null default false,
  source_diagnostics jsonb not null default '[]'::jsonb,
  result_count integer not null default 0 check (result_count >= 0),
  status text not null default 'started' check (status in ('started','completed','cache_hit','rate_limited')),
  created_at timestamptz not null default now(),
  completed_at timestamptz
);
create index if not exists shaghaf_search_usage_client_day_idx
  on public.shaghaf_search_usage (client_hash, created_at desc);
create index if not exists shaghaf_search_usage_created_idx
  on public.shaghaf_search_usage (created_at desc);

alter table public.shaghaf_search_usage enable row level security;
revoke all on public.shaghaf_search_usage from public, anon, authenticated;
grant all on public.shaghaf_search_usage to service_role;

create or replace function public.shaghaf_begin_search(
  p_client_hash text,
  p_query_hash text,
  p_daily_limit integer default 120
)
returns table(allowed boolean, request_id uuid, requests_today integer)
language plpgsql
security definer
set search_path = public
as $$
declare
  used_count integer;
  permitted boolean;
  new_id uuid := gen_random_uuid();
  safe_limit integer := least(greatest(coalesce(p_daily_limit, 120), 1), 120);
begin
  if p_client_hash !~ '^[0-9a-f]{64}$' or p_query_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'Invalid Shaghaf search accounting hash';
  end if;
  perform pg_advisory_xact_lock(hashtext(p_client_hash));
  select count(*)::integer into used_count
    from public.shaghaf_search_usage
    where client_hash = p_client_hash
      and created_at >= date_trunc('day', now())
      and status <> 'rate_limited';
  permitted := used_count < safe_limit;
  insert into public.shaghaf_search_usage (id, client_hash, query_hash, status)
    values (new_id, p_client_hash, p_query_hash,
      case when permitted then 'started' else 'rate_limited' end);
  return query select permitted, new_id, used_count + case when permitted then 1 else 0 end;
end;
$$;
revoke all on function public.shaghaf_begin_search(text, text, integer) from public, anon, authenticated;
grant execute on function public.shaghaf_begin_search(text, text, integer) to service_role;

create or replace view public.shaghaf_search_usage_daily_summary as
select
  date_trunc('day', created_at)::date as usage_day,
  count(*) filter (where status <> 'rate_limited')::integer as counted_requests,
  count(*) filter (where cache_hit)::integer as cache_hits,
  count(*) filter (where status = 'completed')::integer as live_provider_searches,
  count(*) filter (where status = 'rate_limited')::integer as rate_limited_requests,
  coalesce(sum(result_count), 0)::bigint as returned_results
from public.shaghaf_search_usage
group by date_trunc('day', created_at)::date;

create or replace view public.shaghaf_search_usage_source_daily as
select
  date_trunc('day', u.created_at)::date as usage_day,
  s.value->>'source' as source_name,
  count(*)::integer as provider_searches,
  coalesce(sum((s.value->>'results')::integer), 0)::bigint as returned_results,
  count(*) filter (where s.value->>'status' = 'error')::integer as failed_searches,
  count(*) filter (where s.value->>'status' = 'disabled')::integer as disabled_searches
from public.shaghaf_search_usage u
cross join lateral jsonb_array_elements(u.source_diagnostics) as s(value)
where u.cache_hit = false and u.status = 'completed'
group by date_trunc('day', u.created_at)::date, s.value->>'source';

revoke all on public.shaghaf_search_usage_daily_summary from public, anon, authenticated;
revoke all on public.shaghaf_search_usage_source_daily from public, anon, authenticated;
grant select on public.shaghaf_search_usage_daily_summary to service_role;
grant select on public.shaghaf_search_usage_source_daily to service_role;

-- Ensure the owner-authorized one-time inventory cleanup can run through the
-- machine-only Edge Function without granting delete rights to app users.
grant delete on table public.shaghaf_discovered_videos to service_role;
grant delete on table public.videos to service_role;
grant delete on table public.free_media_search_cache to service_role;
