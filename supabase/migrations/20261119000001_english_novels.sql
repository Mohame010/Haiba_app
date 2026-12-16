create table if not exists public.novels (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text not null default '',
  level text not null check (level in ('beginner', 'intermediate', 'advanced')),
  cover_url text,
  is_free boolean not null default false,
  is_published boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.novel_chapters (
  id uuid primary key default gen_random_uuid(),
  novel_id uuid not null references public.novels(id) on delete cascade,
  title text not null,
  sort_order int not null default 0,
  text text not null default '',
  translation text not null default '',
  audio_url text,
  unique(novel_id, sort_order)
);

create table if not exists public.novel_words (
  id uuid primary key default gen_random_uuid(),
  novel_id uuid not null references public.novels(id) on delete cascade,
  word text not null,
  arabic_meaning text not null default '',
  context_meaning text not null default '',
  transcription text not null default '',
  unique(novel_id, word)
);

create table if not exists public.acquired_novel_words (
  student_id uuid not null references auth.users(id) on delete cascade,
  novel_id uuid not null references public.novels(id) on delete cascade,
  word text not null,
  arabic_meaning text not null default '',
  context_meaning text not null default '',
  transcription text not null default '',
  created_at timestamptz not null default now(),
  primary key(student_id, novel_id, word)
);

create table if not exists public.novel_annotations (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references auth.users(id) on delete cascade,
  novel_id uuid not null references public.novels(id) on delete cascade,
  chapter_id uuid not null references public.novel_chapters(id) on delete cascade,
  selected_text text not null,
  annotation_type text not null check (annotation_type in ('highlight', 'note')),
  note text,
  created_at timestamptz not null default now()
);

create unique index if not exists novel_annotations_unique_student_selection
  on public.novel_annotations
  (student_id, chapter_id, selected_text, annotation_type);

alter table public.novels enable row level security;
alter table public.novel_chapters enable row level security;
alter table public.novel_words enable row level security;
alter table public.acquired_novel_words enable row level security;
alter table public.novel_annotations enable row level security;

create policy "published novels are readable" on public.novels for select using (is_published);
create policy "chapters of published novels are readable" on public.novel_chapters for select using (exists (select 1 from public.novels n where n.id = novel_id and n.is_published));
create policy "words of published novels are readable" on public.novel_words for select using (exists (select 1 from public.novels n where n.id = novel_id and n.is_published));
create policy "students manage own acquired words" on public.acquired_novel_words for all using (auth.uid() = student_id) with check (auth.uid() = student_id);
create policy "students manage own novel annotations" on public.novel_annotations for all using (auth.uid() = student_id) with check (auth.uid() = student_id);
