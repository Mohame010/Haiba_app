UPDATE public.novel_chapters AS chapter
SET
  text = regexp_replace(chapter.text, '([.!?]) +', E'\\1\n', 'g'),
  translation = regexp_replace(chapter.translation, '([.!?]) +', E'\\1\n', 'g')
FROM public.novels AS novel
WHERE chapter.novel_id = novel.id
  AND novel.title IN (
    'The Secret of Green Hill',
    'The Lost Key',
    'A New Friend',
    'The Rainy Day'
  )
  AND array_length(
    regexp_split_to_array(chapter.text, '[.!?][[:space:]]+'),
    1
  ) = array_length(
    regexp_split_to_array(chapter.translation, '[.!?][[:space:]]+'),
    1
  );
