-- Additional metadata for podcasts and audiobooks.
alter table public.podcasts
  add column if not exists is_audiobook boolean not null default false,
  add column if not exists text_file_url text,
  add column if not exists overview text not null default '',
  add column if not exists topics text not null default '',
  add column if not exists chapter_summaries jsonb not null default '[]'::jsonb,
  add column if not exists level text not null default '',
  add column if not exists levels text[] not null default '{}';

-- Keep the existing boolean used by the app aligned with content_type.
update public.podcasts
set content_type = 'audiobook'
where is_audiobook = true and content_type <> 'audiobook';

update public.podcasts
set is_audiobook = (content_type = 'audiobook')
where is_audiobook is distinct from (content_type = 'audiobook');

create index if not exists idx_podcasts_levels on public.podcasts using gin (levels);

comment on column public.podcasts.text_file_url is
  'Optional public URL or podcasts-bucket object path to a plain text or JSON transcript. Used when text is empty.';
comment on column public.podcasts.overview is
  'Short book or podcast introduction shown before playback.';
comment on column public.podcasts.topics is
  'Short description of the topics covered, shown before playback.';
comment on column public.podcasts.chapter_summaries is
  'Optional JSON array, e.g. [{"title":"Chapter 1","summary":"..."}].';
comment on column public.podcasts.levels is
  'CEFR levels for this content, e.g. ARRAY[''B1'',''B2'']. The single level column remains supported.';

create or replace function public.sync_podcast_content_type()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' and new.is_audiobook then
    new.content_type := 'audiobook';
  elsif tg_op = 'UPDATE'
     and new.is_audiobook is distinct from old.is_audiobook
     and new.content_type is not distinct from old.content_type then
    new.content_type := case when new.is_audiobook then 'audiobook' else 'podcast' end;
  else
    new.is_audiobook := (new.content_type = 'audiobook');
  end if;
  return new;
end;
$$;

drop trigger if exists podcasts_sync_content_type on public.podcasts;
create trigger podcasts_sync_content_type
before insert or update of content_type, is_audiobook on public.podcasts
for each row execute function public.sync_podcast_content_type();

-- Transcript JSON supports {"text":"...", "translation":"..."} or
-- {"paragraphs":[{"text":"...", "translation":"..."}]}. Plain .txt is also accepted.
-- Example content row:
-- update public.podcasts
-- set content_type = 'audiobook', is_audiobook = true,
--     text_file_url = 'https://.../book-transcript.json',
--     overview = 'A concise introduction to the story.',
--     topics = 'Friendship, courage, and responsibility',
--     chapter_summaries = '[{"title":"Chapter 1","summary":"The story begins..."}]'::jsonb,
--     levels = array['C1','C2']
-- where id = '<podcast-uuid>';
