-- Server-enforced student blocking and searchable teacher-admin directory.

alter table public.students
  add column if not exists is_blocked boolean not null default false;

alter table public.student_devices
  add column if not exists revocation_reason text;

create index if not exists students_teacher_search_idx
  on public.students (teacher_id, is_blocked, name, phone);

-- Return the block state to the teacher portal. PostgreSQL requires dropping
-- the old function because its TABLE return type is changing.
drop function if exists public.teacher_admin_students();
create function public.teacher_admin_students()
returns table (
  id uuid,
  name text,
  phone text,
  grade text,
  is_blocked boolean
)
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
  select s.id, s.name, s.phone, s.grade, coalesce(s.is_blocked, false)
  from public.students s
  where s.teacher_id = v_teacher_id
  order by s.name;
end;
$$;

create or replace function public.teacher_admin_set_student_blocked(
  p_student_id uuid,
  p_is_blocked boolean
)
returns void
language plpgsql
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

  update public.students s
  set is_blocked = p_is_blocked,
      updated_at = now()
  where s.id = p_student_id and s.teacher_id = v_teacher_id;
  if not found then
    raise exception 'student_not_found' using errcode = 'P0001';
  end if;

  if p_is_blocked then
    update public.student_devices
    set is_active = false,
        revoked_at = now(),
        revocation_reason = 'blocked'
    where student_id = p_student_id and is_active;

    update public.student_fcm_tokens
    set is_active = false, updated_at = now()
    where student_id = p_student_id and is_active;
  end if;
end;
$$;

-- A blocked account cannot register or reactivate an app installation.
create or replace function public.register_student_device(
  p_device_id text,
  p_device_name text default 'Unknown device'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_student_id uuid := auth.uid();
  v_allow_multiple boolean;
  v_is_blocked boolean;
  v_device public.student_devices%rowtype;
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;
  if nullif(trim(p_device_id), '') is null then
    raise exception 'device_id_required' using errcode = 'P0001';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_student_id::text, 0));

  select coalesce(s.allow_multiple_devices, false), coalesce(s.is_blocked, false)
  into v_allow_multiple, v_is_blocked
  from public.students s
  where s.id = v_student_id;
  if not found then
    raise exception 'student_profile_not_found' using errcode = 'P0001';
  end if;
  if v_is_blocked then
    raise exception 'student_blocked' using errcode = 'P0001';
  end if;

  if not v_allow_multiple then
    update public.student_devices
    set is_active = false,
        revoked_at = now(),
        revocation_reason = 'another_device'
    where student_id = v_student_id
      and device_id <> p_device_id
      and is_active = true;
  end if;

  insert into public.student_devices (
    student_id, device_id, device_name, is_active, last_seen_at,
    revoked_at, revocation_reason
  ) values (
    v_student_id, trim(p_device_id),
    coalesce(nullif(trim(p_device_name), ''), 'Unknown device'),
    true, now(), null, null
  )
  on conflict (student_id, device_id) do update set
    device_name = excluded.device_name,
    is_active = true,
    last_seen_at = now(),
    revoked_at = null,
    revocation_reason = null
  returning * into v_device;

  return jsonb_build_object(
    'device_id', v_device.device_id,
    'device_name', v_device.device_name,
    'is_active', v_device.is_active,
    'allow_multiple_devices', v_allow_multiple
  );
end;
$$;

create or replace function public.validate_student_device(p_device_id text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_student_id uuid := auth.uid();
  v_is_active boolean;
begin
  if v_student_id is null then return false; end if;

  update public.student_devices d
  set last_seen_at = now()
  from public.students s
  where d.student_id = v_student_id
    and d.device_id = p_device_id
    and d.is_active = true
    and s.id = v_student_id
    and coalesce(s.is_blocked, false) = false
  returning true into v_is_active;

  return coalesce(v_is_active, false);
end;
$$;

-- Auth state changes can start FCM sync before device registration finishes,
-- so enforce the block independently at the token boundary as well.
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
  v_is_blocked boolean;
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;
  if length(trim(p_token)) < 20 or p_platform not in ('android', 'ios') then
    raise exception 'invalid_fcm_token' using errcode = '22023';
  end if;

  select coalesce(s.is_blocked, false) into v_is_blocked
  from public.students s where s.id = v_student_id;
  if not found then
    raise exception 'student_profile_not_found' using errcode = 'P0001';
  end if;
  if v_is_blocked then
    raise exception 'student_blocked' using errcode = 'P0001';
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

revoke all on function public.teacher_admin_students() from public;
revoke all on function public.teacher_admin_set_student_blocked(uuid, boolean)
  from public;
grant execute on function public.teacher_admin_students()
  to anon, authenticated;
grant execute on function public.teacher_admin_set_student_blocked(uuid, boolean)
  to anon, authenticated;
grant execute on function public.register_student_fcm_token(text, text, text)
  to authenticated;

notify pgrst, 'reload schema';
