-- Fix installations where 202611060002 was already deployed before the
-- students table had a teacher_id column.

alter table public.students
  add column if not exists teacher_id uuid references public.teachers(id)
  on delete set null;

update public.students
set teacher_id = '11111111-1111-1111-1111-111111111111'::uuid
where teacher_id is null
  and exists (
    select 1 from public.teachers
    where id = '11111111-1111-1111-1111-111111111111'::uuid
  );

create index if not exists students_teacher_active_idx
  on public.students (teacher_id, status);

create or replace function public.teacher_admin_students()
returns table (id uuid, name text, phone text, grade text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_teacher_id uuid;
begin
  select a.teacher_id into v_teacher_id
  from public.current_teacher_admin() a limit 1;
  if v_teacher_id is null then
    raise exception 'admin_session_expired' using errcode = '28000';
  end if;

  return query
  select s.id, s.name, s.phone, s.grade
  from public.students s
  where s.teacher_id = v_teacher_id
    and coalesce(s.status, 'active') = 'active'
  order by s.name;
end;
$$;

grant execute on function public.teacher_admin_students()
  to anon, authenticated;

notify pgrst, 'reload schema';
