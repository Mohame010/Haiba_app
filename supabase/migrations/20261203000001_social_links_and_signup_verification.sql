insert into public.app_settings (key, value)
values
  (
    'social_links',
    '{"facebook":"https://www.facebook.com/profile.php?id=61597119902915"}'::jsonb
  ),
  (
    'signup_verification',
    '{"enabled":true}'::jsonb
  )
on conflict (key) do update
set value = excluded.value,
    updated_at = now();

grant select on public.app_settings to anon;

drop policy if exists app_settings_read_signup_verification on public.app_settings;
create policy app_settings_read_signup_verification on public.app_settings
  for select to anon
  using (key = 'signup_verification');

notify pgrst, 'reload schema';
