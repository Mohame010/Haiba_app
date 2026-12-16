-- TEST DATA ONLY: run after 202611040001_commerce_offers_and_codes.sql.
-- It assigns the codes below to the first real student in public.students.

do $$
declare
  v_teacher_id uuid := '11111111-1111-1111-1111-111111111111';
  -- Optional: replace null with the student's UUID to target a specific student.
  -- Example: v_requested_student_id uuid := 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
  v_requested_student_id uuid := null;
  v_student_id uuid;
  v_student_name text;
  v_lecture_id uuid;
  v_lecture_title text;
  v_lecture_price numeric(10, 2);
  v_course_id uuid;
  v_course_title text;
  v_course_price numeric(10, 2);
  v_bundle_original numeric(10, 2);
  v_single_offer_id uuid := '90000000-0000-4000-8000-000000000001';
  v_bundle_offer_id uuid := '90000000-0000-4000-8000-000000000002';
  v_course_offer_id uuid := '90000000-0000-4000-8000-000000000003';
begin
  if v_requested_student_id is null then
    raise exception 'Set v_requested_student_id to the UUID of the student account used for testing.';
  end if;

  select s.id, coalesce(s.name, 'طالب الاختبار')
  into v_student_id, v_student_name
  from public.students s
  join auth.users u on u.id = s.id
  where s.id = v_requested_student_id
  order by s.id
  limit 1;

  if v_student_id is null then
    raise exception 'No student found. Create/login with a student account first, then run this seed again.';
  end if;

  if not exists (select 1 from public.teachers where id = v_teacher_id) then
    select id into v_teacher_id from public.teachers order by created_at limit 1;
  end if;
  if v_teacher_id is null then
    raise exception 'No teacher found. Run the base content migration first.';
  end if;

  select id, title, greatest(coalesce(price, 0), 100)
  into v_lecture_id, v_lecture_title, v_lecture_price
  from public.lectures
  where teacher_id = v_teacher_id and is_published = true
  order by created_at, id
  limit 1;

  if v_lecture_id is null then
    raise exception 'No published lecture found for teacher %.', v_teacher_id;
  end if;

  select id, title, greatest(coalesce(price, 0), 500)
  into v_course_id, v_course_title, v_course_price
  from public.courses
  where teacher_id = v_teacher_id and is_published = true
  order by created_at, id
  limit 1;

  select greatest(coalesce(sum(greatest(coalesce(price, 0), 100)), 0), 300)
  into v_bundle_original
  from (
    select price
    from public.lectures
    where teacher_id = v_teacher_id and is_published = true
    order by created_at, id
    limit 3
  ) selected_lectures;

  insert into public.commerce_offers (
    id, teacher_id, title, description, badge_text,
    original_price, offer_price, is_active, sort_order
  ) values (
    v_single_offer_id,
    v_teacher_id,
    'تجربة حصة بمشاهدة واحدة',
    'عرض تجريبي يفتح حصة واحدة لمرة واحدة فقط.',
    'تجربة الكود',
    v_lecture_price,
    round(v_lecture_price * 0.75, 2),
    true,
    1
  )
  on conflict (id) do update set
    teacher_id = excluded.teacher_id,
    title = excluded.title,
    description = excluded.description,
    badge_text = excluded.badge_text,
    original_price = excluded.original_price,
    offer_price = excluded.offer_price,
    is_active = true,
    sort_order = excluded.sort_order;

  insert into public.commerce_offers (
    id, teacher_id, title, description, badge_text,
    original_price, offer_price, is_active, sort_order
  ) values (
    v_bundle_offer_id,
    v_teacher_id,
    'باقة 3 حصص لمدة 14 يوم',
    'أول ثلاث حصص متاحة لمدة 14 يوم وبحد أقصى 3 فتحات لكل حصة.',
    'باقة توفير',
    v_bundle_original,
    round(v_bundle_original * 0.65, 2),
    true,
    2
  )
  on conflict (id) do update set
    teacher_id = excluded.teacher_id,
    title = excluded.title,
    description = excluded.description,
    badge_text = excluded.badge_text,
    original_price = excluded.original_price,
    offer_price = excluded.offer_price,
    is_active = true,
    sort_order = excluded.sort_order;

  delete from public.commerce_offer_items
  where offer_id in (v_single_offer_id, v_bundle_offer_id, v_course_offer_id);

  insert into public.commerce_offer_items (
    offer_id, item_type, lecture_id, access_duration_days,
    view_limit, sort_order
  ) values (
    v_single_offer_id, 'lecture', v_lecture_id, null, 1, 1
  );

  insert into public.commerce_offer_items (
    offer_id, item_type, lecture_id, access_duration_days,
    view_limit, sort_order
  )
  select
    v_bundle_offer_id,
    'lecture',
    selected.id,
    14,
    3,
    selected.sort_order
  from (
    select id, row_number() over (order by created_at, id)::integer as sort_order
    from public.lectures
    where teacher_id = v_teacher_id and is_published = true
    order by created_at, id
    limit 3
  ) selected;

  if v_course_id is not null then
    insert into public.commerce_offers (
      id, teacher_id, title, description, badge_text,
      original_price, offer_price, is_active, sort_order
    ) values (
      v_course_offer_id,
      v_teacher_id,
      'اشتراك كورس لمدة شهر',
      'يفتح كورس "' || v_course_title || '" لمدة 30 يوم.',
      'خصم الكورس',
      v_course_price,
      round(v_course_price * 0.70, 2),
      true,
      3
    )
    on conflict (id) do update set
      teacher_id = excluded.teacher_id,
      title = excluded.title,
      description = excluded.description,
      badge_text = excluded.badge_text,
      original_price = excluded.original_price,
      offer_price = excluded.offer_price,
      is_active = true,
      sort_order = excluded.sort_order;

    insert into public.commerce_offer_items (
      offer_id, item_type, course_id, access_duration_days,
      view_limit, sort_order
    ) values (
      v_course_offer_id, 'course', v_course_id, 30, null, 1
    );
  else
    update public.commerce_offers
    set is_active = false
    where id = v_course_offer_id;
  end if;

  -- Make the fixed test codes reusable whenever this seed is rerun.
  delete from public.student_access_code_redemptions r
  using public.student_access_codes c
  where r.code_id = c.id
    and c.code in ('Q360-TEST-ONCE', 'Q360-TEST-BUNDLE', 'Q360-TEST-MONTH');

  insert into public.student_access_codes (
    teacher_id, target_student_id, offer_id, code, note,
    max_redemptions, redemption_count, is_active
  ) values (
    v_teacher_id,
    v_student_id,
    v_single_offer_id,
    'Q360-TEST-ONCE',
    'كود اختبار: حصة واحدة/فتح مرة واحدة',
    1,
    0,
    true
  )
  on conflict (code) do update set
    teacher_id = excluded.teacher_id,
    target_student_id = excluded.target_student_id,
    offer_id = excluded.offer_id,
    note = excluded.note,
    max_redemptions = 1,
    redemption_count = 0,
    expires_at = null,
    is_active = true;

  insert into public.student_access_codes (
    teacher_id, target_student_id, offer_id, code, note,
    max_redemptions, redemption_count, is_active
  ) values (
    v_teacher_id,
    v_student_id,
    v_bundle_offer_id,
    'Q360-TEST-BUNDLE',
    'كود اختبار: باقة أول 3 حصص',
    1,
    0,
    true
  )
  on conflict (code) do update set
    teacher_id = excluded.teacher_id,
    target_student_id = excluded.target_student_id,
    offer_id = excluded.offer_id,
    note = excluded.note,
    max_redemptions = 1,
    redemption_count = 0,
    expires_at = null,
    is_active = true;

  if v_course_id is not null then
    insert into public.student_access_codes (
      teacher_id, target_student_id, offer_id, code, note,
      max_redemptions, redemption_count, is_active
    ) values (
      v_teacher_id,
      v_student_id,
      v_course_offer_id,
      'Q360-TEST-MONTH',
      'كود اختبار: كورس لمدة شهر',
      1,
      0,
      true
    )
    on conflict (code) do update set
      teacher_id = excluded.teacher_id,
      target_student_id = excluded.target_student_id,
      offer_id = excluded.offer_id,
      note = excluded.note,
      max_redemptions = 1,
      redemption_count = 0,
      expires_at = null,
      is_active = true;
  end if;

  raise notice 'Test offers assigned to student: % (%)', v_student_name, v_student_id;
  raise notice 'Codes: Q360-TEST-ONCE, Q360-TEST-BUNDLE% ',
    case when v_course_id is null then '' else ', Q360-TEST-MONTH' end;
end
$$;

select
  c.code,
  co.title as offer_title,
  co.offer_price,
  s.name as assigned_student,
  c.is_active
from public.student_access_codes c
join public.commerce_offers co on co.id = c.offer_id
left join public.students s on s.id = c.target_student_id
where c.code like 'Q360-TEST-%'
order by c.code;
