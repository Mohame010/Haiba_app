do $$
declare
  v_teacher_id uuid := '11111111-1111-1111-1111-111111111111';
  v_course_title text := 'كورس الصوتيات وتعليم القراءة';
  v_course_id uuid;
  v_lecture_id uuid;
  v_third_lecture_id uuid;
  v_lecture_title text;
  v_word text;
  v_index integer;

  -- The app currently loads every published course for the active teacher.
  -- These labels also make the intended audience explicit in admin screens.
  v_all_stages text := 'كل المراحل';
  v_all_grades text := 'كل الصفوف';

  v_lecture_titles text[] := array[
    'Alphabet 01',
    'Letters with More Than One Sound',
    'Consonant Digraphs',
    'Vowels & Consonants - Short A',
    'Vowels & Consonants - Short E'
  ];

  v_digraph_words text[] := array[
    'ship',
    'chair',
    'think',
    'phone',
    'whale'
  ];
begin
  if not exists (
    select 1
    from public.teachers
    where id = v_teacher_id
  ) then
    raise exception 'Teacher ID % was not found', v_teacher_id;
  end if;

  select id
    into v_course_id
  from public.courses
  where teacher_id = v_teacher_id
    and title = v_course_title
  order by created_at desc
  limit 1;

  if v_course_id is null then
    insert into public.courses (
      teacher_id,
      title,
      description,
      stage,
      grade,
      price,
      is_published
    )
    values (
      v_teacher_id,
      v_course_title,
      'كورس تأسيسي لتعليم الأصوات الإنجليزية وقراءة الحروف والكلمات، مناسب لكل المراحل والصفوف.',
      v_all_stages,
      v_all_grades,
      70,
      true
    )
    returning id into v_course_id;
  else
    update public.courses
    set description = 'كورس تأسيسي لتعليم الأصوات الإنجليزية وقراءة الحروف والكلمات، مناسب لكل المراحل والصفوف.',
        stage = v_all_stages,
        grade = v_all_grades,
        price = 70,
        is_published = true
    where id = v_course_id;
  end if;

  for v_index in 1..array_length(v_lecture_titles, 1) loop
    v_lecture_title := v_lecture_titles[v_index];
    v_lecture_id := null;

    select id
      into v_lecture_id
    from public.lectures
    where teacher_id = v_teacher_id
      and course_id = v_course_id
      and title = v_lecture_title
    order by created_at desc
    limit 1;

    if v_lecture_id is null then
      insert into public.lectures (
        teacher_id,
        course_id,
        title,
        description,
        stage,
        grade,
        subject,
        chapter,
        lesson_number,
        price,
        online_price,
        center_price,
        is_published
      )
      values (
        v_teacher_id,
        v_course_id,
        v_lecture_title,
        'حلقة من كورس الصوتيات وتعليم القراءة.',
        v_all_stages,
        v_all_grades,
        'اللغة الإنجليزية',
        'الصوتيات وتعليم القراءة',
        lpad(v_index::text, 2, '0'),
        70,
        70,
        0,
        true
      )
      returning id into v_lecture_id;
    else
      update public.lectures
      set description = 'حلقة من كورس الصوتيات وتعليم القراءة.',
          stage = v_all_stages,
          grade = v_all_grades,
          subject = 'اللغة الإنجليزية',
          chapter = 'الصوتيات وتعليم القراءة',
          lesson_number = lpad(v_index::text, 2, '0'),
          price = 70,
          online_price = 70,
          center_price = 0,
          is_published = true
      where id = v_lecture_id;
    end if;

    insert into public.course_lectures (course_id, lecture_id, sort_order)
    values (v_course_id, v_lecture_id, v_index)
    on conflict (course_id, lecture_id)
    do update set sort_order = excluded.sort_order;

    if v_index = 3 then
      v_third_lecture_id := v_lecture_id;
    end if;
  end loop;

  if v_third_lecture_id is null then
    raise exception 'The Consonant Digraphs lecture was not created';
  end if;

  for v_word in
    select unnest(v_digraph_words)
  loop
    if not exists (
      select 1
      from public.lecture_pronunciation_words
      where lecture_id = v_third_lecture_id
        and word = v_word
    ) then
      insert into public.lecture_pronunciation_words (
        lecture_id,
        word,
        max_duration_seconds,
        sort_order,
        is_published
      )
      values (
        v_third_lecture_id,
        v_word,
        5,
        array_position(v_digraph_words, v_word),
        true
      );
    end if;
  end loop;
end
$$;

-- Quick verification after the script succeeds.
select
  c.id,
  c.title,
  c.stage,
  c.grade,
  c.price,
  c.is_published,
  count(cl.lecture_id) as lectures_count
from public.courses c
left join public.course_lectures cl on cl.course_id = c.id
where c.teacher_id = '11111111-1111-1111-1111-111111111111'
  and c.title = 'كورس الصوتيات وتعليم القراءة'
group by c.id, c.title, c.stage, c.grade, c.price, c.is_published;
