create or replace function public.verify_student_sms_signup(
  p_phone_hash text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_updated integer;
begin
  update private.student_sms_otp_codes
  set verified_at = pg_catalog.clock_timestamp()
  where phone_hash = p_phone_hash
    and purpose = 'signup'
    and used_at is null
    and expires_at > pg_catalog.clock_timestamp();
  get diagnostics v_updated = row_count;
  return v_updated = 1;
end;
$$;

create or replace function public.consume_verified_student_sms_signup(
  p_phone_hash text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_updated integer;
begin
  update private.student_sms_otp_codes
  set used_at = pg_catalog.clock_timestamp()
  where phone_hash = p_phone_hash
    and purpose = 'signup'
    and verified_at is not null
    and verified_at > pg_catalog.clock_timestamp() - interval '10 minutes'
    and used_at is null;
  get diagnostics v_updated = row_count;
  return v_updated = 1;
end;
$$;

create or replace function public.verify_student_email_signup(
  p_email_hash text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_updated integer;
begin
  update private.student_email_otp_codes
  set verified_at = pg_catalog.clock_timestamp()
  where email_hash = p_email_hash
    and purpose = 'signup'
    and used_at is null
    and expires_at > pg_catalog.clock_timestamp();
  get diagnostics v_updated = row_count;
  return v_updated = 1;
end;
$$;

create or replace function public.consume_verified_student_email_signup(
  p_email_hash text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_updated integer;
begin
  update private.student_email_otp_codes
  set used_at = pg_catalog.clock_timestamp()
  where email_hash = p_email_hash
    and purpose = 'signup'
    and verified_at is not null
    and verified_at > pg_catalog.clock_timestamp() - interval '10 minutes'
    and used_at is null;
  get diagnostics v_updated = row_count;
  return v_updated = 1;
end;
$$;

revoke all on function public.verify_student_sms_signup(text) from public, anon, authenticated;
revoke all on function public.consume_verified_student_sms_signup(text) from public, anon, authenticated;
revoke all on function public.verify_student_email_signup(text) from public, anon, authenticated;
revoke all on function public.consume_verified_student_email_signup(text) from public, anon, authenticated;

grant execute on function public.verify_student_sms_signup(text) to service_role;
grant execute on function public.consume_verified_student_sms_signup(text) to service_role;
grant execute on function public.verify_student_email_signup(text) to service_role;
grant execute on function public.consume_verified_student_email_signup(text) to service_role;

notify pgrst, 'reload schema';
