ALTER TABLE public.acquired_novel_words
  ADD COLUMN IF NOT EXISTS uk_transcription text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS us_transcription text NOT NULL DEFAULT '';
