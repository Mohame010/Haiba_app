create unique index if not exists novel_chapters_id_novel_unique
  on public.novel_chapters (id, novel_id);

create table if not exists public.novel_chapter_questions (
  id uuid primary key default gen_random_uuid(),
  novel_id uuid not null references public.novels(id) on delete cascade,
  chapter_id uuid not null,
  question text not null check (char_length(btrim(question)) > 0),
  options jsonb not null
    check (jsonb_typeof(options) = 'array' and jsonb_array_length(options) >= 2),
  correct_index integer not null
    check (correct_index >= 0 and correct_index < jsonb_array_length(options)),
  explanation text not null default '',
  evidence_text text,
  question_type text not null default 'mcq'
    check (question_type in ('mcq', 'tf', 'true_false', 'quote')),
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  constraint novel_chapter_questions_chapter_fk
    foreign key (chapter_id, novel_id)
    references public.novel_chapters(id, novel_id) on delete cascade,
  constraint novel_chapter_questions_chapter_order_unique
    unique (chapter_id, sort_order)
);

create unique index if not exists novel_chapter_questions_chapter_order_unique
  on public.novel_chapter_questions (chapter_id, sort_order);

create index if not exists novel_chapter_questions_novel_order_idx
  on public.novel_chapter_questions (novel_id, sort_order);

alter table public.novel_chapter_questions enable row level security;

drop policy if exists "published novel chapter questions are readable"
  on public.novel_chapter_questions;
create policy "published novel chapter questions are readable"
  on public.novel_chapter_questions
  for select
  using (
    exists (
      select 1
      from public.novels n
      where n.id = novel_chapter_questions.novel_id
        and n.is_published
    )
  );

grant select on public.novel_chapter_questions to anon, authenticated;
