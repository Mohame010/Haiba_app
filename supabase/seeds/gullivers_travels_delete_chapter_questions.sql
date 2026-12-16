-- Remove every chapter question belonging to Gulliver's Travels.
-- Safe to run on its own; chapters and other novels are untouched.
begin;

delete from public.novel_chapter_questions q
using public.novels n
where q.novel_id = n.id
  and n.title = 'Gulliver''s Travels';

commit;
