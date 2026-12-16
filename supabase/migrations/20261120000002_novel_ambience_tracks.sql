create table if not exists public.novel_ambience_tracks (
  id uuid primary key default gen_random_uuid(),
  category text not null,
  title text not null,
  storage_path text not null unique,
  sort_order int not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint novel_ambience_tracks_category_check check (category in ('rain','birds','water','sea','fire','focus'))
);

create index if not exists novel_ambience_tracks_category_order_idx
  on public.novel_ambience_tracks(category, sort_order);

alter table public.novel_ambience_tracks enable row level security;
create policy "published ambience tracks are readable"
  on public.novel_ambience_tracks for select to authenticated
  using (is_active = true);

insert into public.novel_ambience_tracks(category, title, storage_path, sort_order)
values
  ('rain', 'صوت المطر', 'rain.wav', 0),
  ('birds', 'صوت العصافير', 'birds.wav', 0),
  ('birds', 'صوت عصافير ٢', 'birds_2.wav', 1),
  ('water', 'صوت المياه', 'water.wav', 0),
  ('sea', 'صوت البحر', 'sea.wav', 0),
  ('fire', 'صوت النار', 'fire.wav', 0)
on conflict (storage_path) do nothing;
