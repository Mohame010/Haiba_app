-- Use content_type to label each published audio item in the application.
-- storage_path may contain a complete HTTPS URL from any audio host.
alter table public.podcasts
  add column if not exists content_type text not null default 'podcast';

alter table public.podcasts
  add column if not exists storage_path text;

alter table public.podcasts
  drop constraint if exists podcasts_content_type_check;

alter table public.podcasts
  add constraint podcasts_content_type_check
  check (content_type in ('podcast', 'audiobook'));

-- Example:
-- update public.podcasts
-- set content_type = 'audiobook',
--     storage_path = 'https://example.com/audio/book.mp3'
-- where id = '<podcast-uuid>';
