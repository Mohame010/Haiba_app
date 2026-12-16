-- The most recent lesson watched by each student, used by Home "continue".

create table if not exists public.student_learning_activity (
  student_id uuid primary key references auth.users(id) on delete cascade,
  lecture_id uuid not null references public.lectures(id) on delete cascade,
  position_seconds integer not null default 0 check (position_seconds >= 0),
  duration_seconds integer not null default 0 check (duration_seconds >= 0),
  updated_at timestamptz not null default now()
);

alter table public.student_learning_activity enable row level security;

drop policy if exists student_learning_activity_select_own
  on public.student_learning_activity;
create policy student_learning_activity_select_own
  on public.student_learning_activity for select to authenticated
  using (student_id = auth.uid());

drop policy if exists student_learning_activity_insert_own
  on public.student_learning_activity;
create policy student_learning_activity_insert_own
  on public.student_learning_activity for insert to authenticated
  with check (student_id = auth.uid());

drop policy if exists student_learning_activity_update_own
  on public.student_learning_activity;
create policy student_learning_activity_update_own
  on public.student_learning_activity for update to authenticated
  using (student_id = auth.uid())
  with check (student_id = auth.uid());

grant select, insert, update on public.student_learning_activity to authenticated;

notify pgrst, 'reload schema';
