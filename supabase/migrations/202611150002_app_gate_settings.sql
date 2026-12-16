insert into public.app_settings (key, value)
values
  (
    'app_maintenance',
    '{
      "enabled": false,
      "platforms": ["android", "ios"],
      "message": "نجري بعض التحسينات الآن، وسنعود إليك في أقرب وقت.",
      "expected_time": ""
    }'::jsonb
  ),
  (
    'app_force_update',
    '{
      "android": {
        "enabled": false,
        "minimum_version": "1.0.0",
        "minimum_build": 1,
        "store_url": "https://play.google.com/store/apps/details?id=com.qimma.education"
      },
      "ios": {
        "enabled": false,
        "minimum_version": "1.0.0",
        "minimum_build": 1,
        "store_url": "https://apps.apple.com/app/id0000000000"
      }
    }'::jsonb
  )
on conflict (key) do nothing;

notify pgrst, 'reload schema';
