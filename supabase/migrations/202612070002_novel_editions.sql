-- One novel can have several reading editions (for example A2, B1 and B2).
-- A text URL is optional when the PDF contains selectable text.
create table if not exists public.novel_editions (
  id uuid primary key default gen_random_uuid(),
  novel_id uuid not null references public.novels(id) on delete cascade,
  level text not null check (level in ('A1','A2',,'C1','C2')),
  pdf_url text,
  text_file_url text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  constraint novel_editions_source_check check (
    nullif(btrim(coalesce(pdf_url, '')), '') is not null or
    nullif(btrim(coalesce(text_file_url, '')), '') is not null
  ),
  unique (novel_id, level)
);

create index if not exists novel_editions_novel_order_idx
  on public.novel_editions (novel_id, sort_order, level);

alter table public.novel_editions enable row level security;
create policy novel_editions_read_published on public.novel_editions
  for select using (
    exists (select 1 from public.novels n
            where n.id = novel_id and n.is_published)
  );

comment on table public.novel_editions is
  'Reading editions by CEFR level. Example: insert into public.novel_editions (novel_id, level, pdf_url) values (''NOVEL_UUID'', ''A2'', ''https://example.com/a2.pdf'');';
