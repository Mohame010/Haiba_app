-- Free daily OCR quota for scanned PDFs and images, with higher/unlimited allowance for subscribed students.

alter table public.novel_subscription_plans
  add column if not exists ocr_daily_limit integer;

-- Default: subscribed plans get unlimited OCR (null), free users get 10 pages/images per day.
update public.novel_subscription_plans
set ocr_daily_limit = null
where ocr_daily_limit is null;

create table if not exists public.student_ocr_usage (
  student_id uuid not null references auth.users(id) on delete cascade,
  usage_date date not null default current_date,
  pages_used integer not null default 0 check (pages_used >= 0),
  primary key (student_id, usage_date)
);

alter table public.student_ocr_usage enable row level security;

drop policy if exists student_ocr_usage_read_own on public.student_ocr_usage;
create policy student_ocr_usage_read_own
  on public.student_ocr_usage
  for select
  using (auth.uid() = student_id);

create or replace function public.get_ocr_quota_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_student uuid := auth.uid();
  v_sub public.student_novel_subscriptions%rowtype;
  v_plan public.novel_subscription_plans%rowtype;
  v_used integer := 0;
  v_free_limit integer := 10;
  v_limit integer := 10;
begin
  if v_student is null then
    return jsonb_build_object(
      'has_subscription', false,
      'pages_used', 0,
      'daily_limit', v_free_limit,
      'remaining', v_free_limit,
      'unlimited', false
    );
  end if;

  select coalesce(pages_used, 0)
    into v_used
    from public.student_ocr_usage
   where student_id = v_student and usage_date = current_date;

  v_used := coalesce(v_used, 0);

  select * into v_sub
    from public.student_novel_subscriptions
   where student_id = v_student and expires_at > now()
   order by expires_at desc
   limit 1;

  if found then
    select * into v_plan
      from public.novel_subscription_plans
     where id = v_sub.plan_id;

    if v_plan.ocr_daily_limit is null then
      return jsonb_build_object(
        'has_subscription', true,
        'pages_used', v_used,
        'daily_limit', null,
        'remaining', null,
        'unlimited', true
      );
    end if;

    v_limit := v_plan.ocr_daily_limit;
    return jsonb_build_object(
      'has_subscription', true,
      'pages_used', v_used,
      'daily_limit', v_limit,
      'remaining', greatest(0, v_limit - v_used),
      'unlimited', false
    );
  end if;

  return jsonb_build_object(
    'has_subscription', false,
    'pages_used', v_used,
    'daily_limit', v_free_limit,
    'remaining', greatest(0, v_free_limit - v_used),
    'unlimited', false
  );
end;
$$;

create or replace function public.consume_ocr_quota(p_pages integer default 1)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_student uuid := auth.uid();
  v_status jsonb;
  v_unlimited boolean;
  v_limit integer;
  v_used integer;
  v_allowed boolean;
begin
  if p_pages is null or p_pages < 1 or p_pages > 50 then
    raise exception 'invalid_ocr_page_increment';
  end if;

  v_status := public.get_ocr_quota_status();
  v_unlimited := coalesce((v_status->>'unlimited')::boolean, false);
  v_used := coalesce((v_status->>'pages_used')::integer, 0);
  v_limit := nullif((v_status->>'daily_limit'), '')::integer;

  if v_student is null then
    return v_status || jsonb_build_object('allowed', true);
  end if;

  if v_unlimited or v_limit is null then
    insert into public.student_ocr_usage(student_id, usage_date, pages_used)
    values (v_student, current_date, p_pages)
    on conflict (student_id, usage_date)
    do update set pages_used = public.student_ocr_usage.pages_used + p_pages;

    return public.get_ocr_quota_status() || jsonb_build_object('allowed', true);
  end if;

  if p_pages > v_limit then
    v_allowed := false;
  else
    insert into public.student_ocr_usage(student_id, usage_date, pages_used)
    values (v_student, current_date, p_pages)
    on conflict (student_id, usage_date)
    do update set pages_used = public.student_ocr_usage.pages_used + p_pages
      where public.student_ocr_usage.pages_used + p_pages <= v_limit
    returning pages_used into v_used;
    v_allowed := found;
  end if;

  return public.get_ocr_quota_status() || jsonb_build_object('allowed', v_allowed);
end;
$$;

revoke all on function public.get_ocr_quota_status() from public, anon;
revoke all on function public.consume_ocr_quota(integer) from public, anon;
grant execute on function public.get_ocr_quota_status() to authenticated;
grant execute on function public.consume_ocr_quota(integer) to authenticated;

notify pgrst, 'reload schema';

