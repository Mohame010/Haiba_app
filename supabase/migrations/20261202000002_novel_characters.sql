create table if not exists public.novel_characters (
  id uuid primary key default gen_random_uuid(),
  novel_id uuid not null references public.novels(id) on delete cascade,
  name text not null check (char_length(btrim(name)) > 0),
  original_name text,
  role_summary text not null check (char_length(btrim(role_summary)) > 0),
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  constraint novel_characters_novel_order_unique unique (novel_id, sort_order)
);

alter table public.novel_characters enable row level security;

drop policy if exists "published novel characters are readable"
  on public.novel_characters;
create policy "published novel characters are readable"
  on public.novel_characters
  for select
  using (
    exists (
      select 1
      from public.novels n
      where n.id = novel_characters.novel_id
        and n.is_published
    )
  );

grant select on public.novel_characters to anon, authenticated;

with character_seed(novel_title, name, original_name, role_summary, sort_order) as (
  values
    ('The Lost Key', 'ميا', 'Mia', 'تعثر على مفتاح قديم وتقود البحث لمعرفة صاحبه وما الذي يفتحه.', 1),
    ('The Lost Key', 'المعلمة', 'The Teacher', 'تساعد ميا على ربط المفتاح بغرفة الموسيقى القديمة في المدرسة.', 2),
    ('A New Friend', 'لينا', 'Lina', 'طالبة جديدة تشعر بالوحدة في البداية، ثم تجد صديقة وتشاركها مشروعًا مدرسيًا.', 1),
    ('A New Friend', 'سارة', 'Sara', 'تبادر بالتقرب من لينا، وتساعدها على الشعور بالترحيب والانتماء.', 2),
    ('The Rainy Day', 'عمر', 'Omar', 'مسافر يعلق به المطر في قرية هادئة، ويكتشف قصة الطريق من خلال لقاء غير متوقع.', 1),
    ('The Rainy Day', 'المرأة العجوز', 'The Old Woman', 'تستضيف عمر وتحكي له حكاية اللوحة التي تحفظ ذكريات الطريق والقرية.', 2),
    ('The Secret of Green Hill', 'لينا', 'Lina', 'تقود رحلة البحث عن الكنز وتتعامل بحذر وفضول مع الأدلة التي تجدها.', 1),
    ('The Secret of Green Hill', 'سامي', 'Sami', 'يرافق أخته لينا ويساعدها في متابعة الخريطة وحل ألغاز الرحلة.', 2),
    ('The Bridge Between Us', 'مايا', 'Maya', 'تعود إلى قريتها وتبادر بجمع الأدلة ووضع خطة عملية لإعادة بناء الجسر.', 1),
    ('The Bridge Between Us', 'الجدة', 'Grandmother', 'سبب عودة مايا إلى القرية، وتمثل صلتها العائلية والمكان الذي تنتمي إليه.', 2),
    ('The Bridge Between Us', 'الجد', 'Grandfather', 'يعرّف مايا بمشكلة الجسر وبمحاولات المجتمع السابقة لإيجاد حل.', 3),
    ('The Bridge Between Us', 'سلمى', 'Salma', 'عضوة في فريق مايا، تجمع آراء المزارعين وتضيف منظورهم إلى البحث.', 4),
    ('The Bridge Between Us', 'كريم', 'Karim', 'يساعد الفريق بقياس المسافة إلى أقرب طريق لدعم الخطة بالبيانات.', 5),
    ('The Bridge Between Us', 'يوسف', 'Youssef', 'يوثق حالة ضفاف النهر بالصور لتوضيح التحديات أمام فريق المشروع.', 6),
    ('The Last Lighthouse', 'نورا فايل', 'Nora Vale', 'تعود إلى بلدتها بعد وفاة والدها، وتبحث في تاريخ المنارة وتدافع عن أهميتها.', 1),
    ('The Last Lighthouse', 'إلياس وارد', 'Elias Ward', 'حارس منارة متقاعد يشارك نورا السجلات والخبرة التي تساعدها على فهم الإشارات القديمة.', 2),
    ('The Last Lighthouse', 'والد نورا', null, 'يظهر أثره من خلال السجلات والقرارات التي تركها، ويقود نورا إلى كشف صلة عائلتها بالمنارة.', 3),
    ('The Secret Garden', 'ماري لينوكس', 'Mary Lennox', 'طفلة منعزلة تبدأ حياة جديدة، ويقودها فضولها إلى اكتشاف الحديقة السرية.', 1),
    ('The Secret Garden', 'كولن كرافن', 'Colin Craven', 'ابن عم ماري، وتساعده صداقتهما والوقت الذي يقضيه في الحديقة على استعادة ثقته بنفسه.', 2),
    ('The Secret Garden', 'ديكون سويربي', 'Dickon Sowerby', 'صديق محب للطبيعة يساعد ماري وكولن على رعاية الحديقة والتقرب من العالم حولهما.', 3),
    ('The Secret Garden', 'مارثا سويربي', 'Martha Sowerby', 'خادمة في منزل ميسلثويت، وتشجع ماري على الاستكشاف والتعرف على الناس.', 4),
    ('The Secret Garden', 'أرتشي كرافن', 'Archibald Craven', 'والد كولن، ويؤثر حزنه الطويل في أجواء المنزل قبل أن تبدأ عائلته بالتغير.', 5),
    ('Pride and Prejudice', 'إليزابيث بينيت', 'Elizabeth Bennet', 'بطلة الرواية؛ ذكية ومستقلة، وتراجع أحكامها مع تطور علاقتها بدارسي.', 1),
    ('Pride and Prejudice', 'فيتزويليام دارسي', 'Fitzwilliam Darcy', 'رجل ثري يبدو متحفظًا في البداية، وتكشف أفعاله عن إخلاص ونمو في الشخصية.', 2),
    ('Pride and Prejudice', 'جين بينيت', 'Jane Bennet', 'أخت إليزابيث الكبرى، معروفة بلطفها وتعلّقها الصادق بالسيد بينغلي.', 3),
    ('Pride and Prejudice', 'السيد بينغلي', 'Mr. Bingley', 'جار جديد ودود، وتؤثر علاقته بجين في مسار العائلتين.', 4),
    ('The Wonderful Wizard of Oz', 'دوروثي غيل', 'Dorothy Gale', 'تسعى للعودة إلى منزلها، وتتعلم خلال الرحلة قيمة الشجاعة والصداقة.', 1),
    ('The Wonderful Wizard of Oz', 'توتو', 'Toto', 'كلب دوروثي الوفي، يرافقها في الرحلة ويظل مصدر دعم لها.', 2),
    ('The Wonderful Wizard of Oz', 'الفزاعة', 'The Scarecrow', 'رفيق دوروثي الذي يظن أنه يحتاج إلى عقل، لكنه يبرهن على حسن التفكير.', 3),
    ('The Wonderful Wizard of Oz', 'الحطاب الصفيح', 'The Tin Woodman', 'رفيق يطلب قلبًا، وتكشف مواقفه عن تعاطف ووفاء.', 4),
    ('The Wonderful Wizard of Oz', 'الأسد الجبان', 'The Cowardly Lion', 'رفيق يبحث عن الشجاعة، ويكتشفها في مواقفه عندما يحتاج أصدقاؤه إليه.', 5)
),
novel_targets as (
  select distinct on (title) id, title
  from public.novels
  where is_published
  order by title, created_at, id
)
insert into public.novel_characters
  (novel_id, name, original_name, role_summary, sort_order)
select n.id, c.name, c.original_name, c.role_summary, c.sort_order
from character_seed c
join novel_targets n on n.title = c.novel_title
on conflict (novel_id, sort_order) do update
set name = excluded.name,
    original_name = excluded.original_name,
    role_summary = excluded.role_summary;
