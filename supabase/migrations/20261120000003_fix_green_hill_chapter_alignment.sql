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

UPDATE public.novel_chapters AS chapter
SET
  text = $english$
Lina knocks on the wooden door.
It opens slowly with a loud sound.
Behind it, they see a bright garden.
There are flowers, trees, and a small stone table.
A silver key lies beneath the table.
“Is this the key?” Sami asks.
Lina picks it up carefully.
The children look at the key again.
They feel happy and brave.
Suddenly, they hear a bird singing above them.
The bird has a red mark on its wing.
It flies to a tall tree and stops.
The children look up.
A small basket hangs from a branch.
Inside the basket, they find another note.
“Take the key to the old lighthouse,” it says.
The lighthouse stands by the sea.
Lina and Sami know the way.
$english$,
  translation = $arabic$
تطرق لينا الباب الخشبي.
يُفتح الباب ببطء مصدِرًا صوتًا مرتفعًا.
خلفه، يريان حديقة مشرقة.
توجد أزهار وأشجار وطاولة حجرية صغيرة.
يوجد مفتاح فضي أسفل الطاولة.
يسأل سامي: «هل هذا هو المفتاح؟».
تلتقط لينا المفتاح بحذر.
ينظر الطفلان إلى المفتاح مرة أخرى.
يشعران بالسعادة والشجاعة.
فجأة، يسمعان طائرًا يغرد فوقهما.
توجد علامة حمراء على جناح الطائر.
يطير إلى شجرة طويلة ويتوقف.
ينظر الطفلان إلى الأعلى.
تتدلى سلة صغيرة من أحد الفروع.
في داخل السلة، يجدان ملاحظة أخرى.
تقول الملاحظة: «خذ المفتاح إلى المنارة القديمة».
تقع المنارة بجانب البحر.
تعرف لينا وسامي الطريق.
$arabic$
FROM public.novels AS novel
WHERE chapter.novel_id = novel.id
  AND novel.title = 'The Secret of Green Hill'
  AND chapter.sort_order = 2;

UPDATE public.novel_chapters AS chapter
SET
  text = $english$
They walk to the lighthouse before the sun goes down.
The silver key opens a small door at the bottom.
Inside, they find a box full of old letters.
One letter tells the story of a sailor who helped the town long ago.
He hid the letters for the children of the future.
There is no gold or money inside.
But the letters show how people can help each other.
Sami smiles.
“This is a wonderful treasure,” he says.
Lina agrees.
They take the letters to the town library.
The librarian thanks them for their care.
The children promise to visit the lighthouse again.
On the way home, they feel proud and brave.
They discover that the best treasure is a good story and a kind heart.
$english$,
  translation = $arabic$
يسيران إلى المنارة قبل أن تغرب الشمس.
يفتح المفتاح الفضي بابًا صغيرًا في الأسفل.
في الداخل، يجدان صندوقًا مليئًا بالخطابات القديمة.
يحكي أحد الخطابات قصة بحّار ساعد البلدة منذ زمن طويل.
لقد أخفى الخطابات من أجل أطفال المستقبل.
لا يوجد ذهب أو مال في الداخل.
لكن الخطابات تُظهر كيف يمكن للناس مساعدة بعضهم بعضًا.
يبتسم سامي.
يقول: «هذا كنز رائع».
توافقه لينا.
يأخذان الخطابات إلى مكتبة البلدة.
يشكرهما أمين المكتبة على اهتمامهما.
يعد الطفلان بزيارة المنارة مرة أخرى.
في طريق العودة إلى المنزل، يشعران بالفخر والشجاعة.
يكتشفان أن أفضل كنز هو قصة جميلة وقلب طيب.
$arabic$
FROM public.novels AS novel
WHERE chapter.novel_id = novel.id
  AND novel.title = 'The Secret of Green Hill'
  AND chapter.sort_order = 3;

UPDATE public.novel_chapters AS chapter
SET
  text = regexp_replace(chapter.text, '([.!?]) +', E'\\1\n', 'g'),
  translation = regexp_replace(chapter.translation, '([.!?]) +', E'\\1\n', 'g')
FROM public.novels AS novel
WHERE chapter.novel_id = novel.id
  AND novel.title IN ('The Lost Key', 'A New Friend', 'The Rainy Day')
  AND array_length(
    regexp_split_to_array(chapter.text, '[.!?][[:space:]]+'),
    1
  ) = array_length(
    regexp_split_to_array(chapter.translation, '[.!?][[:space:]]+'),
    1
  );

INSERT INTO public.novel_words (
  novel_id,
  word,
  arabic_meaning,
  context_meaning,
  transcription
)
SELECT
  id,
  'happy',
  'سعيد',
  'المعنى المستخدم في سياق الرواية: سعيد',
  '/ˈhæpi/'
FROM public.novels
WHERE title = 'The Secret of Green Hill'
ON CONFLICT (novel_id, word) DO UPDATE SET
  arabic_meaning = EXCLUDED.arabic_meaning,
  context_meaning = EXCLUDED.context_meaning,
  transcription = EXCLUDED.transcription;
