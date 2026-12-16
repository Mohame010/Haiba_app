create table if not exists public.developer_contact_links (
  platform text primary key
    check (platform in ('facebook', 'instagram', 'tiktok', 'whatsapp')),
  url text not null default '',
  is_active boolean not null default true,
  sort_order integer not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.developer_contact_links enable row level security;

drop policy if exists developer_contact_links_public_read
  on public.developer_contact_links;
create policy developer_contact_links_public_read
  on public.developer_contact_links
  for select to anon, authenticated
  using (is_active);

grant select on public.developer_contact_links to anon, authenticated;

insert into public.developer_contact_links (platform, url, sort_order)
values
  ('facebook', '', 1),
  ('instagram', '', 2),
  ('tiktok', '', 3),
  ('whatsapp', '', 4)
on conflict (platform) do nothing;

comment on table public.developer_contact_links is
  'Public contact destinations shown in the student profile. Set url to activate a platform link.';

-- Add or change links later from the Supabase SQL editor:
-- update public.developer_contact_links
-- set url = 'https://www.facebook.com/your-page', updated_at = now()
-- where platform = 'facebook';
--
-- WhatsApp accepts either a full URL or an international phone number:
-- update public.developer_contact_links
-- set url = '201000000000', updated_at = now()
-- where platform = 'whatsapp';

notify pgrst, 'reload schema';
