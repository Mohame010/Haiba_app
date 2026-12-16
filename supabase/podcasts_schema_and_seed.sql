-- ==============================================================================
-- Schema & Seed for Q360 Education Podcasts Feature
-- Run this in your Supabase SQL Editor: Dashboard -> SQL Editor -> New Query
-- ==============================================================================

-- 1. Create table podcasts
CREATE TABLE IF NOT EXISTS public.podcasts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    title TEXT NOT NULL,
    description TEXT,
    host TEXT DEFAULT 'بودكاست Q360',
    category TEXT DEFAULT 'تطوير الذات واللغة',
    audio_url TEXT NOT NULL,
    duration_seconds INTEGER NOT NULL DEFAULT 0,
    cover_url TEXT,
    audio_timestamps_url TEXT,
    audio_timestamps_data JSONB,
    text TEXT NOT NULL,
    translation TEXT NOT NULL,
    word_dictionary JSONB DEFAULT '{}'::jsonb,
    video_segments JSONB DEFAULT '[]'::jsonb,
    is_published BOOLEAN DEFAULT true,
    is_featured BOOLEAN DEFAULT false,
    is_audiobook BOOLEAN NOT NULL DEFAULT false,
    content_type TEXT NOT NULL DEFAULT 'podcast' CHECK (content_type IN ('podcast', 'audiobook')),
    storage_path TEXT,
    text_file_url TEXT,
    overview TEXT NOT NULL DEFAULT '',
    topics TEXT NOT NULL DEFAULT '',
    chapter_summaries JSONB NOT NULL DEFAULT '[]'::jsonb,
    level TEXT NOT NULL DEFAULT '',
    levels TEXT[] NOT NULL DEFAULT '{}',
    sort_order INTEGER DEFAULT 1,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

ALTER TABLE public.podcasts
  ADD COLUMN IF NOT EXISTS is_audiobook BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS content_type TEXT NOT NULL DEFAULT 'podcast',
  ADD COLUMN IF NOT EXISTS storage_path TEXT,
  ADD COLUMN IF NOT EXISTS text_file_url TEXT,
  ADD COLUMN IF NOT EXISTS overview TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS topics TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS chapter_summaries JSONB NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS level TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS levels TEXT[] NOT NULL DEFAULT '{}';

UPDATE public.podcasts
SET content_type = 'audiobook'
WHERE is_audiobook = true AND content_type <> 'audiobook';
UPDATE public.podcasts
SET is_audiobook = (content_type = 'audiobook')
WHERE is_audiobook IS DISTINCT FROM (content_type = 'audiobook');

ALTER TABLE public.podcasts
  DROP CONSTRAINT IF EXISTS podcasts_content_type_check;
ALTER TABLE public.podcasts
  ADD CONSTRAINT podcasts_content_type_check
  CHECK (content_type IN ('podcast', 'audiobook'));

CREATE INDEX IF NOT EXISTS idx_podcasts_levels ON public.podcasts USING GIN (levels);

-- 2. Performance indexes
CREATE INDEX IF NOT EXISTS idx_podcasts_is_published ON public.podcasts(is_published);
CREATE INDEX IF NOT EXISTS idx_podcasts_sort_order ON public.podcasts(sort_order);

-- 3. Row Level Security (RLS)
ALTER TABLE public.podcasts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public read access on podcasts" ON public.podcasts;
CREATE POLICY "Allow public read access on podcasts" 
ON public.podcasts FOR SELECT 
USING (is_published = true);

DROP POLICY IF EXISTS "Allow authenticated insert/update on podcasts" ON public.podcasts;
CREATE POLICY "Allow authenticated insert/update on podcasts" 
ON public.podcasts FOR ALL 
TO authenticated 
USING (true) 
WITH CHECK (true);

-- 4. Storage Bucket Setup for Podcasts Audio, Timestamps & Media
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'podcasts',
    'podcasts',
    true,
    209715200,
    array[
        'audio/mpeg',
        'audio/mp3',
        'audio/mp4',
        'audio/x-m4a',
        'audio/wav',
        'audio/x-wav',
        'audio/aac',
        'audio/ogg',
        'application/json',
        'text/plain',
        'image/jpeg',
        'image/png',
        'image/webp',
        'video/mp4'
    ]
)
ON CONFLICT (id) DO UPDATE SET
    public = true;

