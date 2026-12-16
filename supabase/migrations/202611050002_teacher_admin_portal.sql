-- Secure teacher administration portal and content storage.

create table if not exists public.teacher_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);


alter table public.teacher_admins enable row level security;

create or replace function public.is_teacher_admin(p_teacher_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.teacher_admins ta
    where ta.user_id = auth.uid()
      and ta.teacher_id = p_teacher_id
      and ta.is_active
  );
$$;

revoke all on function public.is_teacher_admin(uuid) from public, anon;
grant execute on function public.is_teacher_admin(uuid) to authenticated;

drop policy if exists teacher_admins_read_own on public.teacher_admins;
create policy teacher_admins_read_own on public.teacher_admins
  for select to authenticated
  using (user_id = auth.uid() and is_active);

-- Courses.
drop policy if exists teacher_admin_courses_select on public.courses;
create policy teacher_admin_courses_select on public.courses
  for select to authenticated
  using (public.is_teacher_admin(teacher_id));
drop policy if exists teacher_admin_courses_insert on public.courses;
create policy teacher_admin_courses_insert on public.courses
  for insert to authenticated
  with check (public.is_teacher_admin(teacher_id));
drop policy if exists teacher_admin_courses_update on public.courses;
create policy teacher_admin_courses_update on public.courses
  for update to authenticated
  using (public.is_teacher_admin(teacher_id))
  with check (public.is_teacher_admin(teacher_id));
drop policy if exists teacher_admin_courses_delete on public.courses;
create policy teacher_admin_courses_delete on public.courses
  for delete to authenticated
  using (public.is_teacher_admin(teacher_id));

-- Lectures.
drop policy if exists teacher_admin_lectures_select on public.lectures;
create policy teacher_admin_lectures_select on public.lectures
  for select to authenticated
  using (public.is_teacher_admin(teacher_id));
drop policy if exists teacher_admin_lectures_insert on public.lectures;
create policy teacher_admin_lectures_insert on public.lectures
  for insert to authenticated
  with check (public.is_teacher_admin(teacher_id));
drop policy if exists teacher_admin_lectures_update on public.lectures;
create policy teacher_admin_lectures_update on public.lectures
  for update to authenticated
  using (public.is_teacher_admin(teacher_id))
  with check (public.is_teacher_admin(teacher_id));
drop policy if exists teacher_admin_lectures_delete on public.lectures;
create policy teacher_admin_lectures_delete on public.lectures
  for delete to authenticated
  using (public.is_teacher_admin(teacher_id));

-- Lecture files/parts are owned through their lecture.
drop policy if exists teacher_admin_contents_select on public.lecture_contents;
create policy teacher_admin_contents_select on public.lecture_contents
  for select to authenticated using (
    exists (
      select 1 from public.lectures l
      where l.id = lecture_id and public.is_teacher_admin(l.teacher_id)
    )
  );
drop policy if exists teacher_admin_contents_insert on public.lecture_contents;
create policy teacher_admin_contents_insert on public.lecture_contents
  for insert to authenticated with check (
    exists (
      select 1 from public.lectures l
      where l.id = lecture_id and public.is_teacher_admin(l.teacher_id)
    )
  );
drop policy if exists teacher_admin_contents_update on public.lecture_contents;
create policy teacher_admin_contents_update on public.lecture_contents
  for update to authenticated using (
    exists (
      select 1 from public.lectures l
      where l.id = lecture_id and public.is_teacher_admin(l.teacher_id)
    )
  );
drop policy if exists teacher_admin_contents_delete on public.lecture_contents;
create policy teacher_admin_contents_delete on public.lecture_contents
  for delete to authenticated using (
    exists (
      select 1 from public.lectures l
      where l.id = lecture_id and public.is_teacher_admin(l.teacher_id)
    )
  );

-- Course membership.
drop policy if exists teacher_admin_course_lectures_write on public.course_lectures;
create policy teacher_admin_course_lectures_write on public.course_lectures
  for all to authenticated
  using (
    exists (
      select 1 from public.courses c
      where c.id = course_id and public.is_teacher_admin(c.teacher_id)
    )
  )
  with check (
    exists (
      select 1 from public.courses c
      where c.id = course_id and public.is_teacher_admin(c.teacher_id)
    )
  );

-- Offers and their items.
drop policy if exists teacher_admin_offers_select on public.commerce_offers;
create policy teacher_admin_offers_select on public.commerce_offers
  for select to authenticated using (public.is_teacher_admin(teacher_id));
drop policy if exists teacher_admin_offers_insert on public.commerce_offers;
create policy teacher_admin_offers_insert on public.commerce_offers
  for insert to authenticated with check (public.is_teacher_admin(teacher_id));
drop policy if exists teacher_admin_offers_update on public.commerce_offers;
create policy teacher_admin_offers_update on public.commerce_offers
  for update to authenticated using (public.is_teacher_admin(teacher_id))
  with check (public.is_teacher_admin(teacher_id));
drop policy if exists teacher_admin_offers_delete on public.commerce_offers;
create policy teacher_admin_offers_delete on public.commerce_offers
  for delete to authenticated using (public.is_teacher_admin(teacher_id));

drop policy if exists teacher_admin_offer_items_write on public.commerce_offer_items;
create policy teacher_admin_offer_items_write on public.commerce_offer_items
  for all to authenticated
  using (
    exists (
      select 1 from public.commerce_offers o
      where o.id = offer_id and public.is_teacher_admin(o.teacher_id)
    )
  )
  with check (
    exists (
      select 1 from public.commerce_offers o
      where o.id = offer_id and public.is_teacher_admin(o.teacher_id)
    )
  );

grant select on public.teacher_admins to authenticated;
grant insert, update, delete on public.courses, public.lectures,
  public.lecture_contents, public.course_lectures,
  public.commerce_offers, public.commerce_offer_items to authenticated;

-- Public media bucket: downloads are public, writes are teacher-only.
insert into storage.buckets (id, name, public, file_size_limit)
values ('q360-content', 'q360-content', true, 2147483648)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit;

drop policy if exists teacher_content_insert on storage.objects;
create policy teacher_content_insert on storage.objects
  for insert to authenticated with check (
    bucket_id = 'q360-content'
    and public.is_teacher_admin(
      ((storage.foldername(name))[1])::uuid
    )
  );
drop policy if exists teacher_content_update on storage.objects;
create policy teacher_content_update on storage.objects
  for update to authenticated using (
    bucket_id = 'q360-content'
    and public.is_teacher_admin(
      ((storage.foldername(name))[1])::uuid
    )
  );
drop policy if exists teacher_content_delete on storage.objects;
create policy teacher_content_delete on storage.objects
  for delete to authenticated using (
    bucket_id = 'q360-content'
    and public.is_teacher_admin(
      ((storage.foldername(name))[1])::uuid
    )
  );

notify pgrst, 'reload schema';
