-- Educational PDFs are public Storage object paths (or direct public URLs).
alter table public.educational_videos
  add column if not exists pdf_attachments jsonb not null default '[]'::jsonb,
  add column if not exists exams jsonb not null default '[]'::jsonb;

comment on column public.educational_videos.pdf_attachments is
  'Array of {id,title,url,description}; url may be a path in educational-videos bucket or public HTTPS URL.';

-- Example:
-- update public.educational_videos
-- set pdf_attachments = '[{"id":"worksheet-1","title":"ملف التدريب","url":"video-id/worksheet.pdf"}]'::jsonb
-- where id = '<video-id>';
