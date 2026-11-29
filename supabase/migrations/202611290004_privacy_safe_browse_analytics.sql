-- Privacy-preserving aggregate browsing analytics for Shaghaf.
create table if not exists public.shaghaf_browse_events (
  id bigint generated always as identity primary key,
  visitor_token_hash text not null check (length(visitor_token_hash) = 32),
  event_type text not null check (event_type in ('feed_open','search','category_browse')),
  category text not null default 'عام',
  event_day date not null default current_date,
  created_at timestamptz not null default now(),
  unique(visitor_token_hash, event_type, category, event_day)
);
alter table public.shaghaf_browse_events enable row level security;
drop policy if exists "admins read browse analytics" on public.shaghaf_browse_events;
create policy "admins read browse analytics" on public.shaghaf_browse_events
  for select to authenticated using (public.is_shaghaf_admin());
grant select on table public.shaghaf_browse_events to authenticated;

create or replace function public.record_shaghaf_browse_event(
  p_event_type text,
  p_category text,
  p_visitor_token uuid
) returns boolean
language plpgsql security definer set search_path = public
as $$
declare v_inserted integer;
begin
  if p_visitor_token is null
     or p_event_type not in ('feed_open','search','category_browse') then
    return false;
  end if;
  insert into public.shaghaf_browse_events(visitor_token_hash,event_type,category)
  values (
    md5(p_visitor_token::text),
    p_event_type,
    left(coalesce(nullif(trim(p_category),''),'عام'),120)
  )
  on conflict (visitor_token_hash,event_type,category,event_day) do nothing;
  get diagnostics v_inserted = row_count;
  return v_inserted = 1;
end;
$$;
revoke all on function public.record_shaghaf_browse_event(text,text,uuid) from public;
grant execute on function public.record_shaghaf_browse_event(text,text,uuid) to anon, authenticated;
