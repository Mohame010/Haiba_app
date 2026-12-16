-- Migration: Add video support (full video and timed video segments) to Novels and Novel Chapters
-- Date: 2026-11-24

-- 1. Add video columns to `novels`
alter table public.novels
  add column if not exists video_url text,
  add column if not exists video_segments jsonb default '[]'::jsonb;

-- 2. Add video columns to `novel_chapters`
alter table public.novel_chapters
  add column if not exists video_url text,
  add column if not exists video_segments jsonb default '[]'::jsonb;

-- Comments explaining the columns:
comment on column public.novels.video_url is
  'Default background video URL for the whole novel (used if chapter has no video).';

comment on column public.novels.video_segments is
  'Default timed video segments for the novel: [{"start_seconds": 0, "end_seconds": 60, "video_url": "...", "title": "Intro"}].';

comment on column public.novel_chapters.video_url is
  'Background video URL specifically for this chapter.';

comment on column public.novel_chapters.video_segments is
  'Timed video segments for this chapter: [{"start_seconds": 0, "end_seconds": 45, "video_url": "...", "title": "المشهد الأول"}].';














-- ============================================================================
-- أمثلة للاستخدام في Supabase SQL Editor:
-- ============================================================================

-- مثال 1: إضافة فيديو واحد لكامل الفصل
-- UPDATE public.novel_chapters
-- SET video_url = 'https://uzcikwdwnbxmqwulagxk.supabase.co/storage/v1/object/public/videos/1116.mp4'
-- WHERE id = '<رقم_الفصل>';

-- مثال 2: إضافة مقاطع فيديو متعددة بتوقيتات محددة للفصل (مشهد يبدأ وينتهي في وقت معين)
-- UPDATE public.novel_chapters
-- SET video_segments = '[
--   {
--     "title": "المشهد الأول: المقدمة",
--     "video_url": "https://uzcikwdwnbxmqwulagxk.supabase.co/storage/v1/object/public/videos/scene1.mp4",
--     "start_seconds": 0,
--     "end_seconds": 60
--   },
--   {
--     "title": "المشهد الثاني: الحوار والمواجهة",
--     "video_url": "https://uzcikwdwnbxmqwulagxk.supabase.co/storage/v1/object/public/videos/scene2.mp4",
--     "start_seconds": 60,
--     "end_seconds": 180
--   }
-- ]'::jsonb
-- WHERE id = '<رقم_الفصل>';

-- مثال 3: إضافة فيديو عام لكامل الرواية (يعمل مع أي فصل ليس له فيديو خاص)
-- UPDATE public.novels
-- SET video_url = 'https://uzcikwdwnbxmqwulagxk.supabase.co/storage/v1/object/public/videos/ambient_novel.mp4'
-- WHERE id = '<رقم_الرواية>';
