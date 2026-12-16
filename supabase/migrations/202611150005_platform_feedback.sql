create table if not exists public.platform_feedback (
  id uuid primary key default gen_random_uuid(),
  client_submission_id text not null unique,
  user_id uuid not null references auth.users(id) on delete cascade,
  student_name text not null check (char_length(trim(student_name)) >= 1),
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  platform_rating smallint not null check (platform_rating between 1 and 5),
  platform_feedback text not null check (char_length(trim(platform_feedback)) >= 3),
  lecturer_rating smallint not null check (lecturer_rating between 1 and 5),
  lecturer_feedback text not null check (char_length(trim(lecturer_feedback)) >= 3),
  learning_suggestion text not null check (char_length(trim(learning_suggestion)) >= 3),
  submitted_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create index if not exists platform_feedback_teacher_created_idx
  on public.platform_feedback (teacher_id, created_at desc);
create index if not exists platform_feedback_user_created_idx
  on public.platform_feedback (user_id, created_at desc);

alter table public.platform_feedback enable row level security;

drop policy if exists platform_feedback_insert_own on public.platform_feedback;
create policy platform_feedback_insert_own on public.platform_feedback
  for insert to authenticated
  with check (auth.uid() = user_id);

drop policy if exists platform_feedback_update_own on public.platform_feedback;
create policy platform_feedback_update_own on public.platform_feedback
  for update to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists platform_feedback_read_own on public.platform_feedback;
create policy platform_feedback_read_own on public.platform_feedback
  for select to authenticated
  using (auth.uid() = user_id);

grant select, insert, update on public.platform_feedback to authenticated;
