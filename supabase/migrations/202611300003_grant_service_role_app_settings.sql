-- The Edge Function uses the Supabase service-role client for server-side discovery.
-- Explicit table/schema grants prevent permission-denied errors on projects where
-- app_settings was created with restricted default privileges.
grant usage on schema public to service_role;
grant select, insert, update, delete, references, trigger on table public.app_settings to service_role;
