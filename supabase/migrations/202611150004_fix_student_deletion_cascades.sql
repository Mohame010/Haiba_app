-- Existing installations may already have these tables with restrictive
-- foreign keys. CREATE TABLE IF NOT EXISTS in the notifications migration does
-- not update those constraints, so deleting a student can fail with 23503.

alter table public.notifications
  drop constraint if exists notifications_student_id_fkey;
alter table public.notifications
  add constraint notifications_student_id_fkey
  foreign key (student_id) references public.students(id) on delete cascade;

alter table public.student_fcm_tokens
  drop constraint if exists student_fcm_tokens_student_id_fkey;
alter table public.student_fcm_tokens
  add constraint student_fcm_tokens_student_id_fkey
  foreign key (student_id) references public.students(id) on delete cascade;

notify pgrst, 'reload schema';
