-- Legacy deployments created exam_submissions before the unique
-- (exam_id, student_id) rule was added. The submit function relies on that
-- rule to update a student's previous attempt and return the latest result.

-- Keep only the most recent row for each student/exam pair before creating
-- the unique index. This also prevents old duplicates inflating points.
with ranked_submissions as (
  select
    id,
    row_number() over (
      partition by exam_id, student_id
      order by submitted_at desc nulls last, id desc
    ) as duplicate_number
  from public.exam_submissions
)
delete from public.exam_submissions as submission
using ranked_submissions as ranked
where submission.id = ranked.id
  and ranked.duplicate_number > 1;

create unique index if not exists q360_exam_submissions_exam_student_uidx
  on public.exam_submissions (exam_id, student_id);

-- Recreate the function after the index exists so ON CONFLICT can infer it.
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
    and q.question_type::text <> 'essay'
    and trim(coalesce(p_answers ->> q.id::text, '')) =
        trim(coalesce(q.correct_answer, ''));

  insert into public.exam_submissions (
    exam_id, student_id, student_name, score, total_score,
    time_taken_seconds, answers, is_completed, submitted_at
  )
  values (
    p_exam_id, v_student_id, coalesce(v_student_name, 'طالب'), v_score,
    v_total_score, greatest(p_time_taken_seconds, 0),
    coalesce(p_answers, '{}'::jsonb), true, now()
  )
  on conflict (exam_id, student_id) do update set
    student_name = excluded.student_name,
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
