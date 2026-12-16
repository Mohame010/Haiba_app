-- Keep the direct lectures.course_id relation and course_lectures in sync.
-- Existing commerce access functions use course_lectures, so this also makes
-- subscriptions unlock lectures created with only lectures.course_id set.

alter table public.lectures
  add column if not exists course_id uuid references public.courses(id),
  add column if not exists online_price numeric;

update public.lectures
set online_price = case
  when coalesce(price, 0) > 0 then price
  else 50
end
where online_price is null;

alter table public.lectures
  alter column online_price set default 50,
  alter column online_price set not null;

insert into public.course_lectures (course_id, lecture_id, sort_order)
select
  l.course_id,
  l.id,
  row_number() over (
    partition by l.course_id
    order by l.created_at, l.id
  )::integer - 1
from public.lectures l
where l.course_id is not null
  and l.is_published = true
on conflict (course_id, lecture_id) do nothing;

create or replace function public.sync_lecture_course_membership()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_next_order integer;
begin
  if tg_op = 'UPDATE' then
    if old.course_id is distinct from new.course_id and old.course_id is not null then
      delete from public.course_lectures
      where course_id = old.course_id and lecture_id = old.id;
    end if;
  end if;

  if new.course_id is not null then
    select coalesce(max(cl.sort_order), -1) + 1
    into v_next_order
    from public.course_lectures cl
    where cl.course_id = new.course_id;

    insert into public.course_lectures (course_id, lecture_id, sort_order)
    values (new.course_id, new.id, v_next_order)
    on conflict (course_id, lecture_id) do nothing;
  end if;

  return new;
end;
$$;

drop trigger if exists lectures_sync_course_membership on public.lectures;
create trigger lectures_sync_course_membership
after insert or update of course_id on public.lectures
for each row execute function public.sync_lecture_course_membership();

-- Repair access for subscriptions created before course membership syncing.
insert into public.student_lecture_access (
  student_id, lecture_id, is_unlocked
)
select ce.student_id, cl.lecture_id, true
from public.course_enrollments ce
join public.course_lectures cl on cl.course_id = ce.course_id
where ce.status = 'active'
on conflict (student_id, lecture_id) do update set is_unlocked = true;

create or replace function public.enroll_free_course(p_course_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_student_id uuid := auth.uid();
  v_price numeric;
  v_unlocked integer;
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;

  select c.price into v_price
  from public.courses c
  where c.id = p_course_id and c.is_published = true;

  if not found then
    raise exception 'course_not_available' using errcode = 'P0001';
  end if;
  if coalesce(v_price, 0) > 0 then
    raise exception 'course_requires_payment' using errcode = 'P0001';
  end if;

  insert into public.course_enrollments (course_id, student_id, status)
  values (p_course_id, v_student_id, 'active')
  on conflict (course_id, student_id) do update set status = 'active';

  insert into public.student_lecture_access (
    student_id, lecture_id, is_unlocked
  )
  select v_student_id, cl.lecture_id, true
  from public.course_lectures cl
  where cl.course_id = p_course_id
  on conflict (student_id, lecture_id) do update set is_unlocked = true;

  get diagnostics v_unlocked = row_count;
  return v_unlocked;
end;
$$;

revoke all on function public.enroll_free_course(uuid) from public, anon;
grant execute on function public.enroll_free_course(uuid) to authenticated;

