create table if not exists public.home_interstitial_ads (
  id uuid primary key default gen_random_uuid(),
  title text not null default '',
  image_url text not null,
  action_route text,
  action_extra text,
  sort_order integer not null default 0,
  display_days smallint[] not null default '{}',
  starts_at timestamptz,
  ends_at timestamptz,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint home_interstitial_ads_days_check check (
    display_days <@ array[1, 2, 3, 4, 5, 6, 7]::smallint[]
  )
);

create index if not exists home_interstitial_ads_active_order_idx
  on public.home_interstitial_ads (is_active, sort_order, created_at desc);

alter table public.home_interstitial_ads enable row level security;

drop policy if exists home_interstitial_ads_read_authenticated
  on public.home_interstitial_ads;
create policy home_interstitial_ads_read_authenticated
  on public.home_interstitial_ads for select
  to authenticated
  using (
    is_active
    and (starts_at is null or starts_at <= now())
    and (ends_at is null or ends_at >= now())
  );

grant select on public.home_interstitial_ads to authenticated;
