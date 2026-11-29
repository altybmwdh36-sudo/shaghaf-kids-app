-- Shaghaf membership requests and privacy-preserving video analytics.
-- Apply once in Supabase SQL Editor. Safe to re-run.
create table if not exists public.membership_requests (
  id uuid primary key default gen_random_uuid(),
  display_name text not null check (char_length(trim(display_name)) between 2 and 60),
  device_token_hash text not null unique check (length(device_token_hash) = 32),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id)
);
alter table public.membership_requests enable row level security;
drop policy if exists "admins manage membership requests" on public.membership_requests;
create policy "admins manage membership requests" on public.membership_requests
  for all to authenticated using (public.is_shaghaf_admin())
  with check (public.is_shaghaf_admin());
grant select on table public.membership_requests to authenticated;

create or replace function public.submit_shaghaf_join_request(
  p_display_name text,
  p_device_token uuid
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare v_id uuid;
begin
  if p_device_token is null then raise exception 'A valid installation token is required'; end if;
  if char_length(trim(coalesce(p_display_name,''))) < 2
     or char_length(trim(p_display_name)) > 60 then
    raise exception 'Display name must contain 2 to 60 characters';
  end if;
  insert into public.membership_requests(display_name, device_token_hash)
  values (trim(p_display_name), md5(p_device_token::text))
  on conflict (device_token_hash) do update
    set display_name = excluded.display_name
    where membership_requests.status = 'pending'
  returning id into v_id;
  if v_id is null then
    select id into v_id from public.membership_requests
    where device_token_hash = md5(p_device_token::text);
  end if;
  return v_id;
end;
$$;
revoke all on function public.submit_shaghaf_join_request(text, uuid) from public;
grant execute on function public.submit_shaghaf_join_request(text, uuid) to anon, authenticated;

create table if not exists public.shaghaf_video_views (
  id bigint generated always as identity primary key,
  content_key text not null check (length(content_key) = 32),
  viewer_token_hash text not null check (length(viewer_token_hash) = 32),
  viewed_on date not null default current_date,
  viewed_at timestamptz not null default now(),
  unique(content_key, viewer_token_hash, viewed_on)
);
alter table public.shaghaf_video_views enable row level security;
drop policy if exists "admins read shaghaf video views" on public.shaghaf_video_views;
create policy "admins read shaghaf video views" on public.shaghaf_video_views
  for select to authenticated using (public.is_shaghaf_admin());
grant select on table public.shaghaf_video_views to authenticated;

create or replace function public.record_shaghaf_video_view(
  p_content_url text,
  p_viewer_token uuid
) returns boolean
language plpgsql security definer set search_path = public
as $$
declare v_inserted integer;
begin
  if p_viewer_token is null or length(trim(coalesce(p_content_url,''))) < 8
     or length(p_content_url) > 2048 then
    return false;
  end if;
  if not exists (
    select 1 from public.videos
    where status = 'published' and video_url = p_content_url
  ) and p_content_url !~* '^https://(www[.]youtube[.]com|youtu[.]be)/' then
    return false;
  end if;
  insert into public.shaghaf_video_views(content_key, viewer_token_hash)
  values (md5(trim(p_content_url)), md5(p_viewer_token::text))
  on conflict (content_key, viewer_token_hash, viewed_on) do nothing;
  get diagnostics v_inserted = row_count;
  return v_inserted = 1;
end;
$$;
revoke all on function public.record_shaghaf_video_view(text, uuid) from public;
grant execute on function public.record_shaghaf_video_view(text, uuid) to anon, authenticated;

create or replace function public.approve_shaghaf_membership_request(p_request_id uuid)
returns void language plpgsql security definer set search_path = public
as $$
declare v_request public.membership_requests%rowtype;
begin
  if not public.is_shaghaf_admin() then raise exception 'Administrator access required'; end if;
  select * into v_request from public.membership_requests
    where id = p_request_id and status = 'pending' for update;
  if not found then raise exception 'Pending request not found'; end if;
  insert into public.subscribers(display_name)
    values (v_request.display_name);
  update public.membership_requests set status = 'approved',
    reviewed_at = now(), reviewed_by = auth.uid() where id = p_request_id;
end;
$$;
revoke all on function public.approve_shaghaf_membership_request(uuid) from public, anon;
grant execute on function public.approve_shaghaf_membership_request(uuid) to authenticated;

create or replace function public.reject_shaghaf_membership_request(p_request_id uuid)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_shaghaf_admin() then raise exception 'Administrator access required'; end if;
  update public.membership_requests set status = 'rejected',
    reviewed_at = now(), reviewed_by = auth.uid()
    where id = p_request_id and status = 'pending';
end;
$$;
revoke all on function public.reject_shaghaf_membership_request(uuid) from public, anon;
grant execute on function public.reject_shaghaf_membership_request(uuid) to authenticated;
