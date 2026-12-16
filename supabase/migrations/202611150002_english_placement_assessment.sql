-- English placement assessment: per-skill results, student summary, and
-- course-level recommendations. Run this migration in Supabase before using
-- the assessment in the mobile application.

alter table public.students
  add column if not exists placement_overall_level text,
  add column if not exists pronunciation_level text,
  add column if not exists reading_level text,
  add column if not exists writing_level text,
  add column if not exists placement_completed_at timestamptz;

alter table public.courses
  add column if not exists level text;

comment on column public.courses.level is
  'English course level: beginner, intermediate, distinguished, or legendary';

create index if not exists idx_courses_published_level
  on public.courses (teacher_id, level)
  where is_published = true;

create table if not exists public.placement_assessment_attempts (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  pronunciation_score smallint not null
    check (pronunciation_score between 0 and 100),
  reading_score smallint not null
    check (reading_score between 0 and 100),
  writing_score smallint not null
    check (writing_score between 0 and 100),
  overall_score smallint not null
    check (overall_score between 0 and 100),
  pronunciation_level text not null
    check (pronunciation_level in ('beginner', 'intermediate', 'distinguished', 'legendary')),
  reading_level text not null
    check (reading_level in ('beginner', 'intermediate', 'distinguished', 'legendary')),
  writing_level text not null
    check (writing_level in ('beginner', 'intermediate', 'distinguished', 'legendary')),
  overall_level text not null
    check (overall_level in ('beginner', 'intermediate', 'distinguished', 'legendary')),
  answers jsonb not null default '{}'::jsonb,
  assessment_version smallint not null default 1,
  completed_at timestamptz not null default now()
);

create index if not exists idx_placement_attempts_student_completed
  on public.placement_assessment_attempts (student_id, completed_at desc);

alter table public.placement_assessment_attempts enable row level security;

drop policy if exists placement_attempts_select_own
  on public.placement_assessment_attempts;
create policy placement_attempts_select_own
  on public.placement_assessment_attempts
  for select
  to authenticated
  using (student_id = auth.uid());

drop policy if exists placement_attempts_insert_own
  on public.placement_assessment_attempts;
create policy placement_attempts_insert_own
  on public.placement_assessment_attempts
  for insert
  to authenticated
  with check (student_id = auth.uid());

create or replace function public.placement_level_for_score(p_score integer)
returns text
language sql
immutable
strict
set search_path = public
as $$
  select case
    when p_score >= 85 then 'legendary'
    when p_score >= 65 then 'distinguished'
    when p_score >= 40 then 'intermediate'
    else 'beginner'
  end;
$$;

create or replace function public.submit_placement_assessment(
  p_pronunciation_score integer,
  p_reading_score integer,
  p_writing_score integer,
  p_answers jsonb default '{}'::jsonb
)
returns public.placement_assessment_attempts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_student_id uuid := auth.uid();
  v_overall integer;
  v_attempt public.placement_assessment_attempts;
begin
  if v_student_id is null then
    raise exception 'Authentication is required';
  end if;

  if not exists (
    select 1 from public.students where id = v_student_id
  ) then
    raise exception 'Student profile was not found';
  end if;

  if p_pronunciation_score not between 0 and 100
     or p_reading_score not between 0 and 100
     or p_writing_score not between 0 and 100 then
    raise exception 'Assessment scores must be between 0 and 100';
  end if;

  v_overall := round(
    (p_pronunciation_score + p_reading_score + p_writing_score)::numeric / 3
  )::integer;

  insert into public.placement_assessment_attempts (
    student_id,
    pronunciation_score,
    reading_score,
    writing_score,
    overall_score,
    pronunciation_level,
    reading_level,
    writing_level,
    overall_level,
    answers
  ) values (
    v_student_id,
    p_pronunciation_score,
    p_reading_score,
    p_writing_score,
    v_overall,
    public.placement_level_for_score(p_pronunciation_score),
    public.placement_level_for_score(p_reading_score),
    public.placement_level_for_score(p_writing_score),
    public.placement_level_for_score(v_overall),
    coalesce(p_answers, '{}'::jsonb)
  )
  returning * into v_attempt;

  update public.students
  set placement_overall_level = v_attempt.overall_level,
      pronunciation_level = v_attempt.pronunciation_level,
      reading_level = v_attempt.reading_level,
      writing_level = v_attempt.writing_level,
      placement_completed_at = v_attempt.completed_at
  where id = v_student_id;

  return v_attempt;
end;
$$;

revoke all on function public.submit_placement_assessment(
  integer, integer, integer, jsonb
) from public;
grant execute on function public.submit_placement_assessment(
  integer, integer, integer, jsonb
) to authenticated;

grant select on public.placement_assessment_attempts to authenticated;

comment on table public.placement_assessment_attempts is
  'English placement assessment history; each retake creates a new immutable attempt.';
