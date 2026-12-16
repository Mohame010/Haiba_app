create table if not exists private.student_email_otp_rate_limits (
  email_hash text primary key,
  window_started_at timestamptz not null default now(),
  request_count integer not null default 0,
  blocked_until timestamptz
);

create table if not exists private.student_password_reset_weekly_limits (
  identifier_hash text primary key,
  window_started_at timestamptz not null default now(),
  request_count integer not null default 0
);

revoke all on table private.student_email_otp_rate_limits from public, anon, authenticated;
revoke all on table private.student_password_reset_weekly_limits from public, anon, authenticated;

create or replace function public.reserve_student_email_otp_send(p_email_hash text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_limit private.student_email_otp_rate_limits%rowtype;
begin
  insert into private.student_email_otp_rate_limits(email_hash)
  values (p_email_hash) on conflict (email_hash) do nothing;

  select * into v_limit from private.student_email_otp_rate_limits
  where email_hash = p_email_hash for update;

  if v_limit.blocked_until > v_now then
    return pg_catalog.jsonb_build_object(
      'allowed', false, 'blocked_until', v_limit.blocked_until
    );
  end if;

  if v_limit.window_started_at <= v_now - interval '24 hours'
     or v_limit.blocked_until is not null then
    update private.student_email_otp_rate_limits
    set window_started_at = v_now, request_count = 0, blocked_until = null
    where email_hash = p_email_hash returning * into v_limit;
  end if;

  if v_limit.request_count >= 3 then
    update private.student_email_otp_rate_limits
    set blocked_until = v_now + interval '24 hours'
    where email_hash = p_email_hash returning * into v_limit;
    return pg_catalog.jsonb_build_object(
      'allowed', false, 'blocked_until', v_limit.blocked_until
    );
  end if;

  update private.student_email_otp_rate_limits
  set request_count = request_count + 1
  where email_hash = p_email_hash;
  return pg_catalog.jsonb_build_object('allowed', true);
end;
$$;

create or replace function public.reserve_password_reset_weekly(p_identifier_hash text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_limit private.student_password_reset_weekly_limits%rowtype;
  v_support_phone text;
begin
  insert into private.student_password_reset_weekly_limits(identifier_hash)
  values (p_identifier_hash) on conflict (identifier_hash) do nothing;
  select * into v_limit from private.student_password_reset_weekly_limits
  where identifier_hash = p_identifier_hash for update;

  if v_limit.window_started_at > v_now - interval '7 days'
     and v_limit.request_count >= 1 then
    select settings.value ->> 'phone' into v_support_phone
    from public.app_settings settings where settings.key = 'student_support';
    return pg_catalog.jsonb_build_object(
      'allowed', false, 'support_phone', v_support_phone,
      'retry_after_seconds', extract(epoch from
        (v_limit.window_started_at + interval '7 days' - v_now))::integer
    );
  end if;

  update private.student_password_reset_weekly_limits
  set window_started_at = v_now, request_count = 1
  where identifier_hash = p_identifier_hash;
  return pg_catalog.jsonb_build_object('allowed', true);
end;
$$;

revoke all on function public.reserve_student_email_otp_send(text) from public, anon, authenticated;
revoke all on function public.reserve_password_reset_weekly(text) from public, anon, authenticated;
grant execute on function public.reserve_student_email_otp_send(text) to service_role;
grant execute on function public.reserve_password_reset_weekly(text) to service_role;

notify pgrst, 'reload schema';
