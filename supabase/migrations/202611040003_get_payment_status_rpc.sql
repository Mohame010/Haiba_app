-- Read a student's own payment attempt without depending on table SELECT RLS.

create or replace function public.get_offer_payment_status(p_attempt_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_status text;
begin
  if auth.uid() is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;

  select a.status
  into v_status
  from public.offer_payment_attempts a
  where a.id = p_attempt_id
    and a.student_id = auth.uid();

  return coalesce(v_status, 'missing');
end;
$$;

revoke all on function public.get_offer_payment_status(uuid) from public, anon;
grant execute on function public.get_offer_payment_status(uuid) to authenticated;

