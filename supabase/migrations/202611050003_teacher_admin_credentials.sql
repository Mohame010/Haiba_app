-- Independent teacher portal credentials. This deliberately does not use
-- Supabase Auth. Passwords are stored only as bcrypt hashes via pgcrypto.

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.teacher_admin_credentials (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  email text not null,
  password_hash text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists teacher_admin_credentials_email_unique
  on public.teacher_admin_credentials (lower(email));

create table if not exists public.teacher_admin_sessions (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null references public.teacher_admin_credentials(id) on delete cascade,
  token_hash text not null unique,
  expires_at timestamptz not null default (now() + interval '12 hours'),
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);

alter table public.teacher_admin_credentials enable row level security;
alter table public.teacher_admin_sessions enable row level security;

-- Run this from the SQL editor whenever an admin must be created/reset.
create or replace function public.set_teacher_admin_credentials(
  p_teacher_id uuid,
  p_email text,
  p_password text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if length(trim(p_email)) < 5 or position('@' in p_email) = 0 then
    raise exception 'invalid_admin_email';
  end if;
  if length(p_password) < 8 then
    raise exception 'admin_password_too_short';
  end if;

  insert into public.teacher_admin_credentials (
    teacher_id, email, password_hash, is_active, updated_at
  ) values (
    p_teacher_id,
    lower(trim(p_email)),
    extensions.crypt(p_password, extensions.gen_salt('bf', 12)),
    true,
    now()
  )
  on conflict ((lower(email))) do update set
    teacher_id = excluded.teacher_id,
    password_hash = excluded.password_hash,
    is_active = true,
    updated_at = now();
end;
$$;

create or replace function public.teacher_admin_login(
  p_email text,
  p_password text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_admin public.teacher_admin_credentials%rowtype;
  v_token text;
begin
  select * into v_admin
  from public.teacher_admin_credentials
  where lower(email) = lower(trim(p_email)) and is_active;

  if not found or v_admin.password_hash <> extensions.crypt(p_password, v_admin.password_hash) then
    raise exception 'invalid_admin_credentials' using errcode = 'P0001';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.teacher_admin_sessions (admin_id, token_hash)
  values (
    v_admin.id,
    encode(extensions.digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex')
  );

  return jsonb_build_object(
    'token', v_token,
    'teacher_id', v_admin.teacher_id,
    'email', v_admin.email
  );
end;
$$;

create or replace function public.current_teacher_admin()
returns table (admin_id uuid, teacher_id uuid, email text)
language sql
stable
security definer
set search_path = ''
as $$
  select a.id, a.teacher_id, a.email
  from public.teacher_admin_credentials a
  join public.teacher_admin_sessions s on s.admin_id = a.id
  where s.token_hash = encode(extensions.digest(
    convert_to(
      coalesce((current_setting('request.headers', true)::jsonb ->> 'x-teacher-admin-token'), ''),
      'UTF8'
    ),
    'sha256'
  ), 'hex')
    and s.revoked_at is null
    and s.expires_at > now()
    and a.is_active
  limit 1;
$$;

create or replace function public.teacher_admin_current_session()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'admin_id', a.admin_id,
    'teacher_id', a.teacher_id,
    'email', a.email
  )
  from public.current_teacher_admin() a
  limit 1;
$$;

create or replace function public.teacher_admin_change_password(
  p_current_password text,
  p_new_password text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_admin public.teacher_admin_credentials%rowtype;
begin
  select c.* into v_admin
  from public.teacher_admin_credentials c
  join public.current_teacher_admin() a on a.admin_id = c.id;

  if not found then raise exception 'admin_session_expired' using errcode = 'P0001'; end if;
  if v_admin.password_hash <> extensions.crypt(p_current_password, v_admin.password_hash) then
    raise exception 'invalid_current_password' using errcode = 'P0001';
  end if;
  if length(p_new_password) < 8 then
    raise exception 'admin_password_too_short' using errcode = 'P0001';
  end if;

  update public.teacher_admin_credentials
  set password_hash = extensions.crypt(
        p_new_password,
        extensions.gen_salt('bf', 12)
      ),
      updated_at = now()
  where id = v_admin.id;
end;
$$;

create or replace function public.teacher_admin_logout()
returns void
language sql
security definer
set search_path = ''
as $$
  update public.teacher_admin_sessions
  set revoked_at = now()
  where token_hash = encode(extensions.digest(
    convert_to(
      coalesce((current_setting('request.headers', true)::jsonb ->> 'x-teacher-admin-token'), ''),
      'UTF8'
    ),
    'sha256'
  ), 'hex');
$$;

-- Preserve the existing policy helper while allowing custom admin sessions.
create or replace function public.is_teacher_admin(p_teacher_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.teacher_admins ta
    where ta.user_id = auth.uid() and ta.teacher_id = p_teacher_id and ta.is_active
  ) or exists (
    select 1 from public.current_teacher_admin() a
    where a.teacher_id = p_teacher_id
  );
$$;

-- Existing admin RLS policies also need to accept the anon PostgREST role;
-- the session token is validated by is_teacher_admin above.
alter policy teacher_admin_courses_select on public.courses to anon, authenticated;
alter policy teacher_admin_courses_insert on public.courses to anon, authenticated;
alter policy teacher_admin_courses_update on public.courses to anon, authenticated;
alter policy teacher_admin_courses_delete on public.courses to anon, authenticated;
alter policy teacher_admin_lectures_select on public.lectures to anon, authenticated;
alter policy teacher_admin_lectures_insert on public.lectures to anon, authenticated;
alter policy teacher_admin_lectures_update on public.lectures to anon, authenticated;
alter policy teacher_admin_lectures_delete on public.lectures to anon, authenticated;
alter policy teacher_admin_contents_select on public.lecture_contents to anon, authenticated;
alter policy teacher_admin_contents_insert on public.lecture_contents to anon, authenticated;
alter policy teacher_admin_contents_update on public.lecture_contents to anon, authenticated;
alter policy teacher_admin_contents_delete on public.lecture_contents to anon, authenticated;
alter policy teacher_admin_course_lectures_write on public.course_lectures to anon, authenticated;
alter policy teacher_admin_offers_select on public.commerce_offers to anon, authenticated;
alter policy teacher_admin_offers_insert on public.commerce_offers to anon, authenticated;
alter policy teacher_admin_offers_update on public.commerce_offers to anon, authenticated;
alter policy teacher_admin_offers_delete on public.commerce_offers to anon, authenticated;
alter policy teacher_admin_offer_items_write on public.commerce_offer_items to anon, authenticated;
alter policy teacher_content_insert on storage.objects to anon, authenticated;
alter policy teacher_content_update on storage.objects to anon, authenticated;
alter policy teacher_content_delete on storage.objects to anon, authenticated;

grant select, insert, update, delete on public.courses, public.lectures,
  public.lecture_contents, public.course_lectures,
  public.commerce_offers, public.commerce_offer_items to anon;

revoke all on table public.teacher_admin_credentials, public.teacher_admin_sessions
  from public, anon, authenticated;
revoke all on function public.set_teacher_admin_credentials(uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.set_teacher_admin_credentials(uuid, text, text)
  to service_role, postgres;
revoke all on function public.is_teacher_admin(uuid) from public;
grant execute on function public.is_teacher_admin(uuid) to anon, authenticated;
grant execute on function public.teacher_admin_login(text, text)
  to anon, authenticated;
grant execute on function public.teacher_admin_current_session()
  to anon, authenticated;
grant execute on function public.teacher_admin_change_password(text, text)
  to anon, authenticated;
grant execute on function public.teacher_admin_logout()
  to anon, authenticated;

notify pgrst, 'reload schema';
