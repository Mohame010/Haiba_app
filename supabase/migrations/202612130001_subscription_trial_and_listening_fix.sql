-- Listening usage is an accumulated daily total, not a single 10-second write.
alter table public.student_novel_listening_usage
  drop constraint if exists student_novel_listening_usage_seconds_used_check;
alter table public.student_novel_listening_usage
  add constraint student_novel_listening_usage_seconds_used_check
  check (seconds_used >= 0);

-- Trials use the same entitlement row as paid plans, so every quota RPC and
-- library access policy sees the same active subscription immediately.
alter table public.student_novel_subscriptions
  alter column payment_attempt_id drop not null;
alter table public.student_novel_subscriptions
  add column if not exists trial_code text;
alter table public.student_novel_subscriptions
  add constraint student_novel_subscription_source_check
  check ((payment_attempt_id is not null and trial_code is null) or
         (payment_attempt_id is null and trial_code is not null));
create unique index if not exists student_novel_one_trial_per_student
  on public.student_novel_subscriptions (student_id)
  where trial_code is not null;

-- A renewal keeps the previously paid time, while its new limits take effect
-- at once. Existing queued renewals are activated as well.
update public.student_novel_subscriptions
set starts_at = created_at
where payment_attempt_id is not null and starts_at > now();

create or replace function public.activate_paid_library_plan()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.payment_attempt_id is not null and new.starts_at > now() then
    new.starts_at := now();
  end if;
  return new;
end; $$;
drop trigger if exists activate_paid_library_plan on public.student_novel_subscriptions;
create trigger activate_paid_library_plan
before insert on public.student_novel_subscriptions
for each row execute function public.activate_paid_library_plan();

-- The most recently activated plan owns the current limits, including a
-- trial activated while an older paid plan is still active.
do $$
declare
  v_name text;
  v_definition text;
begin
  foreach v_name in array array[
    'get_library_subscription_status',
    'get_ai_daily_quota_status',
    'get_ocr_quota_status'
  ] loop
    select pg_catalog.pg_get_functiondef(p.oid) into v_definition
    from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = v_name
      and p.pronargs = 0;
    if v_definition is null then
      raise exception 'missing quota function: %', v_name;
    end if;
    if v_definition !~* 'order by expires_at desc[[:space:]]+limit 1' then
      raise exception 'unexpected quota function body: %', v_name;
    end if;
    v_definition := pg_catalog.regexp_replace(
      v_definition, 'order by expires_at desc[[:space:]]+limit 1',
      'order by starts_at desc, expires_at desc limit 1', 'gi');
    execute v_definition;
  end loop;
end $$;

insert into public.novel_subscription_plans
  (id, name, duration_days, price, currency, is_active, sort_order,
   listening_limit_seconds, listening_period, open_novels_limit,
   open_all_novels, open_poetry, open_podcasts, podcast_background_playback,
   ai_daily_limit, ocr_daily_limit)
values
  ('00000000-0000-4000-8000-000000000007', 'تجربة مجانية 7 أيام', 7, 1,
   'EGP', false, 999, null, 'unlimited', null, true, true, true, true, null, null)
on conflict (id) do update set
  listening_limit_seconds = null, listening_period = 'unlimited',
  open_novels_limit = null, open_all_novels = true, open_poetry = true,
  open_podcasts = true, podcast_background_playback = true,
  ai_daily_limit = null, ocr_daily_limit = null;

create or replace function public.redeem_library_trial(p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_student uuid := auth.uid();
  v_code text := upper(trim(coalesce(p_code, '')));
  v_expiry timestamptz;
begin
  if v_student is null then raise exception 'authentication_required'; end if;
  if v_code not in ('FREE7', 'Q360FREE', 'Q360-7DAYS', 'TRIAL7') then
    raise exception 'invalid_trial_code';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_student::text || ':trial', 0));
  if exists (select 1 from public.student_novel_subscriptions
             where student_id = v_student and trial_code is not null) then
    raise exception 'trial_already_redeemed';
  end if;
  v_expiry := now() + interval '7 days';
  insert into public.student_novel_subscriptions
    (student_id, plan_id, starts_at, expires_at, trial_code)
  values (v_student, '00000000-0000-4000-8000-000000000007',
          now(), v_expiry, v_code);
  return jsonb_build_object('success', true, 'expires_at', v_expiry);
end; $$;
revoke all on function public.redeem_library_trial(text) from public, anon;
grant execute on function public.redeem_library_trial(text) to authenticated;
notify pgrst, 'reload schema';
