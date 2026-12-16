-- Educational Videos & Interviews table
create table if not exists public.educational_videos (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text not null default '',
  speaker_name text not null default '',
  category text not null default 'مقابلات تعليمية',
  video_url text not null,
  thumbnail_url text,
  duration_seconds integer not null default 0,
  subtitle_text text not null default '',
  subtitle_url text,
  translation_text text not null default '',
  timestamps_json jsonb,
  timestamps_url text,
  word_dictionary jsonb not null default '{}'::jsonb,
  speaker_names jsonb not null default '{}'::jsonb,
  is_published boolean not null default true,
  is_featured boolean not null default false,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

alter table public.educational_videos enable row level security;

drop policy if exists "Published educational videos are viewable by everyone"
  on public.educational_videos;

create policy "Published educational videos are viewable by everyone"
  on public.educational_videos
  for select
  using (is_published = true);

create index if not exists idx_educational_videos_published_sort
  on public.educational_videos (is_published, sort_order, created_at desc);
