-- Keep the English and Arabic sentence boundaries identical.
-- This also invalidates the chapter audio cache because the text is canonical.
UPDATE public.novel_chapters AS chapter
SET
  text = $english$
Lina lives in a small town near a green hill.
Every morning, she walks to school with her brother, Sami.
One day, they find a tiny blue box under a tree.
The box is old, but it looks special.
Inside, there is a map and a short note.
The note says, “Find the silver key before sunset.”
Lina feels excited.
Sami feels a little afraid.
“Maybe this is a game,” he says.
“We can look together,” Lina answers.
They follow the map to a narrow path behind the hill.
At the end of the path, they see a wooden door.
A star is painted on the door.
“We are close,” Lina whispers.
$english$,
  translation = $arabic$
تعيش لينا في بلدة صغيرة بالقرب من تل أخضر.
كل صباح، تسير إلى المدرسة مع أخيها سامي.
في أحد الأيام، يجدان صندوقًا أزرق صغيرًا جدًا تحت شجرة.
الصندوق قديم، لكنه يبدو مميزًا.
في داخله، توجد خريطة وملاحظة قصيرة.
تقول الملاحظة: «اعثر على المفتاح الفضي قبل غروب الشمس».
تشعر لينا بالحماس.
ويشعر سامي بالخوف قليلًا.
يقول: «ربما تكون هذه لعبة».
تجيب لينا: «يمكننا البحث معًا».
يتبعان الخريطة إلى طريق ضيق خلف التل.
في نهاية الطريق، يريان بابًا خشبيًا.
توجد نجمة مرسومة على الباب.
تهمس لينا: «نحن قريبان».
$arabic$
FROM public.novels AS novel
WHERE chapter.novel_id = novel.id
  AND novel.title = 'The Secret of Green Hill'
  AND chapter.sort_order = 1;
