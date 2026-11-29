-- Shaghaf free name-based registration: every successful join is a subscriber.
-- One row per installation; repeated launches update the existing row.
alter table public.subscribers
  add column if not exists device_token_hash text;

create unique index if not exists subscribers_device_token_hash_unique
  on public.subscribers(device_token_hash)
  where device_token_hash is not null;

create or replace function public.submit_shaghaf_join_request(
  p_display_name text,
  p_device_token uuid
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_subscriber_id uuid;
  v_token_hash text;
begin
  if p_device_token is null then
    raise exception 'A valid installation token is required';
  end if;

  if char_length(trim(coalesce(p_display_name, ''))) < 2
     or char_length(trim(p_display_name)) > 60 then
    raise exception 'Display name must contain 2 to 60 characters';
  end if;

  v_token_hash := md5(p_device_token::text);

  insert into public.subscribers(display_name, device_token_hash, last_seen_at)
  values (trim(p_display_name), v_token_hash, now())
  on conflict (device_token_hash) where device_token_hash is not null
  do update set
    display_name = excluded.display_name,
    last_seen_at = now()
  returning id into v_subscriber_id;

  return v_subscriber_id;
end;
$$;

revoke all on function public.submit_shaghaf_join_request(text, uuid) from public;
grant execute on function public.submit_shaghaf_join_request(text, uuid) to anon, authenticated;

-- The public counter continues to expose only the total, not subscriber details.
