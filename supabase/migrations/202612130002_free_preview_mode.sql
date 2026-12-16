-- Toggle this row in app_settings to make the library and metered services
-- free for every signed-in student. Default is off.
insert into public.app_settings (key, value)
values ('free_preview_enabled', '{"enabled": false}'::jsonb)
on conflict (key) do nothing;

create or replace function public.is_free_preview_enabled()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select value->>'enabled' = 'true'
                   from public.app_settings
                   where key = 'free_preview_enabled'), false);
$$;
revoke all on function public.is_free_preview_enabled() from public;
grant execute on function public.is_free_preview_enabled() to authenticated, anon;

-- Add a single early return to the three existing status RPCs. Their normal
-- subscription and quota behavior remains intact when preview is disabled.
do $$
declare
  v_name text;
  v_definition text;
  v_preview_return text;
begin
  foreach v_name in array array[
    'get_library_subscription_status',
    'get_ai_daily_quota_status',
    'get_ocr_quota_status'
  ] loop
    select pg_catalog.pg_get_functiondef(p.oid) into v_definition
    from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = v_name and p.pronargs = 0;
    if v_definition is null or
       v_definition !~* '[[:space:]]begin[[:space:]]' then
      raise exception 'unexpected quota function: %', v_name;
    end if;

    if v_name = 'get_library_subscription_status' then
      v_preview_return := $insert$
        if public.is_free_preview_enabled() then
          return jsonb_build_object(
            'has_subscription', true, 'seconds_used', 0,
            'plan', jsonb_build_object(
              'name', 'النسخة التجريبية المجانية',
              'listening_limit_seconds', null,
              'listening_period', 'unlimited',
              'open_novels_limit', null,
              'open_all_novels', true,
              'open_poetry', true,
              'open_podcasts', true,
              'podcast_background_playback', true,
              'expires_at', null));
        end if;
      $insert$;
    elsif v_name = 'get_ai_daily_quota_status' then
      v_preview_return := $insert$
        if public.is_free_preview_enabled() then
          return jsonb_build_object(
            'has_subscription', true, 'used', 0,
            'daily_limit', null, 'remaining', null, 'unlimited', true);
        end if;
      $insert$;
    else
      v_preview_return := $insert$
        if public.is_free_preview_enabled() then
          return jsonb_build_object(
            'has_subscription', true, 'pages_used', 0,
            'daily_limit', null, 'remaining', null, 'unlimited', true);
        end if;
      $insert$;
    end if;
    v_definition := pg_catalog.regexp_replace(
      v_definition, '([[:space:]]begin[[:space:]])',
      '\1' || v_preview_return, 'i');
    execute v_definition;
  end loop;
end $$;

-- The reader must be able to fetch premium novel text as well as pass the
-- client paywall. Keep the published-content requirement in place.
drop policy if exists novel_chapters_read_free_or_subscribed on public.novel_chapters;
create policy novel_chapters_read_free_or_subscribed on public.novel_chapters
  for select using (exists (
    select 1 from public.novels n where n.id = novel_id and n.is_published
      and (n.is_free or public.is_free_preview_enabled() or exists (
        select 1 from public.student_novel_subscriptions s
        where s.student_id = auth.uid() and s.starts_at <= now()
          and s.expires_at > now()))));

drop policy if exists novel_words_read_free_or_subscribed on public.novel_words;
create policy novel_words_read_free_or_subscribed on public.novel_words
  for select using (exists (
    select 1 from public.novels n where n.id = novel_id and n.is_published
      and (n.is_free or public.is_free_preview_enabled() or exists (
        select 1 from public.student_novel_subscriptions s
        where s.student_id = auth.uid() and s.starts_at <= now()
          and s.expires_at > now()))));

notify pgrst, 'reload schema';
