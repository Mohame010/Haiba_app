-- Reopening an unfinished lecture must resume the current viewing session
-- instead of consuming another allowed view.

alter table public.student_lecture_access
  add column if not exists last_view_started_at timestamptz;

-- Repair access rows affected by the old behavior using the latest known
-- playback activity. This does not decrease views_used or grant new access.
update public.student_lecture_access a
set last_view_started_at = activity.updated_at
from public.student_learning_activity activity
where activity.student_id = a.student_id
  and activity.lecture_id = a.lecture_id
  and activity.position_seconds > 0
  and activity.duration_seconds > 0
  and activity.position_seconds < activity.duration_seconds - 2
  and (
    a.last_view_started_at is null
    or a.last_view_started_at < activity.updated_at
  );

-- Give access rows exhausted by the previous repeated-open bug one repair
-- session. The counter is not reset; this only lets the student resume and
-- establish unfinished progress under the corrected logic.
update public.student_lecture_access
set last_view_started_at = now()
where is_unlocked
  and view_limit is not null
  and views_used >= view_limit
  and last_view_started_at is null
  and (expires_at is null or expires_at > now());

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

  -- Resuming the same session never consumes an additional view, including
  -- when the old bug already pushed views_used up to the configured limit.
  if v_same_session then
    v_remaining := case
      when v_access.view_limit is null then null
      else greatest(v_access.view_limit - v_access.views_used, 0)
    end;
    return jsonb_build_object(
      'allowed', true,
      'resumed', true,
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
    'allowed', true,
    'resumed', false,
    'expires_at', v_access.expires_at,
    'remaining_views', v_remaining
  );
end;
$$;

revoke all on function public.consume_lecture_access(uuid) from public;
grant execute on function public.consume_lecture_access(uuid) to authenticated;

notify pgrst, 'reload schema';
