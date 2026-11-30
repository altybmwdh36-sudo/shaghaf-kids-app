-- Remove the extra administrator discovery-category configuration.
-- Keep the built-in discovery categories and all published video data intact.
delete from public.app_settings
where key = 'discovery_approved_categories';
