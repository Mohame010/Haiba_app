insert into storage.buckets (id, name, public)
values ('novel-ambience', 'novel-ambience', false)
on conflict (id) do update set public = false;

drop policy if exists "authenticated students can read novel ambience"
  on storage.objects;
create policy "authenticated students can read novel ambience"
  on storage.objects for select
  to authenticated
  using (bucket_id = 'novel-ambience');
