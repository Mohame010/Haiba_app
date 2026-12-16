-- Repair projects that applied the quota RPCs without the earlier table
-- migrations. This is safe when the original migrations already ran.
alter table public.novel_subscription_plans
  add column if not exists ai_daily_limit integer,
  add column if not exists ocr_daily_limit integer;

create table if not exists public.student_ai_daily_usage (
  student_id uuid not null references auth.users(id) on delete cascade,
  usage_date date not null default current_date,
  requests_used integer not null default 0 check (requests_used >= 0),
  primary key (student_id, usage_date)
);

create table if not exists public.student_ocr_usage (
  student_id uuid not null references auth.users(id) on delete cascade,
  usage_date date not null default current_date,
  pages_used integer not null default 0 check (pages_used >= 0),
  primary key (student_id, usage_date)
);

alter table public.student_ai_daily_usage enable row level security;
alter table public.student_ocr_usage enable row level security;

drop policy if exists student_ai_daily_usage_read_own
  on public.student_ai_daily_usage;
create policy student_ai_daily_usage_read_own
  on public.student_ai_daily_usage
  for select to authenticated using (student_id = auth.uid());

drop policy if exists student_ocr_usage_read_own
  on public.student_ocr_usage;
create policy student_ocr_usage_read_own
  on public.student_ocr_usage
  for select to authenticated using (student_id = auth.uid());

revoke all on public.student_ai_daily_usage, public.student_ocr_usage
  from public, anon, authenticated;
notify pgrst, 'reload schema';
