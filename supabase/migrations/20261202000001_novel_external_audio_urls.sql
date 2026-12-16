alter table public.novels
  add column if not exists audio_url text,
  add column if not exists audio_timestamps_url text;

comment on column public.novels.audio_url is
  'Direct HTTPS URL for the full-novel audio hosted outside Supabase Storage.';
comment on column public.novels.audio_timestamps_url is
  'Direct HTTPS URL for the full-novel timestamp JSON hosted outside Supabase Storage.';
