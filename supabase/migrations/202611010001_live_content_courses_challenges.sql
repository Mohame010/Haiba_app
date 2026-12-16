-- Live content, courses, support and challenges for Q360 Education.
-- Run after the base students/education schema migrations.

create extension if not exists pgcrypto;

-- The application is currently scoped to this teacher.
create table if not exists public.teachers (
  id uuid primary key default gen_random_uuid(),
  name text not null default '',
  title text,
  subject text,
  phone text,
  stages jsonb not null default '[]'::jsonb,
  grades jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);

alter table public.teachers add column if not exists name text not null default '';
alter table public.teachers add column if not exists title text;
alter table public.teachers add column if not exists subject text;
alter table public.teachers add column if not exists phone text;
alter table public.teachers add column if not exists stages jsonb not null default '[]'::jsonb;
alter table public.teachers add column if not exists grades jsonb not null default '[]'::jsonb;

insert into public.teachers (
  id, name, title, subject, phone, stages, grades
)
values (
  '11111111-1111-1111-1111-111111111111',
  'مستر أحمد عبدالمنعم هيبة',
  'مدرس ومترجم معتمد للغة الإنجليزية',
  'اللغة الإنجليزية',
  '01000000000',
  '["إعدادي", "ثانوي", "بكالوريا"]'::jsonb,
  '["الصف الأول الثانوي", "الصف الثاني الثانوي", "الصف الثالث الثانوي"]'::jsonb
)
on conflict (id) do update set
  name = excluded.name,
  title = excluded.title,
  subject = excluded.subject,
  phone = excluded.phone,
  stages = excluded.stages,
  grades = excluded.grades;

create table if not exists public.app_settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

insert into public.app_settings (key, value)
values (
  'student_support',
  '{"phone":"01000000000","whatsapp":"201000000000","available_hours":"يومياً من 10 صباحاً إلى 10 مساءً"}'::jsonb
)
on conflict (key) do update set value = excluded.value, updated_at = now();

