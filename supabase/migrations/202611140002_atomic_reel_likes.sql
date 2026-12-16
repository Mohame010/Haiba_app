-- Keep one compact identity row per user/reel and the fast aggregate count on
-- reels. All writes go through one atomic RPC, so duplicate taps cannot drift
-- the counter and clients cannot modify another user's like.

drop trigger if exists reel_likes_count_trigger on public.reel_likes;

create or replace function public.set_reel_like(
  p_reel_id uuid,
  p_liked boolean
)
returns table (likes_count integer, is_liked boolean)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_changed integer := 0;
begin
  if v_user_id is null then
    raise exception 'authentication_required' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.reels r
    where r.id = p_reel_id and r.is_published = true
  ) then
    raise exception 'reel_not_found' using errcode = 'P0002';
  end if;

  if p_liked then
    insert into public.reel_likes (reel_id, user_id)
    values (p_reel_id, v_user_id)
    on conflict (reel_id, user_id) do nothing;
    get diagnostics v_changed = row_count;

    if v_changed = 1 then
      update public.reels r
         set likes_count = r.likes_count + 1,
             updated_at = now()
       where r.id = p_reel_id;
    end if;
  else
    delete from public.reel_likes rl
     where rl.reel_id = p_reel_id
       and rl.user_id = v_user_id;
    get diagnostics v_changed = row_count;

    if v_changed = 1 then
      update public.reels r
         set likes_count = greatest(r.likes_count - 1, 0),
             updated_at = now()
       where r.id = p_reel_id;
    end if;
  end if;

  return query
  select r.likes_count,
         exists (
           select 1 from public.reel_likes rl
           where rl.reel_id = p_reel_id
             and rl.user_id = v_user_id
         )
    from public.reels r
   where r.id = p_reel_id;
end;
$$;

-- Reconcile any historic drift once before RPC-only writes begin.
update public.reels r
   set likes_count = (
     select count(*)::integer
       from public.reel_likes rl
      where rl.reel_id = r.id
   );

revoke insert, update, delete on public.reel_likes from authenticated;
revoke all on function public.set_reel_like(uuid, boolean) from public;
grant execute on function public.set_reel_like(uuid, boolean) to authenticated;
