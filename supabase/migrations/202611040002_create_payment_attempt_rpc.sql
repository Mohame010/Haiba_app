-- Create payment attempts through a trusted RPC instead of a direct insert
-- into the RLS-protected table.

create or replace function public.create_offer_payment_attempt(
  p_offer_id uuid default null,
  p_item_type text default null,
  p_item_id uuid default null,
  p_amount numeric default null,
  p_provider_invoice_id text default null,
  p_payment_reference text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_student_id uuid := auth.uid();
  v_expected_amount numeric(10, 2);
  v_center_amount numeric(10, 2);
  v_attempt_id uuid;
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;

  if p_offer_id is not null then
    if p_item_type is not null or p_item_id is not null then
      raise exception 'invalid_payment_target' using errcode = 'P0001';
    end if;

    select o.offer_price
    into v_expected_amount
    from public.commerce_offers o
    where o.id = p_offer_id
      and o.is_active
      and (o.starts_at is null or o.starts_at <= now())
      and (o.ends_at is null or o.ends_at > now());

    if v_expected_amount is null then
      raise exception 'offer_not_available' using errcode = 'P0001';
    end if;
  elsif p_item_type = 'lecture' and p_item_id is not null then
    select l.price, l.center_price
    into v_expected_amount, v_center_amount
    from public.lectures l
    where l.id = p_item_id and l.is_published;

    if v_expected_amount is null then
      raise exception 'lecture_not_available' using errcode = 'P0001';
    end if;
  elsif p_item_type = 'course' and p_item_id is not null then
    select c.price
    into v_expected_amount
    from public.courses c
    where c.id = p_item_id and c.is_published;

    if v_expected_amount is null then
      raise exception 'course_not_available' using errcode = 'P0001';
    end if;
  else
    raise exception 'invalid_payment_target' using errcode = 'P0001';
  end if;

  if p_amount is null or (
    abs(p_amount - v_expected_amount) > 0.01
    and (v_center_amount is null or abs(p_amount - v_center_amount) > 0.01)
  ) then
    raise exception 'invalid_payment_amount' using errcode = 'P0001';
  end if;

  insert into public.offer_payment_attempts (
    student_id, offer_id, item_type, item_id, provider,
    provider_invoice_id, payment_reference, amount, status
  ) values (
    v_student_id, p_offer_id, p_item_type, p_item_id, 'fawaterk',
    p_provider_invoice_id, p_payment_reference, p_amount, 'pending'
  )
  returning id into v_attempt_id;

  return v_attempt_id;
end;
$$;

revoke all on function public.create_offer_payment_attempt(
  uuid, text, uuid, numeric, text, text
) from public, anon;
grant execute on function public.create_offer_payment_attempt(
  uuid, text, uuid, numeric, text, text
) to authenticated;

