-- شغّل هذا الملف بعد:
-- supabase/migrations/20261119000001_english_novels.sql
-- النصوص أصلية ومناسبة للتجربة والتعليم.

do $$
declare
  lost_key_id uuid := gen_random_uuid();
  new_friend_id uuid := gen_random_uuid();
  rainy_day_id uuid := gen_random_uuid();

  lost_key_ch1 uuid := gen_random_uuid();
  lost_key_ch2 uuid := gen_random_uuid();
  lost_key_ch3 uuid := gen_random_uuid();
  new_friend_ch1 uuid := gen_random_uuid();
  new_friend_ch2 uuid := gen_random_uuid();
  new_friend_ch3 uuid := gen_random_uuid();
  rainy_day_ch1 uuid := gen_random_uuid();
  rainy_day_ch2 uuid := gen_random_uuid();
  rainy_day_ch3 uuid := gen_random_uuid();
begin
  insert into public.novels
    (id, title, description, level, is_free, is_published)
  values
    (lost_key_id, 'The Lost Key', 'A student finds an old key and looks for its owner.', 'beginner', true, true),
    (new_friend_id, 'A New Friend', 'A new student discovers that one kind person can change a difficult day.', 'beginner', false, true),
    (rainy_day_id, 'The Rainy Day', 'A young traveler finds a warm secret in a small village.', 'intermediate', false, true);

  insert into public.novel_chapters
    (id, novel_id, title, sort_order, text, translation)
  values
    (lost_key_ch1, lost_key_id, 'Chapter 1: The Key', 1,
     'Mia walked through the school garden. Near a small tree, she saw something bright. It was an old silver key. Mia picked it up and looked around.',
     'مشت ميا في حديقة المدرسة. بالقرب من شجرة صغيرة، رأت شيئًا لامعًا. كان مفتاحًا فضيًا قديمًا. التقطت ميا المفتاح ونظرت حولها.'),
    (lost_key_ch2, lost_key_id, 'Chapter 2: The Search', 2,
     'Mia asked her teacher about the key. The teacher remembered a small music room at the end of the hall. The room had been closed for many years.',
     'سألت ميا معلمتها عن المفتاح. تذكرت المعلمة غرفة موسيقى صغيرة في نهاية الممر. كانت الغرفة مغلقة منذ سنوات كثيرة.'),
    (lost_key_ch3, lost_key_id, 'Chapter 3: The Door', 3,
     'The key opened the music room. Inside, Mia found an old piano and a box of school photos. She gave the photos to the teacher. Everyone was happy to see the memories again.',
     'فتح المفتاح غرفة الموسيقى. في الداخل، وجدت ميا بيانو قديمًا وصندوقًا من صور المدرسة. أعطت الصور للمعلمة. كان الجميع سعيدًا برؤية الذكريات مرة أخرى.'),

    (new_friend_ch1, new_friend_id, 'Chapter 1: A New School', 1,
     'Lina came to a new school on Monday. She knew nobody. At lunch, she sat alone and opened her small book.',
     'ذهبت لينا إلى مدرسة جديدة يوم الاثنين. لم تكن تعرف أحدًا. وقت الغداء، جلست وحدها وفتحت كتابها الصغير.'),
    (new_friend_ch2, new_friend_id, 'Chapter 2: The Kind Girl', 2,
     'A girl named Sara sat beside Lina. Sara asked about the book. Lina smiled and told her the story. Soon, they were talking like old friends.',
     'جلست فتاة تُدعى سارة بجانب لينا. سألت سارة عن الكتاب. ابتسمت لينا وأخبرتها بالقصة. وسرعان ما بدأتا تتحدثان كصديقتين قديمتين.'),
    (new_friend_ch3, new_friend_id, 'Chapter 3: Together', 3,
     'The next day, Lina and Sara worked on a school project. They shared ideas and helped each other. Lina no longer felt alone. She had found a new friend.',
     'في اليوم التالي، عملت لينا وسارة على مشروع مدرسي. تقاسمتا الأفكار وساعدت كل منهما الأخرى. لم تعد لينا تشعر بالوحدة. لقد وجدت صديقة جديدة.'),

    (rainy_day_ch1, rainy_day_id, 'Chapter 1: The Storm', 1,
     'Omar was traveling to a quiet village when the sky became dark. Heavy rain covered the road. He left his bicycle near a tree and walked toward the village.',
     'كان عمر مسافرًا إلى قرية هادئة عندما أصبحت السماء مظلمة. غطى المطر الغزير الطريق. ترك دراجته بالقرب من شجرة ومشى نحو القرية.'),
    (rainy_day_ch2, rainy_day_id, 'Chapter 2: The Warm House', 2,
     'An old woman saw Omar outside. She invited him into her house and gave him hot tea. On the wall, Omar noticed a painting of the same road.',
     'رأت امرأة عجوز عمر في الخارج. دعته إلى منزلها وقدمت له شايًا ساخنًا. على الحائط، لاحظ عمر لوحة للطريق نفسه.'),
    (rainy_day_ch3, rainy_day_id, 'Chapter 3: The Story', 3,
     'The woman explained that her husband had painted the road every rainy year. The painting showed how the village changed. When the rain stopped, Omar thanked her and continued his journey with a new story.',
     'شرحت المرأة أن زوجها كان يرسم الطريق في كل عام ممطر. كانت اللوحة تُظهر كيف تغيرت القرية. عندما توقف المطر، شكرها عمر وأكمل رحلته بقصة جديدة.');

  UPDATE public.novel_chapters
  SET
    text = regexp_replace(text, '([.!?]) +', E'\\1\n', 'g'),
    translation = regexp_replace(translation, '([.!?]) +', E'\\1\n', 'g')
  WHERE novel_id IN (lost_key_id, new_friend_id, rainy_day_id);

  insert into public.novel_words
    (novel_id, word, arabic_meaning, context_meaning, transcription)
  values
    (lost_key_id, 'bright', 'لامع', 'شيء يضيء أو يعكس الضوء', '/braɪt/'),
    (lost_key_id, 'silver', 'فضي', 'لونه مثل معدن الفضة', '/ˈsɪlvər/'),
    (lost_key_id, 'hall', 'ممر', 'منطقة طويلة داخل مبنى', '/hɔːl/'),
    (lost_key_id, 'closed', 'مغلق', 'غير مفتوح', '/kloʊzd/'),
    (lost_key_id, 'memories', 'ذكريات', 'أشياء نتذكرها من الماضي', '/ˈmeməriz/'),

    (new_friend_id, 'alone', 'وحيد', 'بدون أشخاص آخرين', '/əˈloʊn/'),
    (new_friend_id, 'opened', 'فتح', 'جعل الشيء غير مغلق', '/ˈoʊpənd/'),
    (new_friend_id, 'beside', 'بجانب', 'إلى جوار شخص أو شيء', '/bɪˈsaɪd/'),
    (new_friend_id, 'shared', 'شارك', 'استخدم الشيء مع شخص آخر', '/ʃerd/'),
    (new_friend_id, 'project', 'مشروع', 'عمل يتم إنجازه لهدف معين', '/ˈprɑːdʒekt/'),

    (rainy_day_id, 'traveling', 'مسافر', 'ينتقل من مكان إلى آخر', '/ˈtrævəlɪŋ/'),
    (rainy_day_id, 'heavy', 'غزير / ثقيل', 'كبير في الكمية أو القوة', '/ˈhevi/'),
    (rainy_day_id, 'invited', 'دعا', 'طلب من شخص أن يأتي', '/ɪnˈvaɪtɪd/'),
    (rainy_day_id, 'painting', 'لوحة', 'صورة مرسومة بالألوان', '/ˈpeɪntɪŋ/'),
    (rainy_day_id, 'journey', 'رحلة', 'السفر من مكان إلى آخر', '/ˈdʒɜːrni/');
end $$;
