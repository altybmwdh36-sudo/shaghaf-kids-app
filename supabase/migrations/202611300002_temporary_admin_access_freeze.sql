-- Temporarily suspend all Shaghaf administrator privileges without changing roles.
-- To restore later, set frozen=false for this key and redeploy the Edge Functions.
insert into public.app_settings(key, value, updated_at)
values ('admin_access_control', jsonb_build_object('frozen', true), now())
on conflict (key) do update
set value = jsonb_set(coalesce(public.app_settings.value, '{}'::jsonb), '{frozen}', 'true'::jsonb, true),
    updated_at = now();

create or replace function public.is_shaghaf_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    exists (
      select 1
      from public.profiles p
      where p.id = auth.uid()
        and p.role = 'admin'
    )
    and not coalesce(
      (
        select (s.value ->> 'frozen')::boolean
        from public.app_settings s
        where s.key = 'admin_access_control'
      ),
      false
    );
$$;

comment on function public.is_shaghaf_admin() is
'Returns true only for admin profiles while the temporary admin-access freeze is off.';
