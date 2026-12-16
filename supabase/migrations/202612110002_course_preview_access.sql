alter table public.courses
  add column if not exists free_preview_count integer not null default 0
  check (free_preview_count >= 0);

-- A preview is determined by the course's ordered lecture list, not by the
-- lecture's own price. This also covers lectures linked through course_lectures.
create or replace function public.course_lecture_is_free(p_lecture_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with memberships as (
    select cl.course_id, cl.lecture_id,
      row_number() over (
        partition by cl.course_id order by cl.sort_order, cl.lecture_id
      ) as lecture_position
    from public.course_lectures cl
    join public.lectures l on l.id = cl.lecture_id and l.is_published
  )
  select coalesce(bool_or(
    c.is_published and (c.price <= 0 or
      (c.price > 0 and memberships.lecture_position <= c.free_preview_count))
  ), false)
  from memberships
  join public.courses c on c.id = memberships.course_id
  where memberships.lecture_id = p_lecture_id;
$$;

revoke all on function public.course_lecture_is_free(uuid) from public, anon;
grant execute on function public.course_lecture_is_free(uuid) to authenticated;

-- Keep the existing view/session behavior, while admitting whole free courses
-- and their configured preview lectures before checking paid access rows.
create or replace function public.consume_lecture_access(p_lecture_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_access public.student_lecture_access%rowtype;
  v_has_unfinished_progress boolean := false;
  v_same_session boolean := false;
  v_remaining integer;
begin
  if auth.uid() is null then
    return jsonb_build_object('allowed', false, 'reason', 'authentication_required');
  end if;

  if public.course_lecture_is_free(p_lecture_id) then
    return jsonb_build_object('allowed', true, 'free', true);
  end if;

  if exists (
    select 1 from public.course_enrollments e
    join public.course_lectures cl on cl.course_id = e.course_id
    join public.courses c on c.id = e.course_id and c.is_published
    where cl.lecture_id = p_lecture_id
      and e.student_id = auth.uid()
      and e.status = 'active'
  ) then
    return jsonb_build_object('allowed', true, 'course_enrollment', true);
  end if;

  select * into v_access
  from public.student_lecture_access
  where student_id = auth.uid()
    and lecture_id = p_lecture_id
    and is_unlocked
  for update;

  if not found then
    return jsonb_build_object('allowed', false, 'reason', 'not_unlocked');
  end if;
  if v_access.expires_at is not null and v_access.expires_at <= now() then
    return jsonb_build_object('allowed', false, 'reason', 'expired');
  end if;

  select exists (
    select 1
    from public.student_learning_activity activity
    where activity.student_id = auth.uid()
      and activity.lecture_id = p_lecture_id
      and activity.position_seconds > 0
      and activity.duration_seconds > 0
      and activity.position_seconds < activity.duration_seconds - 2
  ) into v_has_unfinished_progress;

  v_same_session := v_has_unfinished_progress or (
    v_access.last_view_started_at is not null
    and v_access.last_view_started_at > now() - interval '6 hours'
  );

  if v_same_session then
    v_remaining := case
      when v_access.view_limit is null then null
      else greatest(v_access.view_limit - v_access.views_used, 0)
    end;
    return jsonb_build_object(
      'allowed', true, 'resumed', true,
      'expires_at', v_access.expires_at,
      'remaining_views', v_remaining
    );
  end if;

  if v_access.view_limit is not null
     and v_access.views_used >= v_access.view_limit then
    return jsonb_build_object('allowed', false, 'reason', 'view_limit_reached');
  end if;

  update public.student_lecture_access
  set views_used = case
        when view_limit is null then views_used
        else views_used + 1
      end,
      last_view_started_at = now()
  where id = v_access.id;

  v_remaining := case
    when v_access.view_limit is null then null
    else greatest(v_access.view_limit - v_access.views_used - 1, 0)
  end;
  return jsonb_build_object(
    'allowed', true, 'resumed', false,
    'expires_at', v_access.expires_at,
    'remaining_views', v_remaining
  );
end;
$$;

revoke all on function public.consume_lecture_access(uuid) from public;
grant execute on function public.consume_lecture_access(uuid) to authenticated;

-- Keep file URLs for locked lectures out of the student content query.
-- The separate teacher policy continues to allow the course owner to edit.
create or replace function public.can_read_lecture_contents(p_lecture_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null and exists (
    select 1 from public.lectures l
    where l.id = p_lecture_id and l.is_published
      and (
        public.course_lecture_is_free(l.id)
        or exists (
          select 1 from public.course_lectures cl
          join public.course_enrollments e on e.course_id = cl.course_id
          join public.courses c on c.id = cl.course_id and c.is_published
          where cl.lecture_id = l.id
            and e.student_id = auth.uid() and e.status = 'active'
        )
        or exists (
          select 1 from public.student_lecture_access a
          where a.lecture_id = l.id and a.student_id = auth.uid()
            and a.is_unlocked
            and (a.expires_at is null or a.expires_at > now())
        )
        or exists (
          select 1 from public.students s
          where s.id = auth.uid()
            and coalesce(to_jsonb(s)->'related_lectures', '[]'::jsonb)
              ? p_lecture_id::text
        )
        or (
          l.course_id is null
          and not exists (
            select 1 from public.course_lectures cl where cl.lecture_id = l.id
          )
          and coalesce(l.online_price, l.price, 0) <= 0
        )
      )
  );
$$;

revoke all on function public.can_read_lecture_contents(uuid) from public, anon;
grant execute on function public.can_read_lecture_contents(uuid) to authenticated;

drop policy if exists q360_lecture_contents_read on public.lecture_contents;
create policy q360_lecture_contents_read on public.lecture_contents
  for select to authenticated
  using (public.can_read_lecture_contents(lecture_id));

notify pgrst, 'reload schema';
