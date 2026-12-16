-- Enable the audiobook discriminator. Existing rows remain regular podcasts.
ALTER TABLE public.podcasts
  ADD COLUMN IF NOT EXISTS is_audiobook BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE public.podcasts
  ADD COLUMN IF NOT EXISTS content_type TEXT NOT NULL DEFAULT 'podcast';

ALTER TABLE public.podcasts
  DROP CONSTRAINT IF EXISTS podcasts_content_type_check;
ALTER TABLE public.podcasts
  ADD CONSTRAINT podcasts_content_type_check
  CHECK (content_type IN ('podcast', 'audiobook'));

-- Test audiobook. Replace audio_url with a public Supabase Storage URL if desired.
INSERT INTO public.podcasts (
  id,
  title,
  description,
  host,
  category,
  audio_url,
  duration_seconds,
  cover_url,
  text,
  translation,
  text_file_url,
  overview,
  topics,
  chapter_summaries,
  level,
  levels,
  is_published,
  is_featured,
  is_audiobook,
  content_type,
  sort_order
) VALUES (
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  'Hamlet — Act I, Scene I',
  'A short test recording presented as a classic audiobook.',
  'Q360 Audiobook Library',
  'الكتب الصوتية',
  'https://ia800204.us.archive.org/11/items/hamlet_0911_librivox/hamlet_act1_scene1.mp3',
  312,
  NULL,
  'Who is there? Stand and unfold yourself. Long live the King!',
  'من هناك؟ قف وعرّف بنفسك. عاش الملك!',
  NULL,
  'A classic story about a young prince facing grief, uncertainty, and difficult choices.',
  'Family, loyalty, power, and justice.',
  '[{"title":"Act I, Scene I","summary":"Guards keep watch as strange events begin near the castle."}]'::jsonb,
  'B1',
  ARRAY['B1','B2'],
  TRUE,
  TRUE,
  TRUE,
  'audiobook',
  1
)
ON CONFLICT (id) DO UPDATE SET
  title = EXCLUDED.title,
  description = EXCLUDED.description,
  host = EXCLUDED.host,
  category = EXCLUDED.category,
  audio_url = EXCLUDED.audio_url,
  duration_seconds = EXCLUDED.duration_seconds,
  cover_url = EXCLUDED.cover_url,
  text = EXCLUDED.text,
  translation = EXCLUDED.translation,
  text_file_url = EXCLUDED.text_file_url,
  overview = EXCLUDED.overview,
  topics = EXCLUDED.topics,
  chapter_summaries = EXCLUDED.chapter_summaries,
  level = EXCLUDED.level,
  levels = EXCLUDED.levels,
  is_published = EXCLUDED.is_published,
  is_featured = EXCLUDED.is_featured,
  is_audiobook = EXCLUDED.is_audiobook,
  content_type = EXCLUDED.content_type,
  sort_order = EXCLUDED.sort_order;
