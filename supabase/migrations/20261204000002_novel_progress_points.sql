create table if not exists public.student_novel_progress_rewards (
  student_id uuid not null references auth.users(id) on delete cascade,
  event_type text not null check (event_type in ('listening', 'chapter_quiz')),
  reference text not null,
  points integer not null check (points > 0),
  created_at timestamptz not null default now(),
  primary key (student_id, event_type, reference)
);

alter table public.student_novel_progress_rewards enable row level security;

drop policy if exists student_novel_progress_rewards_read_own
  on public.student_novel_progress_rewards;
create policy student_novel_progress_rewards_read_own
  on public.student_novel_progress_rewards
  for select to authenticated
  using (student_id = auth.uid());

revoke all on public.student_novel_progress_rewards from public, anon, authenticated;
grant select on public.student_novel_progress_rewards to authenticated;

create or replace function public.award_novel_progress_points(
  p_event_type text,
  p_reference text,
  p_answers jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_student_id uuid := auth.uid();
  v_points integer;
  v_awarded integer;
  v_reference_seconds integer;
  v_chapter_id uuid;
  v_question_count integer;
  v_correct_count integer;
  v_current_points integer;
begin
  if v_student_id is null then
    raise exception 'authentication_required' using errcode = 'P0001';
  end if;

  if p_event_type = 'listening' then
    if p_reference !~ '^[0-9]+$' then
      raise exception 'invalid_listening_milestone' using errcode = 'P0001';
    end if;
    v_reference_seconds := p_reference::integer;
    if not (
      v_reference_seconds in (60, 180, 300)
      or (
        v_reference_seconds >= 600
        and v_reference_seconds < 3600
        and v_reference_seconds % 300 = 0
      )
      or (
        v_reference_seconds >= 3600
        and v_reference_seconds < 86400
        and (v_reference_seconds - 3600) % 1800 = 0
      )
      or (
        v_reference_seconds >= 86400
        and v_reference_seconds % 86400 = 0
      )
    ) then
      raise exception 'invalid_listening_milestone' using errcode = 'P0001';
    end if;
    v_points := 1;
  elsif p_event_type = 'chapter_quiz' then
    v_chapter_id := p_reference::uuid;
    if jsonb_typeof(p_answers) is distinct from 'object' then
      raise exception 'invalid_chapter_quiz_answers' using errcode = 'P0001';
    end if;
    if not exists (
      select 1
      from public.novel_chapters c
      join public.novels n on n.id = c.novel_id
      where c.id = v_chapter_id and n.is_published
    ) then
      raise exception 'novel_chapter_not_available' using errcode = 'P0001';
    end if;

    select
      count(*)::integer,
      count(*) filter (
        where p_answers ->> q.id::text = q.correct_index::text
      )::integer
    into v_question_count, v_correct_count
    from public.novel_chapter_questions q
    where q.chapter_id = v_chapter_id;

    if v_question_count = 0
       or jsonb_object_length(p_answers) <> v_question_count
       or v_correct_count <> v_question_count then
      raise exception 'chapter_quiz_not_perfect' using errcode = 'P0001';
    end if;
    v_points := 5;
  else
    raise exception 'invalid_novel_progress_event' using errcode = 'P0001';
  end if;

  insert into public.student_novel_progress_rewards (
    student_id, event_type, reference, points
  )
  values (v_student_id, p_event_type, p_reference, v_points)
  on conflict (student_id, event_type, reference) do nothing;
  get diagnostics v_awarded = row_count;

  if v_awarded = 1 then
    update public.students s
    set points = (
      select coalesce(sum(es.score), 0)::integer
      from public.exam_submissions es
      where es.student_id = v_student_id
    ) + (
      select coalesce(sum(r.points), 0)::integer
      from public.student_novel_progress_rewards r
      where r.student_id = v_student_id
    ),
    updated_at = now()
    where s.id = v_student_id;
  end if;

  select coalesce(s.points, 0)::integer
  into v_current_points
  from public.students s
  where s.id = v_student_id;

  return jsonb_build_object(
    'awarded', v_awarded = 1,
    'points_awarded', case when v_awarded = 1 then v_points else 0 end,
    'total_points', coalesce(v_current_points, 0)
  );
end;
$$;

revoke all on function public.award_novel_progress_points(text, text, jsonb)
  from public, anon;
grant execute on function public.award_novel_progress_points(text, text, jsonb)
  to authenticated;

notify pgrst, 'reload schema';
