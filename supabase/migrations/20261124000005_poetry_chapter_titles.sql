update public.novel_chapters c
set title = n.title
from public.novels n
where c.novel_id = n.id and n.category = 'poetry';
notify pgrst, 'reload schema';
