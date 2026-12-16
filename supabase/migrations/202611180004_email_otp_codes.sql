create table if not exists private.student_email_otp_codes (
  email_hash text primary key,
  code_hash text not null,
  expires_at timestamptz not null,
  attempts integer not null default 0,
  used_at timestamptz,
  verified_at timestamptz,
  purpose text not null default 'signup'
);

revoke all on table private.student_email_otp_codes from public, anon, authenticated;

create or replace function public.get_student_email_otp(p_email_hash text)
returns table(code_hash text, expires_at timestamptz, attempts integer, used_at timestamptz, verified_at timestamptz, purpose text)
language sql security definer set search_path = '' as $$
  select c.code_hash, c.expires_at, c.attempts, c.used_at, c.verified_at, c.purpose
  from private.student_email_otp_codes c
  where c.email_hash = p_email_hash;
$$;

create or replace function public.upsert_student_email_otp(
  p_email_hash text, p_code_hash text, p_expires_at timestamptz, p_purpose text
)
returns void language sql security definer set search_path = '' as $$
  insert into private.student_email_otp_codes(
    email_hash, code_hash, expires_at, attempts, used_at, verified_at, purpose
  ) values (p_email_hash, p_code_hash, p_expires_at, 0, null, null, p_purpose)
  on conflict (email_hash) do update set
    code_hash = excluded.code_hash,
    expires_at = excluded.expires_at,
    attempts = 0,
    used_at = null,
    verified_at = null,
    purpose = excluded.purpose;
$$;

create or replace function public.increment_student_email_otp_attempt(p_email_hash text)
returns void language sql security definer set search_path = '' as $$
  update private.student_email_otp_codes set attempts = attempts + 1
  where email_hash = p_email_hash;
$$;

create or replace function public.consume_student_email_otp(p_email_hash text)
returns void language sql security definer set search_path = '' as $$
  update private.student_email_otp_codes set used_at = pg_catalog.clock_timestamp()
  where email_hash = p_email_hash;
$$;

create or replace function public.verify_student_email_password_reset(p_email_hash text)
returns void language sql security definer set search_path = '' as $$
  update private.student_email_otp_codes set verified_at = pg_catalog.clock_timestamp()
  where email_hash = p_email_hash and purpose = 'reset' and used_at is null;
$$;

create or replace function public.consume_verified_student_email_reset(p_email_hash text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_updated integer;
begin
  update private.student_email_otp_codes
  set used_at = pg_catalog.clock_timestamp()
  where email_hash = p_email_hash
    and purpose = 'reset'
    and verified_at is not null
    and verified_at > pg_catalog.clock_timestamp() - interval '10 minutes'
    and used_at is null;
  get diagnostics v_updated = row_count;
  return v_updated = 1;
end;
$$;

revoke all on function public.get_student_email_otp(text) from public, anon, authenticated;
revoke all on function public.upsert_student_email_otp(text, text, timestamptz, text) from public, anon, authenticated;
revoke all on function public.increment_student_email_otp_attempt(text) from public, anon, authenticated;
revoke all on function public.consume_student_email_otp(text) from public, anon, authenticated;
revoke all on function public.verify_student_email_password_reset(text) from public, anon, authenticated;
revoke all on function public.consume_verified_student_email_reset(text) from public, anon, authenticated;
grant execute on function public.get_student_email_otp(text) to service_role;
grant execute on function public.upsert_student_email_otp(text, text, timestamptz, text) to service_role;
grant execute on function public.increment_student_email_otp_attempt(text) to service_role;
grant execute on function public.consume_student_email_otp(text) to service_role;
grant execute on function public.verify_student_email_password_reset(text) to service_role;
grant execute on function public.consume_verified_student_email_reset(text) to service_role;

notify pgrst, 'reload schema';
