-- Arabic contextual translation for Pride and Prejudice, Chapters II-X.
-- Generated with machine translation and should receive human editorial review before publication.
do $q360$
declare v_novel_id uuid;
begin
  select id into v_novel_id from public.novels where title = 'Pride and Prejudice' order by created_at limit 1;
  if v_novel_id is null then raise exception 'Pride and Prejudice must be seeded first'; end if;
end $q360$;
