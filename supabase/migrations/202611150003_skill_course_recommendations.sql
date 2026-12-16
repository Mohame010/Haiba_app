-- Skill-aware course recommendations.
-- Apply after 202611150002_english_placement_assessment.sql.

alter table public.courses
  add column if not exists recommended_skill text not null default 'overall',
  add column if not exists min_placement_score smallint not null default 0,
  add column if not exists max_placement_score smallint not null default 100;

alter table public.courses
  drop constraint if exists courses_recommended_skill_check,
  add constraint courses_recommended_skill_check
    check (recommended_skill in (
      'overall', 'pronunciation', 'reading', 'writing'
    )),
  drop constraint if exists courses_min_placement_score_check,
  add constraint courses_min_placement_score_check
    check (min_placement_score between 0 and 100),
  drop constraint if exists courses_max_placement_score_check,
  add constraint courses_max_placement_score_check
    check (max_placement_score between 0 and 100),
  drop constraint if exists courses_placement_score_range_check,
  add constraint courses_placement_score_range_check
    check (min_placement_score <= max_placement_score);

create index if not exists idx_courses_skill_level_score
  on public.courses (
    teacher_id,
    recommended_skill,
    level,
    min_placement_score,
    max_placement_score
  )
  where is_published = true;

comment on column public.courses.recommended_skill is
  'Placement skill targeted by the course: overall, pronunciation, reading, or writing.';
comment on column public.courses.min_placement_score is
  'Lowest placement percentage for which this course is recommended.';
comment on column public.courses.max_placement_score is
  'Highest placement percentage for which this course is recommended.';
