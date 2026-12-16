-- Daily AI requests and OCR pages are shared across every entry point.
-- The values can be changed per plan in novel_subscription_plans.
alter table public.novel_subscription_plans
  add constraint novel_subscription_plans_ai_daily_limit_nonnegative
  check (ai_daily_limit is null or ai_daily_limit >= 0);
alter table public.novel_subscription_plans
  add constraint novel_subscription_plans_ocr_daily_limit_nonnegative
  check (ocr_daily_limit is null or ocr_daily_limit >= 0);

update public.novel_subscription_plans set ai_daily_limit = 30,
  ocr_daily_limit = 300
where id = '00000000-0000-4000-8000-000000000070';
update public.novel_subscription_plans set name = 'باقة 3 شهور', ai_daily_limit = 90,
  ocr_daily_limit = 900
where id = '00000000-0000-4000-8000-000000000130';
update public.novel_subscription_plans set ai_daily_limit = 180,
  ocr_daily_limit = 1800
where id = '00000000-0000-4000-8000-000000000350';
update public.novel_subscription_plans set ai_daily_limit = 365,
  ocr_daily_limit = 3650
where id = '00000000-0000-4000-8000-000000000600';

drop policy if exists novel_chapters_read_free_or_subscribed on public.novel_chapters;
create policy novel_chapters_read_free_or_subscribed on public.novel_chapters
  for select using (exists (
    select 1 from public.novels n where n.id = novel_id and n.is_published
      and (n.is_free or exists (
        select 1 from public.student_novel_subscriptions s
        where s.student_id = auth.uid() and s.starts_at <= now()
          and s.expires_at > now()))));

drop policy if exists novel_words_read_free_or_subscribed on public.novel_words;
create policy novel_words_read_free_or_subscribed on public.novel_words
  for select using (exists (
    select 1 from public.novels n where n.id = novel_id and n.is_published
      and (n.is_free or exists (
        select 1 from public.student_novel_subscriptions s
        where s.student_id = auth.uid() and s.starts_at <= now()
          and s.expires_at > now()))));

create or replace function public.get_library_subscription_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid();
  v_sub public.student_novel_subscriptions%rowtype;
  v_plan public.novel_subscription_plans%rowtype;
  v_used integer := 0;
  v_start date := current_date - extract(isodow from current_date)::integer + 1;
begin
  if v_student is null then
    return jsonb_build_object('has_subscription', false, 'seconds_used', 0);
  end if;
  select * into v_sub from public.student_novel_subscriptions
    where student_id = v_student and starts_at <= now() and expires_at > now()
    order by expires_at desc limit 1;
  if found then
    select * into v_plan from public.novel_subscription_plans where id = v_sub.plan_id;
    if v_plan.listening_period = 'unlimited' or v_plan.listening_limit_seconds is null then
      v_used := 0;
    else
      if v_plan.listening_period <> 'week' then v_start := current_date; end if;
      select coalesce(sum(seconds_used), 0) into v_used
      from public.student_novel_listening_usage
      where student_id = v_student and usage_date between v_start and current_date;
    end if;
    return jsonb_build_object('has_subscription', true, 'seconds_used', v_used,
      'plan', jsonb_build_object('id', v_plan.id, 'name', v_plan.name,
        'listening_limit_seconds', v_plan.listening_limit_seconds,
        'listening_period', v_plan.listening_period,
        'open_novels_limit', v_plan.open_novels_limit,
        'open_all_novels', v_plan.open_all_novels,
        'open_poetry', v_plan.open_poetry,
        'open_podcasts', v_plan.open_podcasts,
        'podcast_background_playback', v_plan.podcast_background_playback,
        'expires_at', v_sub.expires_at));
  end if;
  select coalesce(sum(seconds_used), 0) into v_used
  from public.student_novel_listening_usage
  where student_id = v_student and usage_date between v_start and current_date;
  return jsonb_build_object('has_subscription', false, 'seconds_used', v_used);
end; $$;

create or replace function public.get_ai_daily_quota_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid();
  v_used integer := 0;
  v_limit integer := 5;
  v_sub public.student_novel_subscriptions%rowtype;
begin
  if v_student is null then
    return jsonb_build_object('has_subscription', false, 'used', 0,
      'daily_limit', v_limit, 'remaining', v_limit, 'unlimited', false);
  end if;
  select coalesce(requests_used, 0) into v_used from public.student_ai_daily_usage
    where student_id = v_student and usage_date = current_date;
  v_used := coalesce(v_used, 0);
  select * into v_sub from public.student_novel_subscriptions
    where student_id = v_student and starts_at <= now() and expires_at > now()
    order by expires_at desc limit 1;
  if found then
    select ai_daily_limit into v_limit from public.novel_subscription_plans
      where id = v_sub.plan_id;
    return jsonb_build_object('has_subscription', true, 'used', v_used,
      'daily_limit', v_limit,
      'remaining', case when v_limit is null then null else greatest(0, v_limit-v_used) end,
      'unlimited', v_limit is null);
  end if;
  return jsonb_build_object('has_subscription', false, 'used', v_used,
    'daily_limit', v_limit, 'remaining', greatest(0, v_limit-v_used),
    'unlimited', false);
end; $$;

