-- Prefer the novel-specific contextual meaning over generic machine translation.
do $$
declare
  v_novel_id uuid;
begin
  select id
  into v_novel_id
  from public.novels
  where title = 'The Bridge Between Us'
  order by created_at
  limit 1;

  if v_novel_id is null then
    return;
  end if;

  insert into public.novel_words
    (novel_id, word, arabic_meaning, context_meaning, transcription)
  values
    (v_novel_id, 'ill', 'مريض', 'يعاني من مرض أو اعتلال صحي', '/ɪl/')
  on conflict (novel_id, word) do update set
    arabic_meaning = excluded.arabic_meaning,
    context_meaning = excluded.context_meaning,
    transcription = excluded.transcription;

  update public.novels
  set word_dictionary = coalesce(word_dictionary, '{}'::jsonb) ||
    jsonb_build_object(
      'ill',
      jsonb_build_object(
        'word', 'ill',
        'arabic_meaning', 'مريض',
        'context_meaning', 'يعاني من مرض أو اعتلال صحي',
        'transcription', '/ɪl/'
      )
    )
  where id = v_novel_id;
end $$;
