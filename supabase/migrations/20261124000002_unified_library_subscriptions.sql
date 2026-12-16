-- Unified subscription catalogue for novels, poetry and podcasts.
alter table public.novel_subscription_plans
  add column if not exists listening_limit_seconds integer,
  add column if not exists listening_period text not null default 'day',
  add column if not exists open_novels_limit integer,
  add column if not exists open_all_novels boolean not null default false,
  add column if not exists open_poetry boolean not null default true,
  add column if not exists open_podcasts boolean not null default true,
  add column if not exists is_discount boolean not null default false,
  add column if not exists old_price numeric(10,2),
  add column if not exists new_price numeric(10,2),
  add column if not exists description text;

alter table public.novel_subscription_plans
  drop constraint if exists novel_subscription_plans_listening_period_check;
alter table public.novel_subscription_plans
  add constraint novel_subscription_plans_listening_period_check
  check (listening_period in ('day','week','unlimited'));

update public.novel_subscription_plans
set listening_limit_seconds = null,
    listening_period = 'unlimited',
    open_all_novels = true,
    new_price = price
where listening_limit_seconds is null;

-- Sensible defaults that can be edited from Supabase at any time.
update public.novel_subscription_plans set
  name = coalesce(nullif(name,''),'شهري'), listening_limit_seconds = 7200,
  listening_period = 'week', open_novels_limit = 3, open_all_novels = false,
  description = 'ساعتان استماع أسبوعيًا مع فتح 3 روايات'
where id = '00000000-0000-4000-8000-000000000070';
update public.novel_subscription_plans set
  listening_limit_seconds = 21600, listening_period = 'week', open_novels_limit = null,
  open_all_novels = true, description = '6 ساعات استماع أسبوعيًا مع فتح جميع الروايات'
where id = '00000000-0000-4000-8000-000000000350';

create table if not exists public.library_subscription_settings (
  id boolean primary key default true check (id),
  banner_visible boolean not null default true,
  banner_title text not null default 'اشترك في مكتبة Q360',
  banner_message text not null default 'استمع وافتح محتوى الروايات والشعر والبودكاست من مكان واحد.',
  updated_at timestamptz not null default now()
);
insert into public.library_subscription_settings (id) values (true) on conflict (id) do nothing;
alter table public.library_subscription_settings enable row level security;
drop policy if exists library_subscription_settings_read on public.library_subscription_settings;
create policy library_subscription_settings_read on public.library_subscription_settings for select using (true);
grant select on public.library_subscription_settings to anon, authenticated;

create or replace function public.get_library_subscription_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid(); v_sub public.student_novel_subscriptions%rowtype;
  v_plan public.novel_subscription_plans%rowtype; v_used integer := 0;
  v_start date := current_date;
begin
  if v_student is null then return jsonb_build_object('has_subscription',false,'seconds_used',0); end if;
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
  return jsonb_build_object('has_subscription',true,'seconds_used',v_used,
    'plan',jsonb_build_object('id',v_plan.id,'name',v_plan.name,'listening_limit_seconds',v_plan.listening_limit_seconds,
      'listening_period',v_plan.listening_period,'open_novels_limit',v_plan.open_novels_limit,
      'open_all_novels',v_plan.open_all_novels,'open_poetry',v_plan.open_poetry,'open_podcasts',v_plan.open_podcasts,
      'expires_at',v_sub.expires_at));
end; $$;

create or replace function public.consume_library_listening_seconds(p_seconds integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_status jsonb; v_limit integer; v_used integer; v_allowed boolean;
begin
  if p_seconds is null or p_seconds<1 or p_seconds>10 then raise exception 'invalid_listening_increment'; end if;
  v_status := public.get_library_subscription_status();
  if coalesce((v_status->>'has_subscription')::boolean,false) then
    v_limit := nullif((v_status->'plan'->>'listening_limit_seconds'),'')::integer;
    v_used := coalesce((v_status->>'seconds_used')::integer,0);
    if v_limit is null then return v_status || jsonb_build_object('allowed',true); end if;
    v_allowed := v_used + p_seconds <= v_limit;
    if v_allowed then
      insert into public.student_novel_listening_usage(student_id,usage_date,seconds_used) values(auth.uid(),current_date,p_seconds)
      on conflict(student_id,usage_date) do update set seconds_used=public.student_novel_listening_usage.seconds_used+p_seconds;
    end if;
    return public.get_library_subscription_status() || jsonb_build_object('allowed',v_allowed);
  end if;
  return public.consume_novel_listening_seconds(p_seconds);
end; $$;
revoke all on function public.get_library_subscription_status() from public, anon;
revoke all on function public.consume_library_listening_seconds(integer) from public, anon;
grant execute on function public.get_library_subscription_status() to authenticated;
grant execute on function public.consume_library_listening_seconds(integer) to authenticated;
notify pgrst, 'reload schema';
