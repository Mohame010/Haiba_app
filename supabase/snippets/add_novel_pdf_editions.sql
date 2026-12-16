-- Run the migration 202612070002_novel_editions.sql first.
-- Replace the UUID and URLs with your novel and PDF files.
-- PDF files with selectable text can be used without text_file_url.
-- For image-only/scanned PDFs, provide a matching UTF-8 text_file_url.

insert into public.novel_editions (novel_id, level, pdf_url, text_file_url, sort_order)
values
  ('00000000-0000-0000-0000-000000000000', 'A2', 'https://example.com/novel-a2.pdf', null, 1),
  ('00000000-0000-0000-0000-000000000000', 'B1', 'https://example.com/novel-b1.pdf', null, 2),
  ('00000000-0000-0000-0000-000000000000', 'B2', 'https://example.com/novel-b2.pdf', null, 3)
on conflict (novel_id, level) do update set
  pdf_url = excluded.pdf_url,
  text_file_url = excluded.text_file_url,
  sort_order = excluded.sort_order;
