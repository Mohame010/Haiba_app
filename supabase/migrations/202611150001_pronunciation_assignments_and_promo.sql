insert into public.app_settings (key, value)
values (
  'student_promo_video',
  '{"title":"جولة سريعة في منصتك","video_url":null,"thumbnail_url":null}'::jsonb
)
on conflict (key) do nothing;

create table if not exists public.lecture_pronunciation_words (
  id uuid primary key default gen_random_uuid(),
  lecture_id uuid not null references public.lectures(id) on delete cascade,
  word text not null,
  max_duration_seconds integer not null default 5
    check (max_duration_seconds between 1 and 10),
  sort_order integer not null default 0,
  is_published boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.lecture_pronunciation_submissions (
  id uuid primary key default gen_random_uuid(),
  word_id uuid not null references public.lecture_pronunciation_words(id)
    on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  audio_path text not null,
  file_size_bytes integer not null
    check (file_size_bytes between 1 and 24576),
  duration_ms integer not null
    check (duration_ms between 1 and 10000),
  submitted_at timestamptz not null default now(),
  unique (word_id, student_id)
);

create index if not exists lecture_pronunciation_words_lecture_order_idx
  on public.lecture_pronunciation_words (lecture_id, sort_order);
create index if not exists lecture_pronunciation_submissions_student_idx
  on public.lecture_pronunciation_submissions (student_id, submitted_at desc);

alter table public.lecture_pronunciation_words enable row level security;
alter table public.lecture_pronunciation_submissions enable row level security;

create or replace function public.can_access_lecture_pronunciation(
  p_lecture_id uuid,
  p_student_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() = p_student_id and exists (
    select 1
    from public.lectures l
    where l.id = p_lecture_id
      and l.is_published
      and (
        coalesce(l.price, 0) <= 0
        or exists (
          select 1
          from public.student_lecture_access a
          where a.lecture_id = l.id
            and a.student_id = p_student_id
            and a.is_unlocked
            and (a.expires_at is null or a.expires_at > now())
        )
        or exists (
          select 1
          from public.course_lectures cl
          join public.course_enrollments e on e.course_id = cl.course_id
          where cl.lecture_id = l.id
            and e.student_id = p_student_id
            and e.status = 'active'
        )
      )
  );
$$;

revoke all on function public.can_access_lecture_pronunciation(uuid, uuid)
  from public, anon;
grant execute on function public.can_access_lecture_pronunciation(uuid, uuid)
  to authenticated;

drop policy if exists pronunciation_words_student_read
  on public.lecture_pronunciation_words;
create policy pronunciation_words_student_read
  on public.lecture_pronunciation_words
  for select to authenticated
  using (
    is_published
    and public.can_access_lecture_pronunciation(lecture_id, auth.uid())
  );

drop policy if exists pronunciation_words_teacher_read
  on public.lecture_pronunciation_words;
create policy pronunciation_words_teacher_read
  on public.lecture_pronunciation_words
  for select to anon, authenticated
  using (
    exists (
      select 1
      from public.lectures l
      where l.id = lecture_id
        and public.is_teacher_admin(l.teacher_id)
    )
  );

drop policy if exists pronunciation_words_teacher_insert
  on public.lecture_pronunciation_words;
create policy pronunciation_words_teacher_insert
  on public.lecture_pronunciation_words
  for insert to anon, authenticated
  with check (
    exists (
      select 1
      from public.lectures l
      where l.id = lecture_id
        and public.is_teacher_admin(l.teacher_id)
    )
  );

drop policy if exists pronunciation_words_teacher_update
  on public.lecture_pronunciation_words;
create policy pronunciation_words_teacher_update
  on public.lecture_pronunciation_words
  for update to anon, authenticated
  using (
    exists (
      select 1
      from public.lectures l
      where l.id = lecture_id
        and public.is_teacher_admin(l.teacher_id)
    )
  )
  with check (
    exists (
      select 1
      from public.lectures l
      where l.id = lecture_id
        and public.is_teacher_admin(l.teacher_id)
    )
  );

drop policy if exists pronunciation_words_teacher_delete
  on public.lecture_pronunciation_words;
create policy pronunciation_words_teacher_delete
  on public.lecture_pronunciation_words
  for delete to anon, authenticated
  using (
    exists (
      select 1
      from public.lectures l
      where l.id = lecture_id
        and public.is_teacher_admin(l.teacher_id)
    )
  );

drop policy if exists pronunciation_submissions_student_read
  on public.lecture_pronunciation_submissions;
create policy pronunciation_submissions_student_read
  on public.lecture_pronunciation_submissions
  for select to authenticated
  using (student_id = auth.uid());

drop policy if exists pronunciation_submissions_student_insert
  on public.lecture_pronunciation_submissions;
create policy pronunciation_submissions_student_insert
  on public.lecture_pronunciation_submissions
  for insert to authenticated
  with check (
    student_id = auth.uid()
    and exists (
      select 1
      from public.lecture_pronunciation_words w
      where w.id = word_id
        and public.can_access_lecture_pronunciation(w.lecture_id, auth.uid())
        and audio_path like (
          w.lecture_id::text || '/' || auth.uid()::text || '/' || w.id::text || '/%'
        )
    )
  );

drop policy if exists pronunciation_submissions_student_update
  on public.lecture_pronunciation_submissions;
create policy pronunciation_submissions_student_update
  on public.lecture_pronunciation_submissions
  for update to authenticated
  using (student_id = auth.uid())
  with check (
    student_id = auth.uid()
    and exists (
      select 1
      from public.lecture_pronunciation_words w
      where w.id = word_id
        and public.can_access_lecture_pronunciation(w.lecture_id, auth.uid())
        and audio_path like (
          w.lecture_id::text || '/' || auth.uid()::text || '/' || w.id::text || '/%'
        )
    )
  );

drop policy if exists pronunciation_submissions_teacher_read
  on public.lecture_pronunciation_submissions;
create policy pronunciation_submissions_teacher_read
  on public.lecture_pronunciation_submissions
  for select to anon, authenticated
  using (
    exists (
      select 1
      from public.lecture_pronunciation_words w
      join public.lectures l on l.id = w.lecture_id
      where w.id = word_id
        and public.is_teacher_admin(l.teacher_id)
    )
  );

grant select, insert, update, delete
  on public.lecture_pronunciation_words to anon, authenticated;
grant select, insert, update
  on public.lecture_pronunciation_submissions to anon, authenticated;

create or replace function public.teacher_admin_pronunciation_submissions()
returns table (
  submission_id uuid,
  student_id uuid,
  student_name text,
  lecture_title text,
  word text,
  audio_path text,
  file_size_bytes integer,
  duration_ms integer,
  submitted_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    s.id,
    s.student_id,
    st.name,
    l.title,
    w.word,
    s.audio_path,
    s.file_size_bytes,
    s.duration_ms,
    s.submitted_at
  from public.lecture_pronunciation_submissions s
  join public.students st on st.id = s.student_id
  join public.lecture_pronunciation_words w on w.id = s.word_id
  join public.lectures l on l.id = w.lecture_id
  where public.is_teacher_admin(l.teacher_id)
  order by s.submitted_at desc;
$$;

revoke all on function public.teacher_admin_pronunciation_submissions()
  from public;
grant execute on function public.teacher_admin_pronunciation_submissions()
  to anon, authenticated;

insert into storage.buckets (id, name, public, file_size_limit)
values ('pronunciation-recordings', 'pronunciation-recordings', false, 24576)
on conflict (id) do update set
  public = false,
  file_size_limit = 24576;

drop policy if exists pronunciation_recording_student_insert
  on storage.objects;
create policy pronunciation_recording_student_insert
  on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'pronunciation-recordings'
    and (storage.foldername(name))[2] = auth.uid()::text
    and exists (
      select 1
      from public.lecture_pronunciation_words w
      where w.id = ((storage.foldername(name))[3])::uuid
        and w.lecture_id = ((storage.foldername(name))[1])::uuid
        and public.can_access_lecture_pronunciation(w.lecture_id, auth.uid())
    )
  );

drop policy if exists pronunciation_recording_student_read
  on storage.objects;
create policy pronunciation_recording_student_read
  on storage.objects
  for select to authenticated
  using (
    bucket_id = 'pronunciation-recordings'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

drop policy if exists pronunciation_recording_teacher_read
  on storage.objects;
create policy pronunciation_recording_teacher_read
  on storage.objects
  for select to anon, authenticated
  using (
    bucket_id = 'pronunciation-recordings'
    and exists (
      select 1
      from public.lecture_pronunciation_words w
      join public.lectures l on l.id = w.lecture_id
      where w.id = ((storage.foldername(name))[3])::uuid
        and l.id = ((storage.foldername(name))[1])::uuid
        and public.is_teacher_admin(l.teacher_id)
    )
  );

drop policy if exists pronunciation_recording_student_delete
  on storage.objects;
create policy pronunciation_recording_student_delete
  on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'pronunciation-recordings'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

notify pgrst, 'reload schema';
