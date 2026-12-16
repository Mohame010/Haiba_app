-- Keep the vocabulary as one JSON document per novel for fast reader lookups.
-- The normalized novel_words table remains available as a backwards-compatible
-- fallback and as the source used to rebuild this document.
ALTER TABLE public.novels
  ADD COLUMN IF NOT EXISTS word_dictionary jsonb NOT NULL DEFAULT '{}'::jsonb;

UPDATE public.novels AS novel
SET word_dictionary = COALESCE(words.dictionary, '{}'::jsonb)
FROM (
  SELECT
    novel_id,
    jsonb_object_agg(
      lower(word),
      jsonb_build_object(
        'word', word,
        'arabic_meaning', arabic_meaning,
        'context_meaning', context_meaning,
        'transcription', transcription
      )
    ) AS dictionary
  FROM public.novel_words
  GROUP BY novel_id
) AS words
WHERE novel.id = words.novel_id;
