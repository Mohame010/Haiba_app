-- One active device per student by default. Administrators can set
-- students.allow_multiple_devices = true for individual exceptions.

alter table public.students
  add column if not exists allow_multiple_devices boolean not null default false;

comment on column public.students.allow_multiple_devices is
  'Admin override: true allows this student to keep multiple active devices.';

create table if not exists public.student_devices (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references auth.users(id) on delete cascade,
  device_id text not null,
  device_name text not null default 'Unknown device',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  revoked_at timestamptz,
  unique (student_id, device_id)
);

comment on table public.student_devices is
  'Registered app installations and their active login status per student.';

create index if not exists student_devices_student_active_idx
  on public.student_devices (student_id, is_active, last_seen_at desc);

alter table public.student_devices replica identity full;
alter table public.student_devices enable row level security;

drop policy if exists student_devices_read_own on public.student_devices;
create policy student_devices_read_own
  on public.student_devices
  for select
  to authenticated
  using (student_id = auth.uid());

revoke all on public.student_devices from anon, authenticated;
grant select on public.student_devices to authenticated;

do $$
begin
  alter publication supabase_realtime add table public.student_devices;
exception
  when duplicate_object then null;
  when undefined_object then null;
end
$$;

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
  v_device public.student_devices%rowtype;
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;
  if nullif(trim(p_device_id), '') is null then
    raise exception 'device_id_required' using errcode = 'P0001';
  end if;

  -- Serialize concurrent logins for this student.
  perform pg_advisory_xact_lock(hashtextextended(v_student_id::text, 0));

  select coalesce(s.allow_multiple_devices, false)
  into v_allow_multiple
  from public.students s
  where s.id = v_student_id;

  if not found then
    raise exception 'student_profile_not_found' using errcode = 'P0001';
  end if;

  if not v_allow_multiple then
    update public.student_devices
    set
      is_active = false,
      revoked_at = now()
    where student_id = v_student_id
      and device_id <> p_device_id
      and is_active = true;
  end if;

  insert into public.student_devices (
    student_id, device_id, device_name, is_active, last_seen_at, revoked_at
  )
  values (
    v_student_id,
    trim(p_device_id),
    coalesce(nullif(trim(p_device_name), ''), 'Unknown device'),
    true,
    now(),
    null
  )
  on conflict (student_id, device_id) do update set
    device_name = excluded.device_name,
    is_active = true,
    last_seen_at = now(),
    revoked_at = null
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
  if v_student_id is null then
    return false;
  end if;

  update public.student_devices
  set last_seen_at = now()
  where student_id = v_student_id
    and device_id = p_device_id
    and is_active = true
  returning true into v_is_active;

  return coalesce(v_is_active, false);
end;
$$;

create or replace function public.deactivate_student_device(p_device_id text)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.student_devices
  set is_active = false, revoked_at = now()
  where student_id = auth.uid()
    and device_id = p_device_id;
$$;

-- If an administrator turns the exception off again, retain only the most
-- recently used active device and revoke the rest immediately.
create or replace function public.enforce_single_device_after_admin_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_kept_device_id uuid;
begin
  if old.allow_multiple_devices = true
     and new.allow_multiple_devices = false then
    select d.id into v_kept_device_id
    from public.student_devices d
    where d.student_id = new.id and d.is_active = true
    order by d.last_seen_at desc, d.created_at desc
    limit 1;

    update public.student_devices d
    set is_active = false, revoked_at = now()
    where d.student_id = new.id
      and d.is_active = true
      and d.id is distinct from v_kept_device_id;
  end if;
  return new;
end;
$$;

drop trigger if exists enforce_single_device_after_admin_change
  on public.students;
create trigger enforce_single_device_after_admin_change
after update of allow_multiple_devices on public.students
for each row
execute function public.enforce_single_device_after_admin_change();

revoke all on function public.register_student_device(text, text) from public;
revoke all on function public.validate_student_device(text) from public;
revoke all on function public.deactivate_student_device(text) from public;
grant execute on function public.register_student_device(text, text) to authenticated;
grant execute on function public.validate_student_device(text) to authenticated;
grant execute on function public.deactivate_student_device(text) to authenticated;
