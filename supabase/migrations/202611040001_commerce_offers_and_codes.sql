-- Commerce offers, student-specific cash codes and time/view-limited access.

create table if not exists public.commerce_offers (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  title text not null,
  description text not null default '',
  badge_text text,
  image_url text,
  original_price numeric(10, 2),
  offer_price numeric(10, 2) not null check (offer_price >= 0),
  currency text not null default 'EGP',
  is_active boolean not null default true,
  starts_at timestamptz,
  ends_at timestamptz,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  check (original_price is null or original_price >= offer_price)
);

create table if not exists public.commerce_offer_items (
  id uuid primary key default gen_random_uuid(),
  offer_id uuid not null references public.commerce_offers(id) on delete cascade,
  item_type text not null check (item_type in ('lecture', 'course')),
  lecture_id uuid references public.lectures(id) on delete cascade,
  course_id uuid references public.courses(id) on delete cascade,
  access_duration_days integer check (access_duration_days is null or access_duration_days > 0),
  view_limit integer check (view_limit is null or view_limit > 0),
  sort_order integer not null default 0,
  check (
    (item_type = 'lecture' and lecture_id is not null and course_id is null) or
    (item_type = 'course' and course_id is not null and lecture_id is null)
  )
);

create table if not exists public.student_entitlements (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references auth.users(id) on delete cascade,
  item_type text not null check (item_type in ('lecture', 'course')),
  lecture_id uuid references public.lectures(id) on delete cascade,
  course_id uuid references public.courses(id) on delete cascade,
  source_type text not null check (source_type in ('code', 'payment', 'admin')),
  source_id uuid,
  starts_at timestamptz not null default now(),
  expires_at timestamptz,
  view_limit integer check (view_limit is null or view_limit > 0),
  views_used integer not null default 0 check (views_used >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  check (
    (item_type = 'lecture' and lecture_id is not null and course_id is null) or
    (item_type = 'course' and course_id is not null and lecture_id is null)
  )
);

create table if not exists public.student_access_codes (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  target_student_id uuid not null references auth.users(id) on delete cascade,
  offer_id uuid not null references public.commerce_offers(id) on delete restrict,
  code text not null unique,
  note text,
  max_redemptions integer not null default 1 check (max_redemptions > 0),
  redemption_count integer not null default 0 check (redemption_count >= 0),
  expires_at timestamptz,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id)
);

create table if not exists public.student_access_code_redemptions (
  id uuid primary key default gen_random_uuid(),
  code_id uuid not null references public.student_access_codes(id) on delete cascade,
  student_id uuid not null references auth.users(id) on delete cascade,
  redeemed_at timestamptz not null default now(),
  unique (code_id, student_id)
);

create table if not exists public.offer_payment_attempts (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references auth.users(id) on delete cascade,
  offer_id uuid references public.commerce_offers(id) on delete restrict,
  item_type text check (item_type in ('lecture', 'course')),
  item_id uuid,
  provider text not null default 'fawaterk',
  provider_invoice_id text,
  payment_reference text,
  amount numeric(10, 2) not null,
  status text not null default 'pending' check (status in ('pending', 'paid', 'failed', 'expired')),
  created_at timestamptz not null default now(),
  paid_at timestamptz
);

-- Keep reruns safe if an earlier version of this migration created the table
-- before a later statement failed.
alter table public.offer_payment_attempts
  add column if not exists item_type text,
  add column if not exists item_id uuid;
alter table public.offer_payment_attempts
  alter column offer_id drop not null;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conrelid = 'public.offer_payment_attempts'::regclass
      and conname = 'offer_payment_attempts_target_check'
  ) then
    alter table public.offer_payment_attempts
      add constraint offer_payment_attempts_target_check check (
        (offer_id is not null and item_type is null and item_id is null) or
        (offer_id is null and item_type in ('lecture', 'course') and item_id is not null)
      );
  end if;
end
$$;

create index if not exists commerce_offers_teacher_active_idx
  on public.commerce_offers (teacher_id, is_active, sort_order);
create index if not exists student_entitlements_lookup_idx
  on public.student_entitlements (student_id, lecture_id, course_id, is_active);
create index if not exists student_access_codes_target_idx
  on public.student_access_codes (target_student_id, is_active);

alter table public.student_lecture_access
  add column if not exists expires_at timestamptz,
  add column if not exists view_limit integer,
  add column if not exists views_used integer not null default 0,
  add column if not exists entitlement_id uuid references public.student_entitlements(id) on delete set null;

create or replace function public.redeem_student_access_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_student uuid := auth.uid();
  v_code public.student_access_codes%rowtype;
  v_item record;
  v_entitlement_id uuid;
  v_expires_at timestamptz;
  v_lecture_id uuid;
  v_count integer := 0;
