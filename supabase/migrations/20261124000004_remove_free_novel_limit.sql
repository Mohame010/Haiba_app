-- The old five-free-novels trigger also counted poetry rows because poetry
-- shares the novels content table. Library content is now managed by the
-- subscription catalogue, so there is no arbitrary free-content limit.
drop trigger if exists novels_max_five_free_trigger on public.novels;
drop function if exists public.enforce_max_five_free_novels();
notify pgrst, 'reload schema';