create or replace function public.get_ocr_quota_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid();
  v_used integer := 0;
  v_limit integer := 10;
  v_sub public.student_novel_subscriptions%rowtype;
begin
  if v_student is null then
    return jsonb_build_object('has_subscription', false, 'pages_used', 0,
      'daily_limit', v_limit, 'remaining', v_limit, 'unlimited', false);
  end if;
  select coalesce(pages_used, 0) into v_used from public.student_ocr_usage
    where student_id = v_student and usage_date = current_date;
  v_used := coalesce(v_used, 0);
  select * into v_sub from public.student_novel_subscriptions
    where student_id = v_student and starts_at <= now() and expires_at > now()
    order by expires_at desc limit 1;
  if found then
    select ocr_daily_limit into v_limit from public.novel_subscription_plans
      where id = v_sub.plan_id;
    return jsonb_build_object('has_subscription', true, 'pages_used', v_used,
      'daily_limit', v_limit,
      'remaining', case when v_limit is null then null else greatest(0, v_limit-v_used) end,
      'unlimited', v_limit is null);
  end if;
  return jsonb_build_object('has_subscription', false, 'pages_used', v_used,
    'daily_limit', v_limit, 'remaining', greatest(0, v_limit-v_used),
    'unlimited', false);
end; $$;

create or replace function public.consume_ai_daily_quota(p_requests integer default 1)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid();
  v_status jsonb;
  v_limit integer;
  v_used integer;
  v_allowed boolean;
begin
  if v_student is null then raise exception 'authentication_required'; end if;
  if p_requests is null or p_requests < 1 or p_requests > 20 then
    raise exception 'invalid_ai_request_increment';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_student::text || ':ai', 0));
  v_status := public.get_ai_daily_quota_status();
  v_limit := (v_status->>'daily_limit')::integer;
  v_used := coalesce((v_status->>'used')::integer, 0);
  v_allowed := v_limit is null or v_used + p_requests <= v_limit;
  if v_allowed and v_limit is not null then
    insert into public.student_ai_daily_usage(student_id, usage_date, requests_used)
    values(v_student, current_date, p_requests)
    on conflict(student_id, usage_date) do update
      set requests_used = public.student_ai_daily_usage.requests_used + p_requests;
  end if;
  return public.get_ai_daily_quota_status() || jsonb_build_object('allowed', v_allowed);
end; $$;

create or replace function public.consume_ocr_quota(p_pages integer default 1)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid();
  v_status jsonb;
  v_limit integer;
  v_used integer;
  v_allowed boolean;
begin
  if v_student is null then raise exception 'authentication_required'; end if;
  if p_pages is null or p_pages < 1 or p_pages > 50 then
    raise exception 'invalid_ocr_page_increment';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_student::text || ':ocr', 0));
  v_status := public.get_ocr_quota_status();
  v_limit := (v_status->>'daily_limit')::integer;
  v_used := coalesce((v_status->>'pages_used')::integer, 0);
  v_allowed := v_limit is null or v_used + p_pages <= v_limit;
  if v_allowed and v_limit is not null then
    insert into public.student_ocr_usage(student_id, usage_date, pages_used)
    values(v_student, current_date, p_pages)
    on conflict(student_id, usage_date) do update
      set pages_used = public.student_ocr_usage.pages_used + p_pages;
  end if;
  return public.get_ocr_quota_status() || jsonb_build_object('allowed', v_allowed);
end; $$;

create or replace function public.consume_library_listening_seconds(p_seconds integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid();
  v_status jsonb;
  v_limit integer;
  v_used integer;
  v_allowed boolean;
begin
  if v_student is null then raise exception 'authentication_required'; end if;
  if p_seconds is null or p_seconds < 1 or p_seconds > 10 then
    raise exception 'invalid_listening_increment';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_student::text || ':listening', 0));
  v_status := public.get_library_subscription_status();
  if coalesce((v_status->>'has_subscription')::boolean, false) then
    v_limit := (v_status->'plan'->>'listening_limit_seconds')::integer;
    v_used := coalesce((v_status->>'seconds_used')::integer, 0);
    v_allowed := v_limit is null or v_used + p_seconds <= v_limit;
    if v_allowed and v_limit is not null then
      insert into public.student_novel_listening_usage(student_id, usage_date, seconds_used)
      values(v_student, current_date, p_seconds)
      on conflict(student_id, usage_date) do update
        set seconds_used = public.student_novel_listening_usage.seconds_used + p_seconds;
    end if;
    return public.get_library_subscription_status() || jsonb_build_object('allowed', v_allowed);
  end if;
  v_used := coalesce((v_status->>'seconds_used')::integer, 0);
  v_allowed := v_used + p_seconds <= 1800;
  if v_allowed then
    insert into public.student_novel_listening_usage(student_id, usage_date, seconds_used)
    values(v_student, current_date, p_seconds)
    on conflict(student_id, usage_date) do update
      set seconds_used = public.student_novel_listening_usage.seconds_used + p_seconds;
  end if;
  return public.get_library_subscription_status() || jsonb_build_object('allowed', v_allowed);
end; $$;

-- The old RPC bypasses the shared weekly counter and must no longer be callable.
revoke execute on function public.consume_novel_listening_seconds(integer)
  from authenticated, anon, public;

notify pgrst, 'reload schema';
