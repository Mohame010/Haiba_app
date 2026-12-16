insert into public.app_settings (key, value)
values (
  'student_promo_video',
  '{"enabled":true,"title":"جولة سريعة في منصتك","video_url":null,"thumbnail_url":null}'::jsonb
)
on conflict (key) do update
set value = jsonb_set(
  public.app_settings.value,
  '{enabled}',
  coalesce(public.app_settings.value->'enabled', 'true'::jsonb),
  true
),
updated_at = now();
