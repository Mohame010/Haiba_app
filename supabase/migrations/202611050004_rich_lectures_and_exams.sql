-- Rich lesson attachments and configurable exams.

alter table public.exams
  add column if not exists max_attempts integer not null default 1
  check (max_attempts > 0);

alter table public.exam_questions
  add column if not exists image_url text,
  add column if not exists audio_url text,
  add column if not exists answer_type text not null default 'mcq'
  check (answer_type in ('mcq', 'essay'));

update public.exam_questions
set answer_type = 'essay'
where question_type::text = 'essay';

alter table public.exam_submissions
  add column if not exists attempt_number integer not null default 1
  check (attempt_number > 0);

alter table public.exam_submissions
  drop constraint if exists exam_submissions_exam_id_student_id_key;
create unique index if not exists exam_submissions_attempt_unique
  on public.exam_submissions (exam_id, student_id, attempt_number);

-- Teacher portal permissions for creating exams and questions.
drop policy if exists teacher_admin_exams_all on public.exams;
create policy teacher_admin_exams_all on public.exams
  for all to anon, authenticated
  using (public.is_teacher_admin(teacher_id))
  with check (public.is_teacher_admin(teacher_id));

drop policy if exists teacher_admin_exam_questions_all on public.exam_questions;
create policy teacher_admin_exam_questions_all on public.exam_questions
  for all to anon, authenticated
  using (
    exists (
      select 1 from public.exams e
      where e.id = exam_id and public.is_teacher_admin(e.teacher_id)
    )
  )
  with check (
    exists (
      select 1 from public.exams e
      where e.id = exam_id and public.is_teacher_admin(e.teacher_id)
    )
  );

grant select, insert, update, delete on public.exams, public.exam_questions to anon;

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
  v_max_attempts integer;
  v_attempt_number integer;
  v_submission public.exam_submissions%rowtype;
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;

  select e.total_score, e.max_attempts
  into v_total_score, v_max_attempts
  from public.exams e
  where e.id = p_exam_id and e.is_published;
  if not found then raise exception 'exam_not_available' using errcode = 'P0001'; end if;

  select count(*)::integer + 1 into v_attempt_number
  from public.exam_submissions s
  where s.exam_id = p_exam_id and s.student_id = v_student_id;
  if v_attempt_number > v_max_attempts then
    raise exception 'exam_attempt_limit_reached' using errcode = 'P0001';
  end if;

  select s.name into v_student_name from public.students s where s.id = v_student_id;
  select coalesce(sum(q.points), 0)::integer into v_score
  from public.exam_questions q
  where q.exam_id = p_exam_id
    and q.answer_type = 'mcq'
    and trim(coalesce(p_answers ->> q.id::text, '')) = trim(coalesce(q.correct_answer, ''));

  insert into public.exam_submissions (
    exam_id, student_id, student_name, score, total_score,
    time_taken_seconds, answers, is_completed, submitted_at, attempt_number
  ) values (
    p_exam_id, v_student_id, coalesce(v_student_name, 'طالب'), v_score,
    v_total_score, greatest(p_time_taken_seconds, 0), coalesce(p_answers, '{}'::jsonb),
    true, now(), v_attempt_number
  ) returning * into v_submission;

  return to_jsonb(v_submission);
end;
$$;

revoke all on function public.submit_exam_answers(uuid, jsonb, integer) from public;
grant execute on function public.submit_exam_answers(uuid, jsonb, integer) to authenticated;

notify pgrst, 'reload schema';
