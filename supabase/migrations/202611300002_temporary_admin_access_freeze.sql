-- Restore administrator access so reviewed video candidates can be approved again.
-- Keep the control row, but explicitly disable the temporary freeze.
insert into public.app_settings(key, value, updated_at)
values ('admin_access_control', jsonb_build_object('frozen', false), now())
on conflict (key) do update
set value = jsonb_set(coalesce(public.app_settings.value, '{}'::jsonb), '{frozen}', 'false'::jsonb, true),
    updated_at = now();

create or replace function public.is_shaghaf_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'admin'
  );
$$;

comment on function public.is_shaghaf_admin() is
'Returns true for Shaghaf profiles whose role is admin.';
