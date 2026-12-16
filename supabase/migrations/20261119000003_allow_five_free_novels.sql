-- The previous rule allowed only one free novel because it uniquely indexed
-- the boolean is_free value. Replace it with a maximum of five free novels.
drop index if exists public.novels_single_free_title_idx;

create or replace function public.enforce_max_five_free_novels()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  free_novel_count integer;
begin
  if new.is_free then
    perform pg_advisory_xact_lock(hashtext('public.novels.max_five_free'));

    select count(*)
      into free_novel_count
      from public.novels n
     where n.is_free
       and n.id <> new.id;

    if free_novel_count >= 5 then
      raise exception 'لا يمكن إضافة أكثر من 5 روايات مجانية';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists novels_max_five_free_trigger on public.novels;
create trigger novels_max_five_free_trigger
before insert or update of is_free on public.novels
for each row execute function public.enforce_max_five_free_novels();
