alter table public.novel_subscription_plans
  add column if not exists podcast_background_playback boolean not null default false;

alter table public.student_novel_subscriptions
  add column if not exists podcast_background_playback boolean not null default false;

update public.student_novel_subscriptions as subscription
set podcast_background_playback = plan.podcast_background_playback
from public.novel_subscription_plans as plan
where subscription.plan_id = plan.id;

create or replace function public.get_library_subscription_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid(); v_sub public.student_novel_subscriptions%rowtype;
  v_plan public.novel_subscription_plans%rowtype; v_used integer := 0;
  v_start date := current_date;
begin
  if v_student is null then
    return jsonb_build_object('has_subscription',false,'seconds_used',0);
  end if;
  select * into v_sub from public.student_novel_subscriptions
   where student_id=v_student and expires_at>now() order by expires_at desc limit 1;
  if not found then
    select coalesce(seconds_used,0) into v_used from public.student_novel_listening_usage
      where student_id=v_student and usage_date=current_date;
    return jsonb_build_object('has_subscription',false,'seconds_used',coalesce(v_used,0));
  end if;
  select * into v_plan from public.novel_subscription_plans where id=v_sub.plan_id;
  if v_plan.listening_period='week' then v_start := current_date - extract(isodow from current_date)::integer + 1; end if;
  if v_plan.listening_period='unlimited' or v_plan.listening_limit_seconds is null then v_used := 0;
  else select coalesce(sum(seconds_used),0) into v_used from public.student_novel_listening_usage
    where student_id=v_student and usage_date>=v_start and usage_date<=current_date; end if;
  return jsonb_build_object(
    'has_subscription',true,'seconds_used',v_used,
    'plan',jsonb_build_object('id',v_plan.id,'name',v_plan.name,
      'listening_limit_seconds',v_plan.listening_limit_seconds,
      'listening_period',v_plan.listening_period,'open_novels_limit',v_plan.open_novels_limit,
      'open_all_novels',v_plan.open_all_novels,'open_poetry',v_plan.open_poetry,
      'open_podcasts',v_plan.open_podcasts,
      'podcast_background_playback',v_plan.podcast_background_playback,
      'expires_at',v_sub.expires_at)
  );
end;
$$;
