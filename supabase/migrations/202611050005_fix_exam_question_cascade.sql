-- Keep failed exam creation and admin deletion from being blocked by child rows.

alter table public.exam_questions
  drop constraint if exists exam_questions_exam_id_fkey;
alter table public.exam_questions
  add constraint exam_questions_exam_id_fkey
  foreign key (exam_id) references public.exams(id) on delete cascade;

alter table public.exam_submissions
  drop constraint if exists exam_submissions_exam_id_fkey;
alter table public.exam_submissions
  add constraint exam_submissions_exam_id_fkey
  foreign key (exam_id) references public.exams(id) on delete cascade;

-- Hide any half-created exam left by the previous rollback bug. This is
-- reversible and avoids exposing an incomplete exam to students.
update public.exams e
set is_published = false
where e.questions_count <> (
  select count(*)::integer
  from public.exam_questions q
  where q.exam_id = e.id
)
and not exists (
  select 1
  from public.exam_submissions s
  where s.exam_id = e.id
);

notify pgrst, 'reload schema';
