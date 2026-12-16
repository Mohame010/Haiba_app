-- Durable per-student notification inbox and FCM device registry.
-- Push delivery is best-effort; rows in public.notifications are the source of truth.

-- Older installations did not persist the teacher selected by this branded
-- application on the student row. Add and backfill it before admin queries.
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

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid references public.teachers(id) on delete cascade,
  student_id uuid references public.students(id) on delete cascade,
  title text not null,
  body text not null,
  action_route text not null default '/notifications',
  action_id uuid,
  data jsonb not null default '{}'::jsonb,
  is_read boolean not null default false,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

alter table public.notifications
  add column if not exists teacher_id uuid references public.teachers(id) on delete cascade,
  add column if not exists action_id uuid,
  add column if not exists data jsonb not null default '{}'::jsonb,
  add column if not exists read_at timestamptz;

alter table public.notifications enable row level security;

create index if not exists notifications_student_created_idx
  on public.notifications (student_id, created_at desc);
create index if not exists notifications_student_unread_idx
  on public.notifications (student_id, is_read)
  where is_read = false;
create index if not exists notifications_teacher_created_idx
  on public.notifications (teacher_id, created_at desc);

drop policy if exists student_notifications_select on public.notifications;
create policy student_notifications_select on public.notifications
  for select to authenticated
  using (student_id = auth.uid());

drop policy if exists student_notifications_update on public.notifications;
create policy student_notifications_update on public.notifications
  for update to authenticated
  using (student_id = auth.uid())
  with check (student_id = auth.uid());

create table if not exists public.student_fcm_tokens (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  token text not null unique,
  platform text not null check (platform in ('android', 'ios')),
  device_id text,
  is_active boolean not null default true,
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists student_fcm_tokens_active_student_idx
  on public.student_fcm_tokens (student_id)
  where is_active;
create unique index if not exists student_fcm_tokens_student_device_unique
  on public.student_fcm_tokens (student_id, device_id)
  where device_id is not null and is_active;

alter table public.student_fcm_tokens enable row level security;

drop policy if exists student_fcm_tokens_select on public.student_fcm_tokens;
create policy student_fcm_tokens_select on public.student_fcm_tokens
  for select to authenticated using (student_id = auth.uid());

create or replace function public.register_student_fcm_token(
  p_token text,
  p_platform text,
  p_device_id text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_student_id uuid := auth.uid();
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;
  if length(trim(p_token)) < 20 or p_platform not in ('android', 'ios') then
    raise exception 'invalid_fcm_token' using errcode = '22023';
  end if;

  if p_device_id is not null then
    update public.student_fcm_tokens
       set is_active = false, updated_at = now()
     where student_id = v_student_id
       and device_id = p_device_id
       and token <> p_token;
  end if;

  insert into public.student_fcm_tokens (
    student_id, token, platform, device_id, is_active, last_seen_at, updated_at
  ) values (
    v_student_id, trim(p_token), p_platform, p_device_id, true, now(), now()
  )
  on conflict (token) do update set
    student_id = excluded.student_id,
    platform = excluded.platform,
    device_id = excluded.device_id,
    is_active = true,
    last_seen_at = now(),
    updated_at = now();
end;
$$;

create or replace function public.deactivate_student_fcm_token(p_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.student_fcm_tokens
     set is_active = false, updated_at = now()
   where student_id = auth.uid() and token = p_token;
$$;

-- The custom teacher session is validated inside this function, so students
-- are never exposed through a broad anon SELECT policy.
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
  where s.teacher_id = v_teacher_id and coalesce(s.status, 'active') = 'active'
  order by s.name;
end;
$$;

grant execute on function public.register_student_fcm_token(text, text, text)
  to authenticated;
grant execute on function public.deactivate_student_fcm_token(text)
  to authenticated;
grant execute on function public.teacher_admin_students()
  to anon, authenticated;

revoke all on public.student_fcm_tokens from anon, authenticated;
grant select on public.student_fcm_tokens to authenticated;
revoke all on public.notifications from authenticated;
grant select, update (is_read, read_at) on public.notifications to authenticated;

do $$
begin
  alter publication supabase_realtime add table public.notifications;
exception when duplicate_object then null;
end $$;

notify pgrst, 'reload schema';