DROP POLICY IF EXISTS "Allow read storage objects for podcasts and novel audio" ON storage.objects;
CREATE POLICY "Allow read storage objects for podcasts and novel audio"
ON storage.objects FOR SELECT
USING (bucket_id IN ('podcasts', 'novel-audio'));

DROP POLICY IF EXISTS "Allow authenticated uploads on podcasts bucket" ON storage.objects;
CREATE POLICY "Allow authenticated uploads on podcasts bucket"
ON storage.objects FOR INSERT
TO authenticated
WITH CHECK (bucket_id = 'podcasts');

-- 5. Sample Seed Episodes with Full Audio, Transcripts, Aligned Arabic Translation, Video Segments, and Word Dictionaries
INSERT INTO public.podcasts (
    id,
    title,
    description,
    host,
    category,
    audio_url,
    duration_seconds,
    cover_url,
    text,
    translation,
    sort_order,
    is_featured,
    is_published,
    video_segments,
    word_dictionary
) VALUES 
(
    '11111111-1111-1111-1111-111111111111',
    'Mastering English Fluency & Confidence',
    'في هذه الحلقة نناقش أسرار التحدث بطلاقة وتجاوز الخوف من ارتكاب الأخطاء، وكيف تبني عادة الاستماع اليومي بشكل فعال وممتع.',
    'م. أحمد الشناوي & Sarah Jenkins',
    'اللغة والطلاقة',
    'https://ia800204.us.archive.org/11/items/hamlet_0911_librivox/hamlet_act1_scene1.mp3',
    312,
    'https://images.unsplash.com/photo-1590602847861-f357a9332bbc?q=80&w=800&auto=format&fit=crop',
    'Welcome everyone to another episode of Q360 English Podcast.
Today we are talking about how to speak English with confidence.
Most students know many grammar rules and thousands of words.
Yet when it is time to speak, fear takes over.
Why does this happen in real life conversations?
The secret is not studying more grammar rules.
The secret is immersion and listening to natural rhythms every single day.
When you listen actively, your brain absorbs the melody of sentences.
Start speaking today without waiting for perfection.
Mistakes are proof that you are learning and advancing.',
    'أهلاً بكم جميعاً في حلقة جديدة من بودكاست Q360 لتعلم الإنجليزية.
اليوم نتحدث عن كيفية التحدث باللغة الإنجليزية بكل ثقة واعتزاز.
معظم الطلاب يعرفون الكثير من قواعد اللغة وآلاف الكلمات.
ولكن عندما يحين وقت التحدث، يسيطر الخوف والتردد.
لماذا يحدث هذا الأمر في المحادثات الحقيقية واليومية؟
السر لا يكمن في دراسة المزيد والمزيد من القواعد الجافة.
السر الحقيقي هو الانغماس الكامل والاستماع للإيقاع الطبيعي للغة يومياً.
عندما تستمع بتركيز وتفاعل، يمتص عقلك لحن الجمل وتراكيبها.
ابدأ بالتحدث من اليوم دون انتظار الوصول إلى الكمال الزائف.
فالأخطاء هي الدليل الأكبر على أنك تتعلم وتتقدم إلى الأمام.',
    1,
    true,
    true,
    '[
        {
            "id": "seg-1",
            "title": "المقدمة وكسر حاجز الخوف",
            "video_url": "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4",
            "start_seconds": 0.0,
            "end_seconds": 60.0
        },
        {
            "id": "seg-2",
            "title": "طريقة الانغماس اللغوي اليومي",
            "video_url": "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4",
            "start_seconds": 61.0,
            "end_seconds": 190.0
        },
        {
            "id": "seg-3",
            "title": "الاستمرارية وتقبل الأخطاء",
            "video_url": "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerFun.mp4",
            "start_seconds": 191.0,
            "end_seconds": 312.0
        }
    ]'::jsonb,
    '{
        "fluency": {
            "word": "Fluency",
            "arabic_meaning": "الطلاقة وسلاسة التحدث",
            "context_meaning": "القدرة على التحدث بسهولة ودون تعثر",
            "transcription": "/ˈfluː.ən.si/"
        },
        "confidence": {
            "word": "Confidence",
            "arabic_meaning": "الثقة بالنفس",
            "context_meaning": "الشعور باليقين وعدم التردد",
            "transcription": "/ˈkɒn.fɪ.dəns/"
        },
        "immersion": {
            "word": "Immersion",
            "arabic_meaning": "الانغماس التام",
            "context_meaning": "إحاطة نفسك باللغة باستمرار",
            "transcription": "/ɪˈmɜː.ʃən/"
        },
        "perfection": {
            "word": "Perfection",
            "arabic_meaning": "الكمال والخلو من العيب",
            "context_meaning": "محاولة أن تكون بلا أي خطأ",
            "transcription": "/pəˈfek.ʃən/"
        },
        "mistakes": {
            "word": "Mistakes",
            "arabic_meaning": "أخطاء وهفوات",
            "context_meaning": "عثرات طبيعية أثناء رحلة التعلم",
            "transcription": "/mɪˈsteɪks/"
        }
    }'::jsonb
),
(
    '22222222-2222-2222-2222-222222222222',
    'Atomic Habits for High Achievers',
    'كيف تغير العادات الصغيرة النتائج الكبيرة في دراستك وتطوير مهاراتك اليومية بخطوات عملية ومثبتة علمياً.',
    'د. كريم عبد العزيز & James Clear',
    'تطوير الذات',
    'https://ia800204.us.archive.org/11/items/hamlet_0911_librivox/hamlet_act1_scene2.mp3',
    245,
    'https://images.unsplash.com/photo-1478737270239-2f02b77fc618?q=80&w=800&auto=format&fit=crop',
    'Small changes often appear to make no difference until you cross a critical threshold.
The most powerful outcomes of any compounding process are delayed.
You need to be patient with your daily routine.
Success is the product of daily habits not once-in-a-lifetime transformations.
Your outcomes are a lagging measure of your habits.
Your knowledge is a lagging measure of your learning habits.
What you repeat every day defines who you eventually become.',
    'غالباً ما تبدو التغييرات الصغيرة وكأنها بلا تأثير حتى تتجاوز نقطة التحول الحرجة.
إن أقوى النتائج لأي عملية تراكمية تتأخر دائماً في الظهور.
لذا يجب أن تتحلى بالصبر مع روتينك وعاداتك اليومية.
النجاح هو ثمرة العادات اليومية المنتظمة وليس التحولات الفجائية لمرة واحدة.
نتائجك الحالية هي مقياس متأخر لعاداتك السابقة.
وحصيلتك المعرفية هي مقياس متأخر لعاداتك في القراءة والتعلم.
ما تكرره كل يوم هو ما يحدد بدقة من ستكون في المستقبل.',
    2,
    false,
    true,
    '[
        {
            "id": "seg-2-1",
            "title": "قوة الأثر التراكمي",
            "video_url": "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/WeAreGoingOnBullrun.mp4",
            "start_seconds": 0.0,
            "end_seconds": 120.0
        },
        {
            "id": "seg-2-2",
            "title": "بناء الهوية عبر التكرار",
            "video_url": "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/WhatCarCanYouGetForAGrand.mp4",
            "start_seconds": 121.0,
            "end_seconds": 245.0
        }
    ]'::jsonb,
    '{
        "compounding": {
            "word": "Compounding",
            "arabic_meaning": "التراكم المتضاعف",
            "context_meaning": "تراكم النتائج مع مرور الوقت لتصبح هائلة",
            "transcription": "/kəmˈpaʊn.dɪŋ/"
        },
        "threshold": {
            "word": "Threshold",
            "arabic_meaning": "العتبة أو نقطة التحول",
            "context_meaning": "الحد الفاصل الذي تبدأ بعده النتائج في الظهور",
            "transcription": "/ˈθreʃ.həʊld/"
        },
        "habits": {
            "word": "Habits",
            "arabic_meaning": "عادات وسلوكيات يومية",
            "context_meaning": "أفعال نكررها تلقائياً",
            "transcription": "/ˈhæb.ɪts/"
        }
    }'::jsonb
)
ON CONFLICT (id) DO UPDATE SET
    title = EXCLUDED.title,
    description = EXCLUDED.description,
    host = EXCLUDED.host,
    audio_url = EXCLUDED.audio_url,
    duration_seconds = EXCLUDED.duration_seconds,
    cover_url = EXCLUDED.cover_url,
    text = EXCLUDED.text,
    translation = EXCLUDED.translation,
    video_segments = EXCLUDED.video_segments,
    word_dictionary = EXCLUDED.word_dictionary;
