create table if not exists public.novel_subscription_plans (
  id uuid primary key,
  name text not null,
  duration_days integer not null check (duration_days > 0),
  price numeric(10, 2) not null check (price > 0),
  currency text not null default 'EGP',
  is_active boolean not null default true,
  sort_order integer not null default 0
);

insert into public.novel_subscription_plans
  (id, name, duration_days, price, sort_order)
values
  ('00000000-0000-4000-8000-000000000070', 'شهري', 30, 70, 1),
  ('00000000-0000-4000-8000-000000000350', '6 أشهر', 180, 350, 2),
  ('00000000-0000-4000-8000-000000000600', 'سنوي', 365, 600, 3)
on conflict (id) do nothing;

create table if not exists public.student_novel_subscriptions (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references auth.users(id) on delete cascade,
  plan_id uuid not null references public.novel_subscription_plans(id) on delete restrict,
  payment_attempt_id uuid not null unique
    references public.offer_payment_attempts(id) on delete restrict,
  starts_at timestamptz not null,
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  check (expires_at > starts_at)
);

create index if not exists student_novel_subscriptions_active_idx
  on public.student_novel_subscriptions (student_id, expires_at desc);

create table if not exists public.student_novel_listening_usage (
  student_id uuid not null references auth.users(id) on delete cascade,
  usage_date date not null default current_date,
  seconds_used integer not null default 0 check (seconds_used between 0 and 180),
  primary key (student_id, usage_date)
);

create index if not exists student_novel_listening_usage_date_idx
  on public.student_novel_listening_usage (usage_date);

with ranked_annotations as (
  select id,
    row_number() over (
      partition by student_id, chapter_id, selected_text, annotation_type
      order by created_at desc, id desc
    ) as row_number
  from public.novel_annotations
)
delete from public.novel_annotations a
using ranked_annotations r
where a.id = r.id and r.row_number > 1;

create unique index if not exists novel_annotations_unique_student_selection
  on public.novel_annotations
  (student_id, chapter_id, selected_text, annotation_type);

alter table public.offer_payment_attempts
  drop constraint if exists offer_payment_attempts_item_type_check,
  drop constraint if exists offer_payment_attempts_target_check;

alter table public.offer_payment_attempts
  add constraint offer_payment_attempts_target_check check (
    (offer_id is not null and item_type is null and item_id is null) or
    (offer_id is null and item_type in ('lecture', 'course') and item_id is not null) or
    (offer_id is null and item_type = 'novel_subscription' and item_id is not null)
  );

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
  v_duration_days integer;
  v_starts_at timestamptz;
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

create or replace function public.get_novel_listening_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_student_id uuid := auth.uid();
  v_seconds integer := 0;
  v_subscribed boolean := false;
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;

  select u.seconds_used into v_seconds
  from public.student_novel_listening_usage u
  where u.student_id = v_student_id and u.usage_date = current_date;

  select exists (
    select 1 from public.student_novel_subscriptions s
    where s.student_id = v_student_id and s.expires_at > now()
  ) into v_subscribed;

  return jsonb_build_object(
    'seconds_used', coalesce(v_seconds, 0),
    'has_subscription', v_subscribed
  );
end;
$$;

create or replace function public.consume_novel_listening_seconds(p_seconds integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_student_id uuid := auth.uid();
  v_seconds integer;
  v_subscribed boolean := false;
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;
  if p_seconds is null or p_seconds < 1 or p_seconds > 10 then
    raise exception 'invalid_listening_increment' using errcode = 'P0001';
  end if;

  select exists (
    select 1 from public.student_novel_subscriptions s
    where s.student_id = v_student_id and s.expires_at > now()
  ) into v_subscribed;

  if v_subscribed then
    select coalesce(u.seconds_used, 0) into v_seconds
    from public.student_novel_listening_usage u
    where u.student_id = v_student_id and u.usage_date = current_date;
    return jsonb_build_object(
      'allowed', true,
      'seconds_used', coalesce(v_seconds, 0),
      'has_subscription', true
    );
  end if;

  insert into public.student_novel_listening_usage (student_id, usage_date, seconds_used)
  values (v_student_id, current_date, p_seconds)
  on conflict (student_id, usage_date) do update
  set seconds_used =
    least(
      public.student_novel_listening_usage.seconds_used + p_seconds,
      180
    )
  returning seconds_used into v_seconds;

  return jsonb_build_object(
    'allowed', v_seconds < 180,
    'seconds_used', v_seconds,
    'has_subscription', false
  );
end;
$$;

alter table public.novel_subscription_plans enable row level security;
alter table public.student_novel_subscriptions enable row level security;
alter table public.student_novel_listening_usage enable row level security;

drop policy if exists novel_subscription_plans_read_active
  on public.novel_subscription_plans;
create policy novel_subscription_plans_read_active
  on public.novel_subscription_plans
  for select using (is_active);

drop policy if exists student_novel_subscriptions_read_own
  on public.student_novel_subscriptions;
create policy student_novel_subscriptions_read_own
  on public.student_novel_subscriptions
  for select to authenticated using (student_id = auth.uid());

drop policy if exists "chapters of published novels are readable"
  on public.novel_chapters;
create policy novel_chapters_read_free_or_subscribed
  on public.novel_chapters
  for select using (
    exists (
      select 1 from public.novels n
      where n.id = novel_id
        and n.is_published
        and (
          n.is_free
          or exists (
            select 1 from public.student_novel_subscriptions s
            where s.student_id = auth.uid() and s.expires_at > now()
          )
        )
    )
  );

drop policy if exists "words of published novels are readable"
  on public.novel_words;
create policy novel_words_read_free_or_subscribed
  on public.novel_words
  for select using (
    exists (
      select 1 from public.novels n
      where n.id = novel_id
        and n.is_published
        and (
          n.is_free
          or exists (
            select 1 from public.student_novel_subscriptions s
            where s.student_id = auth.uid() and s.expires_at > now()
          )
        )
    )
  );

create unique index if not exists novels_single_free_title_idx
  on public.novels ((is_free))
  where is_free;

revoke all on function public.get_novel_listening_status()
  from public, anon;
revoke all on function public.consume_novel_listening_seconds(integer)
  from public, anon;
grant execute on function public.get_novel_listening_status()
  to authenticated;
grant execute on function public.consume_novel_listening_seconds(integer)
  to authenticated;
grant select on public.novel_subscription_plans,
  public.student_novel_subscriptions to authenticated, anon;
grant select on public.novel_subscription_plans to anon;
revoke all on public.student_novel_listening_usage from public, anon, authenticated;

notify pgrst, 'reload schema';
