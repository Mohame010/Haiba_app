-- The server chooses a provider for each new attempt; existing attempts keep theirs.
insert into public.app_settings (key, value)
values ('active_payment_gateway', '{"provider":"kashier"}'::jsonb)
on conflict (key) do nothing;

create or replace function public.confirm_offer_payment_for_provider(p_provider text, p_provider_invoice_id text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_attempt public.offer_payment_attempts%rowtype;
  v_item record;
  v_entitlement_id uuid;
  v_lecture_id uuid;
  v_count integer := 0;
  v_duration_days integer;
  v_starts_at timestamptz;
  v_matching_attempts integer;
begin
  select count(*) into v_matching_attempts
  from public.offer_payment_attempts
  where provider = p_provider
    and provider_invoice_id = p_provider_invoice_id;

  if v_matching_attempts > 1 then
    raise exception 'duplicate_provider_invoice_reference'
      using errcode = 'P0001';
  end if;

  select * into v_attempt
  from public.offer_payment_attempts
  where provider = p_provider
    and provider_invoice_id = p_provider_invoice_id
  for update;

  if not found then
    raise exception 'payment_attempt_not_found' using errcode = 'P0001';
  end if;
  if v_attempt.status = 'paid' then
    return jsonb_build_object('success', true, 'already_confirmed', true);
  end if;
  if v_attempt.status <> 'pending' then
    raise exception 'payment_attempt_not_pending' using errcode = 'P0001';
  end if;

  if v_attempt.offer_id is null
     and v_attempt.item_type = 'novel_subscription' then
    select p.duration_days into v_duration_days
    from public.novel_subscription_plans p
    where p.id = v_attempt.item_id;
    if v_duration_days is null then
      raise exception 'novel_subscription_plan_not_found' using errcode = 'P0001';
    end if;

    select greatest(coalesce(max(s.expires_at), now()), now())
    into v_starts_at
    from public.student_novel_subscriptions s
    where s.student_id = v_attempt.student_id
      and s.expires_at > now();

    insert into public.student_novel_subscriptions (
      student_id, plan_id, payment_attempt_id, starts_at, expires_at
    ) values (
      v_attempt.student_id,
      v_attempt.item_id,
      v_attempt.id,
      v_starts_at,
      v_starts_at + make_interval(days => v_duration_days)
    );

    update public.offer_payment_attempts
    set status = 'paid', paid_at = now()
    where id = v_attempt.id;

    return jsonb_build_object(
      'success', true,
      'subscription_expires_at',
      v_starts_at + make_interval(days => v_duration_days)
    );
  end if;

  for v_item in
    select oi.item_type, oi.lecture_id, oi.course_id,
           oi.access_duration_days, oi.view_limit
    from public.commerce_offer_items oi
    where v_attempt.offer_id is not null and oi.offer_id = v_attempt.offer_id
    union all
    select v_attempt.item_type,
           case when v_attempt.item_type = 'lecture' then v_attempt.item_id else null end,
           case when v_attempt.item_type = 'course' then v_attempt.item_id else null end,
           null::integer, null::integer
    where v_attempt.offer_id is null
  loop
    insert into public.student_entitlements (
      student_id, item_type, lecture_id, course_id, source_type, source_id,
      expires_at, view_limit
    ) values (
      v_attempt.student_id, v_item.item_type, v_item.lecture_id, v_item.course_id,
      'payment', v_attempt.id,
      case when v_item.access_duration_days is null then null
           else now() + make_interval(days => v_item.access_duration_days) end,
      v_item.view_limit
    ) returning id into v_entitlement_id;

    if v_item.item_type = 'course' then
      insert into public.course_enrollments (course_id, student_id, status)
      values (v_item.course_id, v_attempt.student_id, 'active')
      on conflict (course_id, student_id) do update set status = 'active';
    end if;

    for v_lecture_id in
      select v_item.lecture_id where v_item.item_type = 'lecture'
      union all
      select cl.lecture_id from public.course_lectures cl
      where v_item.item_type = 'course' and cl.course_id = v_item.course_id
    loop
      insert into public.student_lecture_access (
        student_id, lecture_id, is_unlocked, expires_at, view_limit,
        views_used, entitlement_id
      ) values (
        v_attempt.student_id, v_lecture_id, true,
        case when v_item.access_duration_days is null then null
             else now() + make_interval(days => v_item.access_duration_days) end,
        v_item.view_limit, 0, v_entitlement_id
      )
      on conflict (student_id, lecture_id) do update set
        is_unlocked = true,
        expires_at = excluded.expires_at,
        view_limit = excluded.view_limit,
        views_used = 0,
        entitlement_id = excluded.entitlement_id;
    end loop;
    v_count := v_count + 1;
  end loop;

  update public.offer_payment_attempts
  set status = 'paid', paid_at = now()
  where id = v_attempt.id;

  return jsonb_build_object('success', true, 'items_unlocked', v_count);
end;
$$;
revoke all on function public.confirm_offer_payment_for_provider(text, text)
  from public, anon, authenticated;
grant execute on function public.confirm_offer_payment_for_provider(text, text)
  to service_role;
