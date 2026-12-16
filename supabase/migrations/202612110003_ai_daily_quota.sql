alter table public.novel_subscription_plans
  add column if not exists ai_daily_limit integer;

create table if not exists public.student_ai_daily_usage (
  student_id uuid not null references auth.users(id) on delete cascade,
  usage_date date not null default current_date,
  requests_used integer not null default 0 check (requests_used >= 0),
  primary key (student_id, usage_date)
);

alter table public.student_ai_daily_usage enable row level security;
drop policy if exists student_ai_daily_usage_read_own on public.student_ai_daily_usage;
create policy student_ai_daily_usage_read_own on public.student_ai_daily_usage
  for select using (auth.uid() = student_id);

create or replace function public.get_ai_daily_quota_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid();
  v_sub public.student_novel_subscriptions%rowtype;
  v_plan public.novel_subscription_plans%rowtype;
  v_used integer := 0;
  v_limit integer := 5;
begin
  if v_student is null then
    return jsonb_build_object('has_subscription',false,'used',0,'daily_limit',v_limit,'remaining',v_limit,'unlimited',false);
  end if;
  select coalesce(requests_used,0) into v_used from public.student_ai_daily_usage
    where student_id=v_student and usage_date=current_date;
  select * into v_sub from public.student_novel_subscriptions
    where student_id=v_student and expires_at>now() order by expires_at desc limit 1;
  if found then
    select * into v_plan from public.novel_subscription_plans where id=v_sub.plan_id;
    v_limit := v_plan.ai_daily_limit;
    if v_limit is null then
      return jsonb_build_object('has_subscription',true,'used',coalesce(v_used,0),'daily_limit',null,'remaining',null,'unlimited',true);
    end if;
    return jsonb_build_object('has_subscription',true,'used',coalesce(v_used,0),'daily_limit',v_limit,
      'remaining',greatest(0,v_limit-coalesce(v_used,0)),'unlimited',false);
  end if;
  return jsonb_build_object('has_subscription',false,'used',coalesce(v_used,0),'daily_limit',v_limit,
    'remaining',greatest(0,v_limit-coalesce(v_used,0)),'unlimited',false);
end; $$;

create or replace function public.consume_ai_daily_quota(p_requests integer default 1)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid();
  v_status jsonb;
  v_unlimited boolean;
  v_limit integer;
  v_used integer;
  v_allowed boolean := false;
begin
  if p_requests is null or p_requests < 1 or p_requests > 20 then
    raise exception 'invalid_ai_request_increment';
  end if;
  if v_student is null then raise exception 'authentication_required'; end if;
  v_status := public.get_ai_daily_quota_status();
  v_unlimited := coalesce((v_status->>'unlimited')::boolean,false);
  v_limit := nullif(v_status->>'daily_limit','')::integer;
  v_used := coalesce((v_status->>'used')::integer,0);
  if v_unlimited or v_limit is null then
    v_allowed := true;
  else
    v_allowed := v_used+p_requests<=v_limit;
  end if;
  if v_allowed then
    insert into public.student_ai_daily_usage(student_id,usage_date,requests_used)
      values(v_student,current_date,p_requests)
      on conflict(student_id,usage_date) do update
      set requests_used=public.student_ai_daily_usage.requests_used+p_requests;
  end if;
  return public.get_ai_daily_quota_status() || jsonb_build_object('allowed',v_allowed);
end; $$;

revoke all on function public.get_ai_daily_quota_status() from public, anon;
revoke all on function public.consume_ai_daily_quota(integer) from public, anon;
grant execute on function public.get_ai_daily_quota_status() to authenticated;
grant execute on function public.consume_ai_daily_quota(integer) to authenticated;
notify pgrst, 'reload schema';
