-- Creates Robinson Crusoe as an unpublished draft.
-- Chapters can be added with robinson_crusoe_chapter_content_template.sql.
do $$
begin
  if not exists (
    select 1
    from public.novels
    where title = 'Robinson Crusoe'
  ) then
    insert into public.novels
      (title, description, level, is_free, is_published)
    values
      (
        'Robinson Crusoe',
        'رواية Robinson Crusoe للكاتب Daniel Defoe.',
        'intermediate',
        false,
        false
      );
  end if;
end
$$;
