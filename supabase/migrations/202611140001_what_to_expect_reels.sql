-- Public short-form videos shown before authentication.
create table if not exists public.reels (
  id uuid primary key default gen_random_uuid(),
  sequence_id bigint generated always as identity unique,
  title text not null check (char_length(trim(title)) between 1 and 120),
  description text not null default '' check (char_length(description) <= 500),
  video_url text not null check (video_url ~* '^https?://'),
  thumbnail_url text check (thumbnail_url is null or thumbnail_url ~* '^https?://'),
  duration_seconds integer not null check (duration_seconds between 1 and 90),
  likes_count integer not null default 0 check (likes_count >= 0),
  is_published boolean not null default false,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists reels_public_feed_idx
  on public.reels (sequence_id desc)
  where is_published = true;

create table if not exists public.reel_likes (
  reel_id uuid not null references public.reels(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (reel_id, user_id)
);

create index if not exists reel_likes_user_idx
  on public.reel_likes (user_id, reel_id);

alter table public.reels enable row level security;
alter table public.reel_likes enable row level security;

drop policy if exists reels_read_published on public.reels;
create policy reels_read_published on public.reels
  for select to anon, authenticated
  using (is_published = true);

drop policy if exists reel_likes_read_own on public.reel_likes;
create policy reel_likes_read_own on public.reel_likes
  for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists reel_likes_insert_own on public.reel_likes;
create policy reel_likes_insert_own on public.reel_likes
  for insert to authenticated
  with check (auth.uid() = user_id);

drop policy if exists reel_likes_delete_own on public.reel_likes;
create policy reel_likes_delete_own on public.reel_likes
  for delete to authenticated
  using (auth.uid() = user_id);

create or replace function public.sync_reel_likes_count()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    update public.reels set likes_count = likes_count + 1 where id = new.reel_id;
    return new;
  end if;
  update public.reels
     set likes_count = greatest(likes_count - 1, 0)
   where id = old.reel_id;
  return old;
end;
$$;

drop trigger if exists reel_likes_count_trigger on public.reel_likes;
create trigger reel_likes_count_trigger
after insert or delete on public.reel_likes
for each row execute function public.sync_reel_likes_count();

create or replace function public.get_random_reel()
returns setof public.reels
language sql
stable
security invoker
set search_path = public
as $$
  select r.*
    from public.reels r
   where r.is_published = true
   order by random()
   limit 1;
$$;

grant execute on function public.get_random_reel() to anon, authenticated;
grant select on public.reels to anon, authenticated;
grant select, insert, delete on public.reel_likes to authenticated;
