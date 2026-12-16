-- The Secret of Green Hill: all words
-- Run this in Supabase SQL Editor to create or refresh the novel.
-- Safe to rerun: it updates the same novel and upserts chapters and words
-- without changing the existing publication state.
DO $$
DECLARE
  v_novel_id uuid;
BEGIN
  SELECT id INTO v_novel_id FROM public.novels WHERE title = 'The Secret of Green Hill' ORDER BY created_at LIMIT 1;
  IF v_novel_id IS NULL THEN
    INSERT INTO public.novels (title, description, level, is_free, is_published)
    VALUES ('The Secret of Green Hill', 'Join Lina and her brother Sami on a simple and exciting adventure. Follow a mysterious map, find a silver key, and discover a special treasure. This original beginner-level story helps learners practice everyday vocabulary, simple sentences, and basic past and present tenses.', 'beginner', true, true)
    RETURNING id INTO v_novel_id;
  ELSE
    UPDATE public.novels
       SET description = 'Join Lina and her brother Sami on a simple and exciting adventure. Follow a mysterious map, find a silver key, and discover a special treasure. This original beginner-level story helps learners practice everyday vocabulary, simple sentences, and basic past and present tenses.', level = 'beginner', is_free = true, is_published = true
     WHERE id = v_novel_id;
  END IF;

  INSERT INTO public.novel_chapters (novel_id, title, sort_order, text, translation, audio_url)
  VALUES (v_novel_id, 'Chapter 1: The Blue Box', 1, 'Lina lives in a small town near a green hill. Every morning, she walks to school with her brother, Sami. One day, they find a tiny blue box under a tree. The box is old, but it looks special. Inside, there is a map and a short note. The note says, “Find the silver key before sunset.” Lina feels excited. Sami feels a little afraid. “Maybe this is a game,” he says. “We can look together,” Lina answers. They follow the map to a narrow path behind the hill. At the end of the path, they see a wooden door. A star is painted on the door. “We are close,” Lina whispers.', 'تعيش لينا في بلدة صغيرة بالقرب من تل أخضر. كل صباح، تسير إلى المدرسة مع أخيها سامي. في أحد الأيام، يجدان صندوقًا أزرق صغيرًا جدًا تحت شجرة. الصندوق قديم، لكنه يبدو مميزًا. في داخله، توجد خريطة وملاحظة قصيرة. تقول الملاحظة: «اعثر على المفتاح الفضي قبل غروب الشمس». تشعر لينا بالحماس. ويشعر سامي بالخوف قليلًا. يقول: «ربما تكون هذه لعبة». تجيب لينا: «يمكننا البحث معًا». يتبعان الخريطة إلى طريق ضيق خلف التل. في نهاية الطريق، يريان بابًا خشبيًا. توجد نجمة مرسومة على الباب. تهمس لينا: «نحن قريبان».', NULL)
  ON CONFLICT (novel_id, sort_order) DO UPDATE SET title = EXCLUDED.title, text = EXCLUDED.text, translation = EXCLUDED.translation, audio_url = EXCLUDED.audio_url;

  INSERT INTO public.novel_chapters (novel_id, title, sort_order, text, translation, audio_url)
  VALUES (v_novel_id, 'Chapter 2: The Secret Garden', 2, 'Lina knocks on the wooden door. It opens slowly with a loud sound. Behind it, they see a bright garden. There are flowers, trees, and a small stone table. A silver key lies beneath the table. “Is this the key?” Sami asks. Lina picks it up carefully. The children look at the key again. They feel happy and brave. Suddenly, they hear a bird singing above them. The bird has a red mark on its wing. It flies to a tall tree and stops. The children look up. A small basket hangs from a branch. Inside the basket, they find another note. “Take the key to the old lighthouse,” it says. The lighthouse stands by the sea. Lina and Sami know the way.', 'تطرق لينا الباب الخشبي. يُفتح الباب ببطء مصدِرًا صوتًا مرتفعًا. خلفه، يريان حديقة مشرقة. توجد أزهار وأشجار وطاولة حجرية صغيرة. يوجد مفتاح فضي أسفل الطاولة. يسأل سامي: «هل هذا هو المفتاح؟». تلتقط لينا المفتاح بحذر. ينظر الطفلان إلى المفتاح مرة أخرى. يشعران بالسعادة والشجاعة. فجأة، يسمعان طائرًا يغرد فوقهما. توجد علامة حمراء على جناح الطائر. يطير إلى شجرة طويلة ويتوقف. ينظر الطفلان إلى الأعلى. تتدلى سلة صغيرة من أحد الفروع. في داخل السلة، يجدان ملاحظة أخرى. تقول الملاحظة: «خذ المفتاح إلى المنارة القديمة». تقع المنارة بجانب البحر. تعرف لينا وسامي الطريق.', NULL)
  ON CONFLICT (novel_id, sort_order) DO UPDATE SET title = EXCLUDED.title, text = EXCLUDED.text, translation = EXCLUDED.translation, audio_url = EXCLUDED.audio_url;

  INSERT INTO public.novel_chapters (novel_id, title, sort_order, text, translation, audio_url)
  VALUES (v_novel_id, 'Chapter 3: The Real Treasure', 3, 'They walk to the lighthouse before the sun goes down. The silver key opens a small door at the bottom. Inside, they find a box full of old letters. One letter tells the story of a sailor who helped the town long ago. He hid the letters for the children of the future. There is no gold or money inside. But the letters show how people can help each other. Sami smiles. “This is a wonderful treasure,” he says. Lina agrees. They take the letters to the town library. The librarian thanks them for their care. The children promise to visit the lighthouse again. On the way home, they feel proud and brave. They discover that the best treasure is a good story and a kind heart.', 'يسيران إلى المنارة قبل أن تغرب الشمس. يفتح المفتاح الفضي بابًا صغيرًا في الأسفل. في الداخل، يجدان صندوقًا مليئًا بالخطابات القديمة. يحكي أحد الخطابات قصة بحّار ساعد البلدة منذ زمن طويل. لقد أخفى الخطابات من أجل أطفال المستقبل. لا يوجد ذهب أو مال في الداخل. لكن الخطابات تُظهر كيف يمكن للناس مساعدة بعضهم بعضًا. يبتسم سامي. ويقول: «هذا كنز رائع». توافقه لينا. يأخذان الخطابات إلى مكتبة البلدة. يشكرهما أمين المكتبة على اهتمامهما. يعد الطفلان بزيارة المنارة مرة أخرى. وفي طريق العودة إلى المنزل، يشعران بالفخر والشجاعة. يكتشفان أن أفضل كنز هو قصة جميلة وقلب طيب.', NULL)
  ON CONFLICT (novel_id, sort_order) DO UPDATE SET title = EXCLUDED.title, text = EXCLUDED.text, translation = EXCLUDED.translation, audio_url = EXCLUDED.audio_url;

  UPDATE public.novel_chapters
  SET
    text = regexp_replace(text, '([.!?]) +', E'\\1\n', 'g'),
    translation = regexp_replace(translation, '([.!?]) +', E'\\1\n', 'g')
  WHERE novel_id = v_novel_id;

  INSERT INTO public.novel_words (novel_id, word, arabic_meaning, context_meaning, transcription)
  VALUES
    (v_novel_id, 'a', 'أداة نكرة', 'المعنى المستخدم في سياق الرواية: أداة نكرة', '/ə/'),
    (v_novel_id, 'above', 'فوق', 'المعنى المستخدم في سياق الرواية: فوق', '/əˈbʌv/'),
    (v_novel_id, 'afraid', 'خائف', 'المعنى المستخدم في سياق الرواية: خائف', '/əˈfreɪd/'),
    (v_novel_id, 'again', 'مرة أخرى', 'المعنى المستخدم في سياق الرواية: مرة أخرى', '/əˈɡen/'),
    (v_novel_id, 'ago', 'منذ وقت مضى', 'المعنى المستخدم في سياق الرواية: منذ وقت مضى', '/əˈɡoʊ/'),
    (v_novel_id, 'agrees', 'يوافق', 'المعنى المستخدم في سياق الرواية: يوافق', '/əˈɡriːz/'),
    (v_novel_id, 'and', 'و', 'المعنى المستخدم في سياق الرواية: و', '/ænd/'),
    (v_novel_id, 'another', 'آخر', 'المعنى المستخدم في سياق الرواية: آخر', '/əˈnʌðər/'),
    (v_novel_id, 'answers', 'يجيب', 'المعنى المستخدم في سياق الرواية: يجيب', '/ˈænsərz/'),
    (v_novel_id, 'are', 'يكونون', 'المعنى المستخدم في سياق الرواية: يكونون', '/ɑːr/'),
    (v_novel_id, 'asks', 'يسأل', 'المعنى المستخدم في سياق الرواية: يسأل', '/æsks/'),
    (v_novel_id, 'at', 'في أو عند', 'المعنى المستخدم في سياق الرواية: في أو عند', '/æt/'),
    (v_novel_id, 'basket', 'سلة', 'المعنى المستخدم في سياق الرواية: سلة', '/ˈbæskɪt/'),
    (v_novel_id, 'before', 'قبل', 'المعنى المستخدم في سياق الرواية: قبل', '/bɪˈfɔːr/'),
    (v_novel_id, 'behind', 'خلف', 'المعنى المستخدم في سياق الرواية: خلف', '/bɪˈhaɪnd/'),
    (v_novel_id, 'beneath', 'أسفل أو تحت', 'المعنى المستخدم في سياق الرواية: أسفل أو تحت', '/bɪˈniːθ/'),
    (v_novel_id, 'best', 'الأفضل', 'المعنى المستخدم في سياق الرواية: الأفضل', '/best/'),
    (v_novel_id, 'bird', 'طائر', 'المعنى المستخدم في سياق الرواية: طائر', '/bɜːrd/'),
    (v_novel_id, 'blue', 'أزرق', 'المعنى المستخدم في سياق الرواية: أزرق', '/bluː/'),
    (v_novel_id, 'bottom', 'أسفل أو قاع', 'المعنى المستخدم في سياق الرواية: أسفل أو قاع', '/ˈbɑːtəm/'),
    (v_novel_id, 'box', 'صندوق', 'المعنى المستخدم في سياق الرواية: صندوق', '/bɑːks/'),
    (v_novel_id, 'branch', 'غصن', 'المعنى المستخدم في سياق الرواية: غصن', '/bræntʃ/'),
    (v_novel_id, 'brave', 'شجاع', 'المعنى المستخدم في سياق الرواية: شجاع', '/breɪv/'),
    (v_novel_id, 'bright', 'مشرق', 'المعنى المستخدم في سياق الرواية: مشرق', '/braɪt/'),
    (v_novel_id, 'brother', 'أخ', 'المعنى المستخدم في سياق الرواية: أخ', '/ˈbrʌðər/'),
    (v_novel_id, 'but', 'لكن', 'المعنى المستخدم في سياق الرواية: لكن', '/bʌt/'),
    (v_novel_id, 'by', 'بجانب أو بواسطة', 'المعنى المستخدم في سياق الرواية: بجانب أو بواسطة', '/baɪ/'),
    (v_novel_id, 'can', 'يستطيع', 'المعنى المستخدم في سياق الرواية: يستطيع', '/kæn/'),
    (v_novel_id, 'care', 'اهتمام أو عناية', 'المعنى المستخدم في سياق الرواية: اهتمام أو عناية', '/ker/'),
    (v_novel_id, 'carefully', 'بحذر', 'المعنى المستخدم في سياق الرواية: بحذر', '/ˈkerfəli/'),
    (v_novel_id, 'children', 'أطفال', 'المعنى المستخدم في سياق الرواية: أطفال', '/ˈtʃɪldrən/'),
    (v_novel_id, 'close', 'قريب', 'المعنى المستخدم في سياق الرواية: قريب', '/kloʊs/'),
    (v_novel_id, 'day', 'يوم', 'المعنى المستخدم في سياق الرواية: يوم', '/deɪ/'),
    (v_novel_id, 'discover', 'يكتشف', 'المعنى المستخدم في سياق الرواية: يكتشف', '/dɪˈskʌvər/'),
    (v_novel_id, 'door', 'باب', 'المعنى المستخدم في سياق الرواية: باب', '/dɔːr/'),
    (v_novel_id, 'down', 'إلى أسفل', 'المعنى المستخدم في سياق الرواية: إلى أسفل', '/daʊn/'),
    (v_novel_id, 'each', 'كل واحد', 'المعنى المستخدم في سياق الرواية: كل واحد', '/iːtʃ/'),
    (v_novel_id, 'end', 'نهاية', 'المعنى المستخدم في سياق الرواية: نهاية', '/end/'),
    (v_novel_id, 'every', 'كل', 'المعنى المستخدم في سياق الرواية: كل', '/ˈevri/'),
    (v_novel_id, 'excited', 'متحمس', 'المعنى المستخدم في سياق الرواية: متحمس', '/ɪkˈsaɪtɪd/'),
    (v_novel_id, 'feel', 'يشعر', 'المعنى المستخدم في سياق الرواية: يشعر', '/fiːl/'),
    (v_novel_id, 'feels', 'يشعر', 'المعنى المستخدم في سياق الرواية: يشعر', '/fiːlz/'),
    (v_novel_id, 'find', 'يجد', 'المعنى المستخدم في سياق الرواية: يجد', '/faɪnd/'),
    (v_novel_id, 'flies', 'يطير', 'المعنى المستخدم في سياق الرواية: يطير', '/flaɪz/'),
    (v_novel_id, 'flowers', 'أزهار', 'المعنى المستخدم في سياق الرواية: أزهار', '/ˈflaʊərz/'),
    (v_novel_id, 'follow', 'يتبع', 'المعنى المستخدم في سياق الرواية: يتبع', '/ˈfɑːloʊ/'),
    (v_novel_id, 'for', 'من أجل', 'المعنى المستخدم في سياق الرواية: من أجل', '/fɔːr/'),
    (v_novel_id, 'from', 'من', 'المعنى المستخدم في سياق الرواية: من', '/frəm/'),
    (v_novel_id, 'full', 'ممتلئ', 'المعنى المستخدم في سياق الرواية: ممتلئ', '/fʊl/'),
    (v_novel_id, 'future', 'المستقبل', 'المعنى المستخدم في سياق الرواية: المستقبل', '/ˈfjuːtʃər/'),
    (v_novel_id, 'game', 'لعبة', 'المعنى المستخدم في سياق الرواية: لعبة', '/ɡeɪm/'),
    (v_novel_id, 'garden', 'حديقة', 'المعنى المستخدم في سياق الرواية: حديقة', '/ˈɡɑːrdən/'),
    (v_novel_id, 'goes', 'يذهب', 'المعنى المستخدم في سياق الرواية: يذهب', '/ɡoʊz/'),
    (v_novel_id, 'gold', 'ذهب', 'المعنى المستخدم في سياق الرواية: ذهب', '/ɡoʊld/'),
    (v_novel_id, 'good', 'جيد', 'المعنى المستخدم في سياق الرواية: جيد', '/ɡʊd/'),
    (v_novel_id, 'green', 'أخضر', 'المعنى المستخدم في سياق الرواية: أخضر', '/ɡriːn/'),
    (v_novel_id, 'happy', 'سعيد', 'المعنى المستخدم في سياق الرواية: سعيد', '/ˈhæpi/'),
    (v_novel_id, 'hangs', 'يتدلى', 'المعنى المستخدم في سياق الرواية: يتدلى', '/hæŋz/'),
    (v_novel_id, 'has', 'لديه', 'المعنى المستخدم في سياق الرواية: لديه', '/hæz/'),
    (v_novel_id, 'he', 'هو', 'المعنى المستخدم في سياق الرواية: هو', '/hiː/'),
    (v_novel_id, 'hear', 'يسمع', 'المعنى المستخدم في سياق الرواية: يسمع', '/hɪr/'),
    (v_novel_id, 'heart', 'قلب', 'المعنى المستخدم في سياق الرواية: قلب', '/hɑːrt/'),
    (v_novel_id, 'help', 'يساعد', 'المعنى المستخدم في سياق الرواية: يساعد', '/help/'),
    (v_novel_id, 'helped', 'ساعد', 'المعنى المستخدم في سياق الرواية: ساعد', '/helpt/'),
    (v_novel_id, 'her', 'لها', 'المعنى المستخدم في سياق الرواية: لها', '/hɜːr/'),
    (v_novel_id, 'hid', 'أخفى', 'المعنى المستخدم في سياق الرواية: أخفى', '/hɪd/'),
    (v_novel_id, 'hill', 'تل', 'المعنى المستخدم في سياق الرواية: تل', '/hɪl/'),
    (v_novel_id, 'home', 'المنزل', 'المعنى المستخدم في سياق الرواية: المنزل', '/hoʊm/'),
    (v_novel_id, 'how', 'كيف', 'المعنى المستخدم في سياق الرواية: كيف', '/haʊ/'),
    (v_novel_id, 'in', 'في', 'المعنى المستخدم في سياق الرواية: في', '/ɪn/'),
    (v_novel_id, 'inside', 'في الداخل', 'المعنى المستخدم في سياق الرواية: في الداخل', '/ˌɪnˈsaɪd/'),
    (v_novel_id, 'is', 'يكون', 'المعنى المستخدم في سياق الرواية: يكون', '/ɪz/'),
    (v_novel_id, 'it', 'هو أو هي لغير العاقل', 'المعنى المستخدم في سياق الرواية: هو أو هي لغير العاقل', '/ɪt/'),
    (v_novel_id, 'its', 'له أو لها لغير العاقل', 'المعنى المستخدم في سياق الرواية: له أو لها لغير العاقل', '/ɪts/'),
    (v_novel_id, 'key', 'مفتاح', 'المعنى المستخدم في سياق الرواية: مفتاح', '/kiː/'),
    (v_novel_id, 'kind', 'طيب', 'المعنى المستخدم في سياق الرواية: طيب', '/kaɪnd/'),
    (v_novel_id, 'knocks', 'يطرق', 'المعنى المستخدم في سياق الرواية: يطرق', '/nɑːks/'),
    (v_novel_id, 'know', 'يعرف', 'المعنى المستخدم في سياق الرواية: يعرف', '/noʊ/'),
    (v_novel_id, 'letter', 'خطاب أو رسالة', 'المعنى المستخدم في سياق الرواية: خطاب أو رسالة', '/ˈletər/'),
    (v_novel_id, 'letters', 'خطابات أو رسائل', 'المعنى المستخدم في سياق الرواية: خطابات أو رسائل', '/ˈletərz/'),
    (v_novel_id, 'librarian', 'أمين المكتبة', 'المعنى المستخدم في سياق الرواية: أمين المكتبة', '/laɪˈbreriən/'),
    (v_novel_id, 'library', 'مكتبة', 'المعنى المستخدم في سياق الرواية: مكتبة', '/ˈlaɪˌbreri/'),
    (v_novel_id, 'lies', 'يقع أو يرقد', 'المعنى المستخدم في سياق الرواية: يقع أو يرقد', '/laɪz/'),
    (v_novel_id, 'lighthouse', 'منارة بحرية', 'المعنى المستخدم في سياق الرواية: منارة بحرية', '/ˈlaɪtˌhaʊs/'),
    (v_novel_id, 'lina', 'لينا', 'المعنى المستخدم في سياق الرواية: لينا', '/ˈliːnə/'),
    (v_novel_id, 'little', 'قليل أو صغير', 'المعنى المستخدم في سياق الرواية: قليل أو صغير', '/ˈlɪtəl/'),
    (v_novel_id, 'lives', 'يعيش', 'المعنى المستخدم في سياق الرواية: يعيش', '/lɪvz/'),
    (v_novel_id, 'long', 'طويل أو منذ وقت طويل', 'المعنى المستخدم في سياق الرواية: طويل أو منذ وقت طويل', '/lɔːŋ/'),
    (v_novel_id, 'look', 'ينظر أو يبحث', 'المعنى المستخدم في سياق الرواية: ينظر أو يبحث', '/lʊk/'),
    (v_novel_id, 'looks', 'يبدو', 'المعنى المستخدم في سياق الرواية: يبدو', '/lʊks/'),
    (v_novel_id, 'loud', 'مرتفع الصوت', 'المعنى المستخدم في سياق الرواية: مرتفع الصوت', '/laʊd/'),
    (v_novel_id, 'map', 'خريطة', 'المعنى المستخدم في سياق الرواية: خريطة', '/mæp/'),
    (v_novel_id, 'mark', 'علامة', 'المعنى المستخدم في سياق الرواية: علامة', '/mɑːrk/'),
    (v_novel_id, 'maybe', 'ربما', 'المعنى المستخدم في سياق الرواية: ربما', '/ˈmeɪbi/'),
    (v_novel_id, 'money', 'مال', 'المعنى المستخدم في سياق الرواية: مال', '/ˈmʌni/'),
    (v_novel_id, 'morning', 'صباح', 'المعنى المستخدم في سياق الرواية: صباح', '/ˈmɔːrnɪŋ/'),
    (v_novel_id, 'narrow', 'ضيق', 'المعنى المستخدم في سياق الرواية: ضيق', '/ˈnæroʊ/'),
    (v_novel_id, 'near', 'بالقرب من', 'المعنى المستخدم في سياق الرواية: بالقرب من', '/nɪr/'),
    (v_novel_id, 'no', 'لا أو ليس أي', 'المعنى المستخدم في سياق الرواية: لا أو ليس أي', '/noʊ/'),
    (v_novel_id, 'note', 'ملاحظة مكتوبة', 'المعنى المستخدم في سياق الرواية: ملاحظة مكتوبة', '/noʊt/'),
    (v_novel_id, 'of', 'من أو لـ', 'المعنى المستخدم في سياق الرواية: من أو لـ', '/əv/'),
    (v_novel_id, 'old', 'قديم', 'المعنى المستخدم في سياق الرواية: قديم', '/oʊld/'),
    (v_novel_id, 'on', 'على', 'المعنى المستخدم في سياق الرواية: على', '/ɑːn/'),
    (v_novel_id, 'one', 'واحد', 'المعنى المستخدم في سياق الرواية: واحد', '/wʌn/'),
    (v_novel_id, 'opens', 'يفتح', 'المعنى المستخدم في سياق الرواية: يفتح', '/ˈoʊpənz/'),
    (v_novel_id, 'or', 'أو', 'المعنى المستخدم في سياق الرواية: أو', '/ɔːr/'),
    (v_novel_id, 'other', 'الآخر', 'المعنى المستخدم في سياق الرواية: الآخر', '/ˈʌðər/'),
    (v_novel_id, 'painted', 'مرسوم أو مطلي', 'المعنى المستخدم في سياق الرواية: مرسوم أو مطلي', '/ˈpeɪntɪd/'),
    (v_novel_id, 'path', 'ممر أو طريق صغير', 'المعنى المستخدم في سياق الرواية: ممر أو طريق صغير', '/pæθ/'),
    (v_novel_id, 'people', 'الناس', 'المعنى المستخدم في سياق الرواية: الناس', '/ˈpiːpəl/'),
    (v_novel_id, 'picks', 'يلتقط', 'المعنى المستخدم في سياق الرواية: يلتقط', '/pɪks/'),
    (v_novel_id, 'promise', 'يعد', 'المعنى المستخدم في سياق الرواية: يعد', '/ˈprɑːmɪs/'),
    (v_novel_id, 'proud', 'فخور', 'المعنى المستخدم في سياق الرواية: فخور', '/praʊd/'),
    (v_novel_id, 'red', 'أحمر', 'المعنى المستخدم في سياق الرواية: أحمر', '/red/'),
    (v_novel_id, 'sailor', 'بحّار', 'المعنى المستخدم في سياق الرواية: بحّار', '/ˈseɪlər/'),
    (v_novel_id, 'sami', 'سامي', 'المعنى المستخدم في سياق الرواية: سامي', '/ˈsɑːmi/'),
    (v_novel_id, 'says', 'يقول', 'المعنى المستخدم في سياق الرواية: يقول', '/sez/'),
    (v_novel_id, 'school', 'مدرسة', 'المعنى المستخدم في سياق الرواية: مدرسة', '/skuːl/'),
    (v_novel_id, 'sea', 'بحر', 'المعنى المستخدم في سياق الرواية: بحر', '/siː/'),
    (v_novel_id, 'see', 'يرى', 'المعنى المستخدم في سياق الرواية: يرى', '/siː/'),
    (v_novel_id, 'she', 'هي', 'المعنى المستخدم في سياق الرواية: هي', '/ʃiː/'),
    (v_novel_id, 'short', 'قصير', 'المعنى المستخدم في سياق الرواية: قصير', '/ʃɔːrt/'),
    (v_novel_id, 'show', 'يُظهر', 'المعنى المستخدم في سياق الرواية: يُظهر', '/ʃoʊ/'),
    (v_novel_id, 'silver', 'فضي', 'المعنى المستخدم في سياق الرواية: فضي', '/ˈsɪlvər/'),
    (v_novel_id, 'singing', 'الغناء أو التغريد', 'المعنى المستخدم في سياق الرواية: الغناء أو التغريد', '/ˈsɪŋɪŋ/'),
    (v_novel_id, 'slowly', 'ببطء', 'المعنى المستخدم في سياق الرواية: ببطء', '/ˈsloʊli/'),
    (v_novel_id, 'small', 'صغير', 'المعنى المستخدم في سياق الرواية: صغير', '/smɔːl/'),
    (v_novel_id, 'smiles', 'يبتسم', 'المعنى المستخدم في سياق الرواية: يبتسم', '/smaɪlz/'),
    (v_novel_id, 'sound', 'صوت', 'المعنى المستخدم في سياق الرواية: صوت', '/saʊnd/'),
    (v_novel_id, 'special', 'مميز', 'المعنى المستخدم في سياق الرواية: مميز', '/ˈspeʃəl/'),
    (v_novel_id, 'stands', 'يقف أو يقع', 'المعنى المستخدم في سياق الرواية: يقف أو يقع', '/stændz/'),
    (v_novel_id, 'star', 'نجمة', 'المعنى المستخدم في سياق الرواية: نجمة', '/stɑːr/'),
    (v_novel_id, 'stone', 'حجر', 'المعنى المستخدم في سياق الرواية: حجر', '/stoʊn/'),
    (v_novel_id, 'stops', 'يتوقف', 'المعنى المستخدم في سياق الرواية: يتوقف', '/stɑːps/'),
    (v_novel_id, 'story', 'قصة', 'المعنى المستخدم في سياق الرواية: قصة', '/ˈstɔːri/'),
    (v_novel_id, 'suddenly', 'فجأة', 'المعنى المستخدم في سياق الرواية: فجأة', '/ˈsʌdənli/'),
    (v_novel_id, 'sun', 'شمس', 'المعنى المستخدم في سياق الرواية: شمس', '/sʌn/'),
    (v_novel_id, 'sunset', 'غروب الشمس', 'المعنى المستخدم في سياق الرواية: غروب الشمس', '/ˈsʌnˌset/'),
    (v_novel_id, 'table', 'طاولة', 'المعنى المستخدم في سياق الرواية: طاولة', '/ˈteɪbəl/'),
    (v_novel_id, 'take', 'يأخذ', 'المعنى المستخدم في سياق الرواية: يأخذ', '/teɪk/'),
    (v_novel_id, 'tall', 'طويل القامة', 'المعنى المستخدم في سياق الرواية: طويل القامة', '/tɔːl/'),
    (v_novel_id, 'tells', 'يخبر', 'المعنى المستخدم في سياق الرواية: يخبر', '/telz/'),
    (v_novel_id, 'thanks', 'يشكر', 'المعنى المستخدم في سياق الرواية: يشكر', '/θæŋks/'),
    (v_novel_id, 'that', 'أن أو ذلك', 'المعنى المستخدم في سياق الرواية: أن أو ذلك', '/ðæt/'),
    (v_novel_id, 'the', 'أداة تعريف', 'المعنى المستخدم في سياق الرواية: أداة تعريف', '/ðə/'),
    (v_novel_id, 'their', 'لهم أو خاصتهم', 'المعنى المستخدم في سياق الرواية: لهم أو خاصتهم', '/ðer/'),
    (v_novel_id, 'them', 'هم أو إياهم', 'المعنى المستخدم في سياق الرواية: هم أو إياهم', '/ðem/'),
    (v_novel_id, 'there', 'هناك', 'المعنى المستخدم في سياق الرواية: هناك', '/ðer/'),
    (v_novel_id, 'they', 'هم', 'المعنى المستخدم في سياق الرواية: هم', '/ðeɪ/'),
    (v_novel_id, 'this', 'هذا', 'المعنى المستخدم في سياق الرواية: هذا', '/ðɪs/'),
    (v_novel_id, 'tiny', 'صغير جدًا', 'المعنى المستخدم في سياق الرواية: صغير جدًا', '/ˈtaɪni/'),
    (v_novel_id, 'to', 'إلى', 'المعنى المستخدم في سياق الرواية: إلى', '/tuː/'),
    (v_novel_id, 'together', 'معًا', 'المعنى المستخدم في سياق الرواية: معًا', '/təˈɡeðər/'),
    (v_novel_id, 'town', 'بلدة', 'المعنى المستخدم في سياق الرواية: بلدة', '/taʊn/'),
    (v_novel_id, 'treasure', 'كنز', 'المعنى المستخدم في سياق الرواية: كنز', '/ˈtreʒər/'),
    (v_novel_id, 'tree', 'شجرة', 'المعنى المستخدم في سياق الرواية: شجرة', '/triː/'),
    (v_novel_id, 'trees', 'أشجار', 'المعنى المستخدم في سياق الرواية: أشجار', '/triːz/'),
    (v_novel_id, 'under', 'تحت', 'المعنى المستخدم في سياق الرواية: تحت', '/ˈʌndər/'),
    (v_novel_id, 'up', 'إلى أعلى', 'المعنى المستخدم في سياق الرواية: إلى أعلى', '/ʌp/'),
    (v_novel_id, 'visit', 'يزور', 'المعنى المستخدم في سياق الرواية: يزور', '/ˈvɪzɪt/'),
    (v_novel_id, 'walk', 'يمشي', 'المعنى المستخدم في سياق الرواية: يمشي', '/wɔːk/'),
    (v_novel_id, 'walks', 'يمشي', 'المعنى المستخدم في سياق الرواية: يمشي', '/wɔːks/'),
    (v_novel_id, 'way', 'طريق', 'المعنى المستخدم في سياق الرواية: طريق', '/weɪ/'),
    (v_novel_id, 'we', 'نحن', 'المعنى المستخدم في سياق الرواية: نحن', '/wiː/'),
    (v_novel_id, 'whispers', 'يهمس', 'المعنى المستخدم في سياق الرواية: يهمس', '/ˈwɪspərz/'),
    (v_novel_id, 'who', 'من أو الذي', 'المعنى المستخدم في سياق الرواية: من أو الذي', '/huː/'),
    (v_novel_id, 'wing', 'جناح', 'المعنى المستخدم في سياق الرواية: جناح', '/wɪŋ/'),
    (v_novel_id, 'with', 'مع', 'المعنى المستخدم في سياق الرواية: مع', '/wɪð/'),
    (v_novel_id, 'wonderful', 'رائع', 'المعنى المستخدم في سياق الرواية: رائع', '/ˈwʌndərfəl/'),
    (v_novel_id, 'wooden', 'خشبي', 'المعنى المستخدم في سياق الرواية: خشبي', '/ˈwʊdn/')
  ON CONFLICT (novel_id, word) DO UPDATE SET arabic_meaning = EXCLUDED.arabic_meaning, context_meaning = EXCLUDED.context_meaning, transcription = EXCLUDED.transcription;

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
    WHERE novel_id = v_novel_id
    GROUP BY novel_id
  ) AS words
  WHERE novel.id = v_novel_id;
END $$;

-- The seed publishes this free novel so its chapters and novel_words are
-- readable under the RLS policies used by the reader.