begin
  if v_student is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;

  select * into v_code
  from public.student_access_codes
  where code = upper(trim(p_code))
  for update;

  if not found or not v_code.is_active then
    raise exception 'invalid_code' using errcode = 'P0001';
  end if;
  if v_code.target_student_id <> v_student then
    raise exception 'code_not_assigned_to_student' using errcode = 'P0001';
  end if;
  if v_code.expires_at is not null and v_code.expires_at <= now() then
    raise exception 'code_expired' using errcode = 'P0001';
  end if;
  if v_code.redemption_count >= v_code.max_redemptions then
    raise exception 'code_already_used' using errcode = 'P0001';
  end if;
  if not exists (
    select 1 from public.commerce_offers o
    where o.id = v_code.offer_id and o.is_active
      and (o.starts_at is null or o.starts_at <= now())
      and (o.ends_at is null or o.ends_at > now())
  ) then
    raise exception 'offer_not_available' using errcode = 'P0001';
  end if;

  insert into public.student_access_code_redemptions (code_id, student_id)
  values (v_code.id, v_student);

  for v_item in
    select * from public.commerce_offer_items
    where offer_id = v_code.offer_id
    order by sort_order
  loop
    v_expires_at := case
      when v_item.access_duration_days is null then null
      else now() + make_interval(days => v_item.access_duration_days)
    end;

    insert into public.student_entitlements (
      student_id, item_type, lecture_id, course_id, source_type, source_id,
      expires_at, view_limit
    ) values (
      v_student, v_item.item_type, v_item.lecture_id, v_item.course_id,
      'code', v_code.id, v_expires_at, v_item.view_limit
    ) returning id into v_entitlement_id;

    if v_item.item_type = 'course' then
      insert into public.course_enrollments (course_id, student_id, status)
      values (v_item.course_id, v_student, 'active')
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
        v_student, v_lecture_id, true, v_expires_at, v_item.view_limit,
        0, v_entitlement_id
      )
      on conflict (student_id, lecture_id) do update set
        is_unlocked = true,
        expires_at = case
          when excluded.expires_at is null then null
          when public.student_lecture_access.expires_at is null then excluded.expires_at
          else greatest(public.student_lecture_access.expires_at, excluded.expires_at)
        end,
        view_limit = case
          when excluded.view_limit is null then null
          when public.student_lecture_access.view_limit is null then excluded.view_limit
          else greatest(public.student_lecture_access.view_limit, excluded.view_limit)
        end,
        views_used = 0,
        entitlement_id = excluded.entitlement_id;
    end loop;
    v_count := v_count + 1;
  end loop;

  if v_count = 0 then
    raise exception 'offer_has_no_items' using errcode = 'P0001';
  end if;

  update public.student_access_codes
  set redemption_count = redemption_count + 1,
      is_active = (redemption_count + 1) < max_redemptions
  where id = v_code.id;

  return jsonb_build_object(
    'success', true,
    'offer_id', v_code.offer_id,
    'items_unlocked', v_count
  );
end;
$$;

create or replace function public.consume_lecture_access(p_lecture_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_access public.student_lecture_access%rowtype;
begin
  select * into v_access
  from public.student_lecture_access
  where student_id = auth.uid() and lecture_id = p_lecture_id and is_unlocked
  for update;

  if not found then
    return jsonb_build_object('allowed', false, 'reason', 'not_unlocked');
  end if;
  if v_access.expires_at is not null and v_access.expires_at <= now() then
    return jsonb_build_object('allowed', false, 'reason', 'expired');
  end if;
  if v_access.view_limit is not null and v_access.views_used >= v_access.view_limit then
    return jsonb_build_object('allowed', false, 'reason', 'view_limit_reached');
  end if;

  if v_access.view_limit is not null then
    update public.student_lecture_access
    set views_used = views_used + 1
    where id = v_access.id;
  end if;

  return jsonb_build_object(
    'allowed', true,
    'expires_at', v_access.expires_at,
    'remaining_views', case
      when v_access.view_limit is null then null
      else greatest(v_access.view_limit - v_access.views_used - 1, 0)
    end
  );
end;
$$;

-- Called only by a trusted webhook/Edge Function after it verifies the
-- provider signature and paid amount. Never expose this RPC to the app.
create or replace function public.confirm_offer_payment(p_provider_invoice_id text)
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
begin
  select * into v_attempt
  from public.offer_payment_attempts
  where provider_invoice_id = p_provider_invoice_id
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

alter table public.commerce_offers enable row level security;
alter table public.commerce_offer_items enable row level security;
alter table public.student_entitlements enable row level security;
alter table public.student_access_codes enable row level security;
alter table public.student_access_code_redemptions enable row level security;
alter table public.offer_payment_attempts enable row level security;

drop policy if exists commerce_offers_read_active on public.commerce_offers;
create policy commerce_offers_read_active on public.commerce_offers
  for select to authenticated using (
    is_active and (starts_at is null or starts_at <= now()) and (ends_at is null or ends_at > now())
  );
drop policy if exists commerce_offer_items_read_active on public.commerce_offer_items;
create policy commerce_offer_items_read_active on public.commerce_offer_items
  for select to authenticated using (
    exists (select 1 from public.commerce_offers o where o.id = offer_id and o.is_active)
  );
drop policy if exists student_entitlements_read_own on public.student_entitlements;
create policy student_entitlements_read_own on public.student_entitlements
  for select to authenticated using (student_id = auth.uid());
drop policy if exists code_redemptions_read_own on public.student_access_code_redemptions;
create policy code_redemptions_read_own on public.student_access_code_redemptions
  for select to authenticated using (student_id = auth.uid());
drop policy if exists offer_payment_attempts_read_own on public.offer_payment_attempts;
create policy offer_payment_attempts_read_own on public.offer_payment_attempts
  for select to authenticated using (student_id = auth.uid());
drop policy if exists offer_payment_attempts_create_own on public.offer_payment_attempts;
create policy offer_payment_attempts_create_own on public.offer_payment_attempts
  for insert to authenticated with check (student_id = auth.uid() and status = 'pending');

grant select on public.commerce_offers, public.commerce_offer_items,
  public.student_entitlements, public.student_access_code_redemptions,
  public.offer_payment_attempts to authenticated;
grant insert on public.offer_payment_attempts to authenticated;
grant execute on function public.redeem_student_access_code(text) to authenticated;
grant execute on function public.consume_lecture_access(uuid) to authenticated;
revoke all on function public.confirm_offer_payment(text) from public, anon, authenticated;
grant execute on function public.confirm_offer_payment(text) to service_role;