create table if not exists public.home_banners (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  title text not null,
  subtitle text not null default '',
  button_text text not null default 'عرض التفاصيل',
  image_url text,
  action_route text,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.home_banners add column if not exists teacher_id uuid references public.teachers(id) on delete cascade;
alter table public.home_banners add column if not exists title text not null default '';
alter table public.home_banners add column if not exists subtitle text not null default '';
alter table public.home_banners add column if not exists button_text text not null default 'عرض التفاصيل';
alter table public.home_banners add column if not exists image_url text;
alter table public.home_banners add column if not exists action_route text;
alter table public.home_banners add column if not exists sort_order integer not null default 0;
alter table public.home_banners add column if not exists is_active boolean not null default true;

insert into public.home_banners (
  id, teacher_id, title, subtitle, button_text, action_route, sort_order
)
values
  ('a1111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111', 'ابدأ كورس تأسيس اللغة الإنجليزية', 'شرح مبسط وتدريبات متدرجة مع مستر أحمد عبدالمنعم هيبة', 'عرض الكورس', '/lectures', 1),
  ('a2222222-2222-2222-2222-222222222222', '11111111-1111-1111-1111-111111111111', 'تحدي الأسبوع في الإنجليزي', 'حل أسئلة التحدي والترجمة واجمع نقاطاً إضافية', 'ابدأ التحدي', '/exams', 2)
on conflict (id) do update set
  title = excluded.title,
  subtitle = excluded.subtitle,
  button_text = excluded.button_text,
  action_route = excluded.action_route,
  sort_order = excluded.sort_order,
  is_active = true;

create table if not exists public.lectures (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid references public.teachers(id) on delete cascade,
  title text not null default '',
  description text,
  stage text,
  grade text,
  subject text,
  chapter text,
  lesson_number text,
  price numeric(10, 2) not null default 0,
  center_price numeric(10, 2) not null default 0,
  thumbnail_url text,
  is_published boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.lectures add column if not exists teacher_id uuid references public.teachers(id) on delete cascade;
alter table public.lectures add column if not exists title text not null default '';
alter table public.lectures add column if not exists description text;
alter table public.lectures add column if not exists stage text;
alter table public.lectures add column if not exists grade text;
alter table public.lectures add column if not exists subject text;
alter table public.lectures add column if not exists chapter text;
alter table public.lectures add column if not exists lesson_number text;
alter table public.lectures add column if not exists price numeric(10, 2) not null default 0;
alter table public.lectures add column if not exists center_price numeric(10, 2) not null default 0;
alter table public.lectures add column if not exists thumbnail_url text;
alter table public.lectures add column if not exists is_published boolean not null default true;
alter table public.lectures add column if not exists level text;
do $$
begin
  alter table public.lectures alter column level drop not null;
exception
  when others then null;
end $$;

create table if not exists public.lecture_contents (
  id uuid primary key default gen_random_uuid(),
  lecture_id uuid not null references public.lectures(id) on delete cascade,
  content_type text not null default 'video',
  title text not null,
  subtitle text not null default '',
  file_url text,
  duration_seconds integer not null default 0,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

alter table public.lecture_contents add column if not exists content_type text not null default 'video';
alter table public.lecture_contents add column if not exists title text;
alter table public.lecture_contents add column if not exists subtitle text not null default '';
alter table public.lecture_contents add column if not exists file_url text;
alter table public.lecture_contents add column if not exists duration_seconds integer not null default 0;
alter table public.lecture_contents add column if not exists sort_order integer not null default 0;

insert into public.lectures (
  id, teacher_id, title, description, stage, grade, subject, chapter,
  lesson_number, price, center_price, is_published
)
values
  ('21111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111', 'أساسيات قواعد اللغة الإنجليزية', 'تكوين الجملة واستخدام الأزمنة الأساسية بطريقة احترافية.', 'ثانوي', 'الصف الأول الثانوي', 'اللغة الإنجليزية', 'قواعد اللغة الإنجليزية', 'الدرس 1', 0, 0, true),
  ('22222222-2222-2222-2222-222222222222', '11111111-1111-1111-1111-111111111111', 'مهارات وتقنيات الترجمة المعتمدة', 'أسرار الترجمة الدقيقة من وإلى الإنجليزية وتجنب الأخطاء الشائعة.', 'ثانوي', 'الصف الأول الثانوي', 'اللغة الإنجليزية', 'فنون الترجمة', 'الدرس 2', 0, 0, true)
on conflict (id) do update set
  teacher_id = excluded.teacher_id,
  title = excluded.title,
  description = excluded.description,
  stage = excluded.stage,
  grade = excluded.grade,
  subject = excluded.subject,
  chapter = excluded.chapter,
  lesson_number = excluded.lesson_number,
  price = excluded.price,
  is_published = true;

insert into public.lecture_contents (
  id, lecture_id, content_type, title, subtitle, file_url, duration_seconds, sort_order
)
values
  ('c1111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111111', 'video', 'شرح أساسيات تكوين الجملة', 'فيديو تعليمي', 'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4', 10, 1),
  ('c2222222-2222-2222-2222-222222222222', '22222222-2222-2222-2222-222222222222', 'video', 'شرح تقنيات الترجمة المعتمدة', 'فيديو تعليمي', 'https://flutter.github.io/assets-for-api-docs/assets/videos/butterfly.mp4', 10, 1)
on conflict (id) do update set
  title = excluded.title,
  subtitle = excluded.subtitle,
  file_url = excluded.file_url,
  duration_seconds = excluded.duration_seconds,
  sort_order = excluded.sort_order;

create table if not exists public.courses (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  title text not null,
  description text not null default '',
  stage text,
  grade text,
  thumbnail_url text,
  price numeric(10, 2) not null default 0,
  is_published boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.courses add column if not exists teacher_id uuid references public.teachers(id) on delete cascade;
alter table public.courses add column if not exists title text not null default '';
alter table public.courses add column if not exists description text not null default '';
alter table public.courses add column if not exists stage text;
alter table public.courses add column if not exists grade text;
alter table public.courses add column if not exists thumbnail_url text;
alter table public.courses add column if not exists price numeric(10, 2) not null default 0;
alter table public.courses add column if not exists is_published boolean not null default true;
alter table public.courses add column if not exists level text;
alter table public.courses add column if not exists created_at timestamptz not null default now();

do $$
begin
  alter table public.courses alter column level drop not null;
exception
  when others then null;
end $$;

create table if not exists public.course_lectures (
  course_id uuid not null references public.courses(id) on delete cascade,
  lecture_id uuid not null references public.lectures(id) on delete cascade,
  sort_order integer not null default 0,
  primary key (course_id, lecture_id)
);

alter table public.course_lectures add column if not exists sort_order integer not null default 0;

create table if not exists public.course_enrollments (
  course_id uuid not null references public.courses(id) on delete cascade,
  student_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'active' check (status in ('active', 'cancelled')),
  enrolled_at timestamptz not null default now(),
  primary key (course_id, student_id)
);

alter table public.course_enrollments add column if not exists status text not null default 'active';
alter table public.course_enrollments add column if not exists enrolled_at timestamptz not null default now();

insert into public.courses (
  id, teacher_id, title, description, stage, grade, level, price, is_published
)
values (
  '31111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111111',
  'كورس تأسيس اللغة الإنجليزية والترجمة',
  'كورس مجاني شامل لتأسيس الطالب في القواعد، مهارات التحدث، وأصول الترجمة المعتمدة.',
  'ثانوي',
  null,
  'ثانوي',
  0,
  true
)
on conflict (id) do update set
  title = excluded.title,
  description = excluded.description,
  stage = excluded.stage,
  level = excluded.level,
  price = excluded.price,
  is_published = true;

insert into public.course_lectures (course_id, lecture_id, sort_order)
values
  ('31111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111111', 1),
  ('31111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', 2)
on conflict (course_id, lecture_id) do update set sort_order = excluded.sort_order;

create table if not exists public.exams (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid references public.teachers(id) on delete cascade,
  lecture_id uuid references public.lectures(id) on delete cascade,
  title text not null default '',
  description text,
  chapter text,
  stage text,
  grade text,
  duration_minutes integer not null default 15,
  total_score integer not null default 0,
  pass_score integer not null default 0,
  questions_count integer not null default 0,
  allow_resume boolean not null default true,
  is_published boolean not null default true,
  exam_type text not null default 'exam',
  created_at timestamptz not null default now()
);

alter table public.exams add column if not exists teacher_id uuid references public.teachers(id) on delete cascade;
alter table public.exams add column if not exists lecture_id uuid references public.lectures(id) on delete cascade;
alter table public.exams add column if not exists title text not null default '';
alter table public.exams add column if not exists description text;
alter table public.exams add column if not exists chapter text;
alter table public.exams add column if not exists stage text;
alter table public.exams add column if not exists grade text;
alter table public.exams add column if not exists duration_minutes integer not null default 15;
alter table public.exams add column if not exists total_score integer not null default 0;
alter table public.exams add column if not exists pass_score integer not null default 0;
alter table public.exams add column if not exists questions_count integer not null default 0;
alter table public.exams add column if not exists allow_resume boolean not null default true;
alter table public.exams add column if not exists is_published boolean not null default true;
alter table public.exams add column if not exists exam_type text not null default 'exam';
alter table public.exams add column if not exists level text;
do $$
begin
  alter table public.exams alter column level drop not null;
exception
  when others then null;
end $$;
do $$
begin
  alter table public.exams alter column lecture_id drop not null;
exception
  when others then null;
end $$;
do $$
begin
  alter table public.exams alter column total_grade drop not null;
exception
  when others then null;
end $$;
alter table public.exams drop constraint if exists exams_exam_type_check;
alter table public.exams add constraint exams_exam_type_check check (exam_type in ('exam', 'challenge'));

create table if not exists public.exam_questions (
  id uuid primary key default gen_random_uuid(),
  exam_id uuid not null references public.exams(id) on delete cascade,
  question_number integer not null default 1,
  question_type text not null default 'mcq',
  question_text text not null default '',
  options jsonb not null default '[]'::jsonb,
  correct_answer text,
  points integer not null default 1,
  explanation text,
  created_at timestamptz not null default now()
);

alter table public.exam_questions add column if not exists question_number integer not null default 1;
alter table public.exam_questions add column if not exists question_type text not null default 'mcq';
alter table public.exam_questions add column if not exists question_text text not null default '';
alter table public.exam_questions add column if not exists options jsonb not null default '[]'::jsonb;
alter table public.exam_questions add column if not exists correct_answer text;
alter table public.exam_questions add column if not exists points integer not null default 1;
alter table public.exam_questions add column if not exists explanation text;

do $$
begin
  alter table public.exam_questions alter column grade drop not null;
exception
  when others then null;
end $$;
do $$
begin
  alter table public.exam_questions alter column order_index drop not null;
exception
  when others then null;
end $$;

create table if not exists public.exam_submissions (
  id uuid primary key default gen_random_uuid(),
  exam_id uuid not null references public.exams(id) on delete cascade,
  student_id uuid not null references auth.users(id) on delete cascade,
  student_name text not null default 'طالب',
  score integer not null default 0,
  total_score integer not null default 0,
  time_taken_seconds integer not null default 0,
  answers jsonb not null default '{}'::jsonb,
  is_completed boolean not null default true,
  submitted_at timestamptz not null default now(),
  unique (exam_id, student_id)
);

alter table public.exam_submissions add column if not exists student_name text not null default 'طالب';
alter table public.exam_submissions add column if not exists score integer not null default 0;
alter table public.exam_submissions add column if not exists total_score integer not null default 0;
alter table public.exam_submissions add column if not exists time_taken_seconds integer not null default 0;
alter table public.exam_submissions add column if not exists answers jsonb not null default '{}'::jsonb;
alter table public.exam_submissions add column if not exists is_completed boolean not null default true;
alter table public.exam_submissions add column if not exists submitted_at timestamptz not null default now();

alter table public.students add column if not exists points integer not null default 0;

create table if not exists public.student_lecture_access (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references auth.users(id) on delete cascade,
  lecture_id uuid not null references public.lectures(id) on delete cascade,
  is_unlocked boolean not null default true,
  granted_at timestamptz not null default now(),
  unique (student_id, lecture_id)
);

insert into public.exams (
  id, teacher_id, lecture_id, title, description, chapter, stage, grade,
  duration_minutes, total_score, pass_score, questions_count, allow_resume,
  is_published, exam_type
)
values
  ('41111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', 'اختبار مهارات الترجمة والقواعد', 'اختبار تطبيقي على القواعد وأساليب الترجمة الدقيقة.', 'فنون الترجمة', 'ثانوي', 'الصف الأول الثانوي', 15, 10, 5, 2, true, true, 'exam'),
  ('42222222-2222-2222-2222-222222222222', '11111111-1111-1111-1111-111111111111', null, 'تحدي عباقرة اللغة الإنجليزية', 'أسئلة تحدي إضافية في المفردات والترجمة لكل طالب يحب أن يتحدى نفسه ويجمع نقاطاً.', 'تحديات عامة', 'عام', 'كل الصفوف', 10, 20, 0, 2, false, true, 'challenge')
on conflict (id) do update set
  teacher_id = excluded.teacher_id,
  title = excluded.title,
  description = excluded.description,
  questions_count = excluded.questions_count,
  total_score = excluded.total_score,
  exam_type = excluded.exam_type,
  is_published = true;

insert into public.exam_questions (
  id, exam_id, question_number, question_type, question_text, options,
  correct_answer, points, explanation
)
values
  ('51111111-1111-1111-1111-111111111111', '41111111-1111-1111-1111-111111111111', 1, 'mcq', 'Choose the correct sentence: "She _____ English every day."', '["studies", "study", "studying", "is study"]'::jsonb, 'studies', 5, 'مع الفاعل المفرد الغائب (She) في زمن المضارع البسيط نستخدم الفعل مضافاً له es/s.'),
  ('51222222-2222-2222-2222-222222222222', '41111111-1111-1111-1111-111111111111', 2, 'mcq', 'ما هي الترجمة الصحيحة لجملة: "Practice makes perfect"؟', '["التكرار يعلم الشطار", "الممارسة أساس الإتقان", "العمل يجعلك ممتازاً", "الصبر مفتاح الفرج"]'::jsonb, 'الممارسة أساس الإتقان', 5, 'تترجم سياقياً واحترافياً إلى "الممارسة أساس الإتقان".'),
  ('52111111-1111-1111-1111-111111111111', '42222222-2222-2222-2222-222222222222', 1, 'mcq', 'What is the closest synonym of the word "Essential"?', '["Crucial", "Minor", "Optional", "Simple"]'::jsonb, 'Crucial', 10, 'كلمة "Crucial" تعني جوهري أو حاسم، وهي المرادف الأقرب لـ "Essential".'),
  ('52222222-2222-2222-2222-222222222222', '42222222-2222-2222-2222-222222222222', 2, 'mcq', 'Translate into English: "العلم سلاح ذو حدين"', '["Knowledge is a double-edged sword", "Science is a two-way sword", "Knowledge has two sides", "Education is a sharp sword"]'::jsonb, 'Knowledge is a double-edged sword', 10, 'التعبير الاصطلاحي المعتمد بالإنجليزية هو "a double-edged sword".')
on conflict (id) do update set
  question_text = excluded.question_text,
  options = excluded.options,
  correct_answer = excluded.correct_answer,
  points = excluded.points,
  explanation = excluded.explanation;

create or replace view public.challenge_leaderboard
with (security_invoker = true)
as
select
  s.id as student_id,
  s.name,
  coalesce(sum(es.score), 0)::integer as points,
  dense_rank() over (order by coalesce(sum(es.score), 0) desc, min(es.submitted_at))::integer as rank
from public.students s
join public.exam_submissions es on es.student_id = s.id
join public.exams e on e.id = es.exam_id and e.exam_type = 'challenge'
group by s.id, s.name;

create or replace function public.get_challenge_leaderboard()
returns table (student_id uuid, name text, points integer, rank integer)
language sql
stable
security definer
set search_path = ''
as $$
  select
    s.id,
    s.name,
    coalesce(sum(es.score), 0)::integer,
    dense_rank() over (
      order by coalesce(sum(es.score), 0) desc, min(es.submitted_at)
    )::integer
  from public.students s
  join public.exam_submissions es on es.student_id = s.id
  join public.exams e on e.id = es.exam_id and e.exam_type = 'challenge'
  group by s.id, s.name
  order by 4, 2;
$$;

revoke all on function public.get_challenge_leaderboard() from public;
grant execute on function public.get_challenge_leaderboard() to authenticated;

-- Grade submissions on the server so a client cannot award itself points.
create or replace function public.submit_exam_answers(
  p_exam_id uuid,
  p_answers jsonb,
  p_time_taken_seconds integer
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_student_id uuid := auth.uid();
  v_student_name text;
  v_total_score integer;
  v_score integer;
  v_submission public.exam_submissions%rowtype;
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;

  select s.name into v_student_name
  from public.students s
  where s.id = v_student_id;

  select e.total_score into v_total_score
  from public.exams e
  where e.id = p_exam_id and e.is_published = true;

  if v_total_score is null then
    raise exception 'exam_not_available' using errcode = 'P0001';
  end if;

  select coalesce(sum(q.points), 0)::integer into v_score
  from public.exam_questions q
  where q.exam_id = p_exam_id
    and q.question_type <> 'essay'
    and trim(coalesce(p_answers ->> q.id::text, '')) = trim(coalesce(q.correct_answer, ''));

  insert into public.exam_submissions (
    exam_id, student_id, student_name, score, total_score,
    time_taken_seconds, answers, is_completed, submitted_at
  )
  values (
    p_exam_id, v_student_id, coalesce(v_student_name, 'طالب'), v_score,
    v_total_score, greatest(p_time_taken_seconds, 0), coalesce(p_answers, '{}'::jsonb),
    true, now()
  )
  on conflict (exam_id, student_id) do update set
    score = excluded.score,
    total_score = excluded.total_score,
    time_taken_seconds = excluded.time_taken_seconds,
    answers = excluded.answers,
    is_completed = true,
    submitted_at = now()
  returning * into v_submission;

  update public.students s
  set points = (
    select coalesce(sum(es.score), 0)::integer
    from public.exam_submissions es
    where es.student_id = v_student_id
  ), updated_at = now()
  where s.id = v_student_id;

  return to_jsonb(v_submission);
end;
$$;

revoke all on function public.submit_exam_answers(uuid, jsonb, integer) from public;
grant execute on function public.submit_exam_answers(uuid, jsonb, integer) to authenticated;

alter table public.app_settings enable row level security;
alter table public.home_banners enable row level security;
alter table public.courses enable row level security;
alter table public.course_lectures enable row level security;
alter table public.course_enrollments enable row level security;

drop policy if exists app_settings_read_authenticated on public.app_settings;
create policy app_settings_read_authenticated on public.app_settings
  for select to authenticated using (true);

drop policy if exists home_banners_read_authenticated on public.home_banners;
create policy home_banners_read_authenticated on public.home_banners
  for select to authenticated using (is_active);

drop policy if exists courses_read_authenticated on public.courses;
create policy courses_read_authenticated on public.courses
  for select to authenticated using (is_published);

drop policy if exists course_lectures_read_authenticated on public.course_lectures;
create policy course_lectures_read_authenticated on public.course_lectures
  for select to authenticated using (true);

drop policy if exists course_enrollments_read_own on public.course_enrollments;
create policy course_enrollments_read_own on public.course_enrollments
  for select to authenticated using (student_id = auth.uid());

drop policy if exists course_enrollments_join_free_course on public.course_enrollments;
create policy course_enrollments_join_free_course on public.course_enrollments
  for insert to authenticated
  with check (
    student_id = auth.uid()
    and exists (
      select 1 from public.courses c
      where c.id = course_id and c.is_published and c.price = 0
    )
  );

grant select on public.app_settings, public.home_banners, public.courses,
  public.course_lectures, public.teachers, public.lectures, public.lecture_contents,
  public.exams, public.exam_questions to authenticated;
grant select, insert on public.course_enrollments to authenticated;
grant select, insert, update on public.exam_submissions to authenticated;
grant select, insert, update on public.student_lecture_access to authenticated;

-- Student-facing read/write policies used by the app.
alter table public.teachers enable row level security;
alter table public.lectures enable row level security;
alter table public.lecture_contents enable row level security;
alter table public.exams enable row level security;
alter table public.exam_questions enable row level security;
alter table public.exam_submissions enable row level security;
alter table public.student_lecture_access enable row level security;

drop policy if exists q360_teachers_read on public.teachers;
create policy q360_teachers_read on public.teachers
  for select to authenticated using (true);

drop policy if exists q360_published_lectures_read on public.lectures;
create policy q360_published_lectures_read on public.lectures
  for select to authenticated using (is_published);

drop policy if exists q360_lecture_contents_read on public.lecture_contents;
create policy q360_lecture_contents_read on public.lecture_contents
  for select to authenticated using (
    exists (
      select 1 from public.lectures l
      where l.id = lecture_id and l.is_published
    )
  );

drop policy if exists q360_published_exams_read on public.exams;
create policy q360_published_exams_read on public.exams
  for select to authenticated using (is_published);

drop policy if exists q360_exam_questions_read on public.exam_questions;
create policy q360_exam_questions_read on public.exam_questions
  for select to authenticated using (
    exists (
      select 1 from public.exams e
      where e.id = exam_id and e.is_published
    )
  );

drop policy if exists q360_submissions_read_own on public.exam_submissions;
create policy q360_submissions_read_own on public.exam_submissions
  for select to authenticated using (student_id = auth.uid());

drop policy if exists q360_lecture_access_read_own on public.student_lecture_access;
create policy q360_lecture_access_read_own on public.student_lecture_access
  for select to authenticated using (student_id = auth.uid());

notify pgrst, 'reload schema';
