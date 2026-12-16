-- Rate-limited server-only lookup for the registration Edge Function.

create schema if not exists private;

create table if not exists private.phone_check_rate_limits (
  client_key text primary key,
  window_started_at timestamptz not null default now(),
  request_count integer not null default 1
);

revoke all on schema private from public, anon, authenticated;
revoke all on all tables in schema private from public, anon, authenticated;

-- public.students.phone is already unique in the project schema. Keep this
-- idempotent index for databases created before that constraint was added.
create index if not exists idx_students_phone_registration_lookup
  on public.students (phone);

create or replace function public.check_phone_registration_server(
  p_phone_e164 text,
  p_phone_local text,
  p_client_key text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  insert into private.phone_check_rate_limits as limits (
    client_key,
    window_started_at,
    request_count
  )
  values (p_client_key, now(), 1)
  on conflict (client_key) do update
  set
    request_count = case
      when limits.window_started_at < now() - interval '10 minutes' then 1
      else limits.request_count + 1
    end,
    window_started_at = case
      when limits.window_started_at < now() - interval '10 minutes' then now()
      else limits.window_started_at
    end
  returning request_count into v_count;

  if v_count > 20 then
    raise exception 'phone_check_rate_limit' using errcode = 'P0001';
  end if;

  return exists (
    select 1
    from public.students s
    where s.phone = p_phone_e164 or s.phone = p_phone_local
    limit 1
  );
end;
$$;

revoke all on function public.check_phone_registration_server(text, text, text)
  from public, anon, authenticated;
grant execute on function public.check_phone_registration_server(text, text, text)
  to service_role;

-- Make the newly-created RPC immediately visible to PostgREST/Edge Functions.
notify pgrst, 'reload schema';
