-- Restore the owner's administrator role without weakening RLS.
-- Only a confirmed Supabase Auth account with this exact email is promoted.
do $$
declare
  v_admin_id uuid;
begin
  select id into v_admin_id
  from auth.users
  where lower(email) = lower('altybmwdh36@gmail.com')
    and email_confirmed_at is not null
  limit 1;

  if v_admin_id is null then
    raise notice 'No confirmed Auth account found for the configured Shaghaf owner email; no role was changed.';
  else
    insert into public.profiles (id, role)
    values (v_admin_id, 'admin')
    on conflict (id) do update set role = 'admin';
  end if;
end
$$;

-- Keep the owner's own profile readable so the admin console can verify the role.
grant select on table public.profiles to authenticated;
