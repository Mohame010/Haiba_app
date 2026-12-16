insert into public.app_settings (key, value)
values ('payments_enabled', '{"enabled": false}'::jsonb)
on conflict (key) do update
set value = excluded.value, updated_at = now();
