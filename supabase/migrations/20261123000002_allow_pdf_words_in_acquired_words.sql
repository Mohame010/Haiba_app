-- Allow acquired_novel_words to store words from PDFs and other external sources without requiring a row in novels
ALTER TABLE public.acquired_novel_words
  DROP CONSTRAINT IF EXISTS acquired_novel_words_novel_id_fkey;
