alter table public.novel_chapters
  add column if not exists audio_timestamps_url text,
  add column if not exists audio_storage_path text,
  add column if not exists audio_timestamps_storage_path text,
  add column if not exists audio_revision integer not null default 1
    check (audio_revision > 0);

alter table public.novels
  add column if not exists audio_storage_path text,
  add column if not exists audio_timestamps_storage_path text,
  add column if not exists audio_revision integer not null default 1
    check (audio_revision > 0);

insert into storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
values (
  'novel-audio',
  'novel-audio',
  false,
  104857600,
  array[
    'audio/mpeg',
    'audio/mp4',
    'audio/x-m4a',
    'audio/wav',
    'audio/x-wav',
    'application/json'
  ]
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "authenticated students can read novel audio"
  on storage.objects;
create policy "authenticated students can read novel audio"
  on storage.objects for select
  to authenticated
  using (bucket_id = 'novel-audio');

comment on column public.novel_chapters.audio_storage_path is
  'Object path in the private novel-audio bucket, for example novel-id/chapter-01.mp3.';
comment on column public.novel_chapters.audio_timestamps_storage_path is
  'Timestamp JSON object path in the private novel-audio bucket.';
comment on column public.novel_chapters.audio_revision is
  'Increment whenever either stored audio asset is replaced to invalidate device caches.';
comment on column public.novels.audio_storage_path is
  'Optional full-novel audio object. Chapter-level audio paths take precedence.';
comment on column public.novels.audio_timestamps_storage_path is
  'Word timestamps for the optional full-novel audio object.';
