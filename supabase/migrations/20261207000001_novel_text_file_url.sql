-- Optional canonical source for novels whose chapter text is maintained in a
-- single uploaded text file (for example: Chapter 1, Chapter 2, ...).
alter table public.novels
  add column if not exists novel_text_file_url text;

comment on column public.novels.novel_text_file_url is
  'Public URL of the plain-text novel source. The app parses chapter headings and caches the file locally.';
