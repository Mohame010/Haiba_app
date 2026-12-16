alter table public.podcasts
  add column if not exists pdf_attachments jsonb not null default '[]'::jsonb,
  add column if not exists exams jsonb not null default '[]'::jsonb;

notify pgrst, 'reload schema';
