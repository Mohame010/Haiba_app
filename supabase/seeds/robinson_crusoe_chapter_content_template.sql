-- Run once per chapter after robinson_crusoe_seed.sql.
-- Replace both text placeholders with the chapter content before running.
-- Keep one English sentence and its matching Arabic translation on each line.
insert into public.novel_chapters
  (novel_id, title, sort_order, text, translation)
select
  novel.id,
  'Chapter 1: Replace with chapter title',
  1,
  $$PASTE ENGLISH SENTENCES HERE, ONE SENTENCE PER LINE$$,
  $$ضع الترجمة العربية المطابقة هنا، جملة واحدة في كل سطر$$
from (
  select id
  from public.novels
  where title = 'Robinson Crusoe'
  order by created_at, id
  limit 1
) as novel
on conflict (novel_id, sort_order) do update
set title = excluded.title,
    text = excluded.text,
    translation = excluded.translation;
