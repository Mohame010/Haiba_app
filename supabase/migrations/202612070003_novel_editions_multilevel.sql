-- Allow one PDF / text edition in novel_editions to cover multiple CEFR levels
-- (for example B1 and B2 together, displayed in the app as "B1 to B2").
-- Supports either:
--   1) A single row with `levels = array['B1','B2']` or `level = 'B1 to B2'` / `'B1-B2'`
--   2) Multiple rows sharing the same `pdf_url` (grouped automatically in the app)

alter table public.novel_editions
  drop constraint if exists novel_editions_level_check;

alter table public.novel_editions
  add column if not exists levels text[];

alter table public.novel_editions
  add constraint novel_editions_level_not_blank_check
  check (nullif(btrim(level), '') is not null);

comment on column public.novel_editions.levels is
  'Optional list of CEFR levels sharing this same file, e.g. ARRAY[''B1'', ''B2''].';
