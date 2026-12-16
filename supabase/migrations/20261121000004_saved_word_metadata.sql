ALTER TABLE public.acquired_novel_words
  ADD COLUMN IF NOT EXISTS novel_title text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS chapter_number integer NOT NULL DEFAULT 0;
