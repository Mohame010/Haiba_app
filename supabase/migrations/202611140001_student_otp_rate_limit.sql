create schema if not exists private;

create table if not exists private.student_otp_rate_limits (
  phone_hash text primary key,
  window_started_at timestamptz not null default now(),
  request_count integer not null default 0,
  blocked_until timestamptz
);

revoke all on schema private from public, anon, authenticated;
revoke all on table private.student_otp_rate_limits
  from public, anon, authenticated;

create or replace function public.reserve_student_otp_send(p_phone_hash text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_limit private.student_otp_rate_limits%rowtype;
  v_support_phone text;
begin
  if p_phone_hash is null or p_phone_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_otp_phone_hash' using errcode = '22023';
  end if;

  insert into private.student_otp_rate_limits (phone_hash)
  values (p_phone_hash)
  on conflict (phone_hash) do nothing;

  select *
  into v_limit
  from private.student_otp_rate_limits
  where phone_hash = p_phone_hash
  for update;

  if v_limit.blocked_until > v_now then
    select settings.value ->> 'phone'
    into v_support_phone
    from public.app_settings as settings
    where settings.key = 'student_support';

    return pg_catalog.jsonb_build_object(
      'allowed', false,
      'blocked_until', v_limit.blocked_until,
      'support_phone', v_support_phone
    );
  end if;

  if v_limit.window_started_at <= v_now - interval '24 hours'
     or v_limit.blocked_until is not null then
    update private.student_otp_rate_limits
    set
      window_started_at = v_now,
      request_count = 0,
      blocked_until = null
    where phone_hash = p_phone_hash
    returning * into v_limit;
  end if;

  if v_limit.request_count >= 3 then
    update private.student_otp_rate_limits
    set blocked_until = v_now + interval '24 hours'
    where phone_hash = p_phone_hash
    returning * into v_limit;

    select settings.value ->> 'phone'
    into v_support_phone
    from public.app_settings as settings
    where settings.key = 'student_support';

    return pg_catalog.jsonb_build_object(
      'allowed', false,
      'blocked_until', v_limit.blocked_until,
      'support_phone', v_support_phone
    );
  end if;

  update private.student_otp_rate_limits
  set request_count = request_count + 1
  where phone_hash = p_phone_hash;

  return pg_catalog.jsonb_build_object('allowed', true);
end;
$$;

revoke all on function public.reserve_student_otp_send(text)
  from public, anon, authenticated;
grant execute on function public.reserve_student_otp_send(text)
  to service_role;

notify pgrst, 'reload schema';
