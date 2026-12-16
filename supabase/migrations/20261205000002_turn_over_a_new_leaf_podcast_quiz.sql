insert into public.exams (
  id,
  teacher_id,
  title,
  description,
  chapter,
  stage,
  grade,
  duration_minutes,
  total_score,
  pass_score,
  questions_count,
  allow_resume,
  is_published,
  exam_type,
  max_attempts
)
values (
  'a23b179a-75f8-4d98-a417-f708cdd8b2ad',
  '11111111-1111-1111-1111-111111111111',
  'Turn Over a New Leaf',
  'اختبار فهم على حلقة The English We Speak عن التعبير Turn over a new leaf.',
  'The English We Speak',
  'عام',
  'كل الصفوف',
  10,
  8,
  5,
  8,
  true,
  true,
  'exam',
  1
)
on conflict (id) do update set
  title = excluded.title,
  description = excluded.description,
  chapter = excluded.chapter,
  duration_minutes = excluded.duration_minutes,
  total_score = excluded.total_score,
  pass_score = excluded.pass_score,
  questions_count = excluded.questions_count,
  is_published = true,
  max_attempts = 1;

insert into public.exam_questions (
  id,
  exam_id,
  question_number,
  question_type,
  answer_type,
  question_text,
  options,
  correct_answer,
  points,
  explanation
)
values
  (
    'b00179a9-75f8-4d98-a417-f708cdd8b2ad',
    'a23b179a-75f8-4d98-a417-f708cdd8b2ad',
    1,
    'mcq',
    'mcq',
    'What does "turn over a new leaf" mean?',
    '["To start a new habit or make a positive change", "To begin gardening", "To read a book again", "To travel somewhere new"]'::jsonb,
    'To start a new habit or make a positive change',
    1,
    'The expression means making a new start and leaving a negative habit behind.'
  ),
  (
    'b00279a9-75f8-4d98-a417-f708cdd8b2ad',
    'a23b179a-75f8-4d98-a417-f708cdd8b2ad',
    2,
    'mcq',
    'mcq',
    'What does "leaf" refer to in the expression?',
    '["A page of paper", "A tree in a garden", "A gym membership", "A phone screen"]'::jsonb,
    'A page of paper',
    1,
    'The leaf is compared to a sheet of paper: turning it over is like turning to a new page.'
  ),
  (
    'b00379a9-75f8-4d98-a417-f708cdd8b2ad',
    'a23b179a-75f8-4d98-a417-f708cdd8b2ad',
    3,
    'mcq',
    'mcq',
    'What change does Feifei plan to make?',
    '["Become more active and get fit", "Stop cooking", "Use her phone more", "Move to a new home"]'::jsonb,
    'Become more active and get fit',
    1,
    'Feifei says she wants to become more active, start going to the gym, and get fit.'
  ),
  (
    'b00479a9-75f8-4d98-a417-f708cdd8b2ad',
    'a23b179a-75f8-4d98-a417-f708cdd8b2ad',
    4,
    'mcq',
    'mcq',
    'What does Phil want to change about his eating?',
    '["Eat more healthily and reduce his portions", "Eat only at the gym", "Stop cooking completely", "Eat more quickly"]'::jsonb,
    'Eat more healthily and reduce his portions',
    1,
    'Phil mentions choosing healthier food and avoiding the huge portions he usually serves himself.'
  ),
  (
    'b00579a9-75f8-4d98-a417-f708cdd8b2ad',
    'a23b179a-75f8-4d98-a417-f708cdd8b2ad',
    5,
    'mcq',
    'mcq',
    'In the nail-biting example, what is the speaker trying to stop?',
    '["A negative habit", "A new job", "A school subject", "A cooking routine"]'::jsonb,
    'A negative habit',
    1,
    'The speaker wants to stop biting their nails, which is an example of leaving a negative habit behind.'
  ),
  (
    'b00679a9-75f8-4d98-a417-f708cdd8b2ad',
    'a23b179a-75f8-4d98-a417-f708cdd8b2ad',
    6,
    'mcq',
    'mcq',
    'How did the primary-school student behave after being told to turn over a new leaf?',
    '["They behaved well from then on", "They stopped attending school", "They became a teacher", "They started gardening"]'::jsonb,
    'They behaved well from then on',
    1,
    'The example says the student changed their behavior and was well-behaved afterward.'
  ),
  (
    'b00779a9-75f8-4d98-a417-f708cdd8b2ad',
    'a23b179a-75f8-4d98-a417-f708cdd8b2ad',
    7,
    'mcq',
    'mcq',
    'What does one speaker plan to do instead of relying on their phone?',
    '["Use their memory and try to remember things", "Buy a newer phone", "Delete every contact", "Stop learning new things"]'::jsonb,
    'Use their memory and try to remember things',
    1,
    'The speaker plans to use their brain and remember things they already know.'
  ),
  (
    'b00879a9-75f8-4d98-a417-f708cdd8b2ad',
    'a23b179a-75f8-4d98-a417-f708cdd8b2ad',
    8,
    'mcq',
    'mcq',
    'When can someone use "turn over a new leaf"?',
    '["Any time they want to leave something negative behind and change", "Only on New Year''s Day", "Only when starting a garden", "Only when changing jobs"]'::jsonb,
    'Any time they want to leave something negative behind and change',
    1,
    'The expression is not limited to New Year''s resolutions; it can describe a fresh start at any time.'
  )
on conflict (id) do update set
  exam_id = excluded.exam_id,
  question_number = excluded.question_number,
  question_type = excluded.question_type,
  answer_type = excluded.answer_type,
  question_text = excluded.question_text,
  options = excluded.options,
  correct_answer = excluded.correct_answer,
  points = excluded.points,
  explanation = excluded.explanation;

update public.podcasts as podcast
set exams = (
  select coalesce(jsonb_agg(existing.value), '[]'::jsonb) ||
    jsonb_build_array(jsonb_build_object(
      'id', 'a23b179a-75f8-4d98-a417-f708cdd8b2ad',
      'title', 'Turn Over a New Leaf',
      'description', 'اختبار فهم على حلقة The English We Speak.'
    ))
  from jsonb_array_elements(coalesce(podcast.exams, '[]'::jsonb))
    as existing(value)
  where existing.value ->> 'id' is distinct from 'a23b179a-75f8-4d98-a417-f708cdd8b2ad'
)
where podcast.id = '23b179a9-75f8-4d98-a417-f708cdd8b2ad';

notify pgrst, 'reload schema';
