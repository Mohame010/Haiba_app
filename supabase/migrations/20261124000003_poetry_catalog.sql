-- Poetry is stored in the same content model as novels, but is explicitly
-- categorized so the client never needs a bundled/static poetry catalogue.
drop trigger if exists novels_max_five_free_trigger on public.novels;
drop function if exists public.enforce_max_five_free_novels();
alter table public.novels add column if not exists category text not null default 'novel';
alter table public.novels drop constraint if exists novels_category_check;
alter table public.novels add constraint novels_category_check check (category in ('novel','poetry'));
create index if not exists novels_category_published_idx on public.novels(category, is_published, created_at desc);

insert into public.novels (id,title,description,level,cover_url,is_free,is_published,category)
values
 ('a0000000-0000-4000-8000-000000000001','The Morning Sun','قصيدة تعليمية مبسطة عن إشراقة الصباح والأمل.','beginner','https://images.unsplash.com/photo-1506744038136-46273834b3fb?w=600',true,true,'poetry'),
 ('a0000000-0000-4000-8000-000000000002','My Little Garden','قصيدة بسيطة عن الطبيعة والزهور.','beginner','https://images.unsplash.com/photo-1585320806297-9794b3e4eeae?w=600',true,true,'poetry'),
 ('a0000000-0000-4000-8000-000000000003','Whispers of the Wind','قصيدة تأملية عن الطبيعة والشجاعة.','intermediate','https://images.unsplash.com/photo-1507525428034-b723cf961d3e?w=600',true,true,'poetry'),
 ('a0000000-0000-4000-8000-000000000004','The Bridge of Knowledge','قصيدة عن قوة القراءة والتعليم.','intermediate','https://images.unsplash.com/photo-1457369804613-52c61a468e7d?w=600',false,true,'poetry'),
 ('a0000000-0000-4000-8000-000000000005','Echoes in the Silence','قصيدة فلسفية عن الزمن والذاكرة.','advanced','https://images.unsplash.com/photo-1519681393784-d120267933ba?w=600',false,true,'poetry')
on conflict (id) do update set category='poetry', is_published=true;

insert into public.novel_chapters (id,novel_id,title,sort_order,text,translation)
values
 ('b0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-000000000001','القصيدة كاملة',1,$$The golden sun begins to rise,
It paints with light the morning skies.
A gentle breeze begins to blow,
The birds are singing soft and low.

Wake up today with happy eyes,
Where every dream and wonder lies.
We walk our path and learn anew,
The world is bright and fresh for you.$$,$$تبدأ الشمس الذهبية في الشروق، وترسم بالضوء سماء الصباح.
استيقظ اليوم بعيون سعيدة؛ فالعالم مشرق ومفعم بالنشاط لأجلك.$$),
 ('b0000000-0000-4000-8000-000000000002','a0000000-0000-4000-8000-000000000002','القصيدة كاملة',1,$$In my garden green and wide,
Little flowers bloom inside.
Red and yellow, blue and white,
Dancing in the warm sunlight.

Water falls from morning rain,
Washing away every pain.
Nature grows with peaceful grace,
In this quiet, lovely place.$$,$$في حديقتي الخضراء الواسعة تتفتح زهور صغيرة.
تنمو الطبيعة بسكينة وجمال في هذا المكان الهادئ.$$),
 ('b0000000-0000-4000-8000-000000000003','a0000000-0000-4000-8000-000000000003','القصيدة كاملة',1,$$Listen closely to the mountain breeze,
Moving softly through ancient trees.
It speaks of journeys far and wide,
Of oceans deep and stars that guide.

Do not fear the stormy night,
Behind the dark there waits the light.
For courage is a steady flame,
That remembers your true name.$$,$$استمع بانتباه لنسيم الجبال؛ فخلف ظلمة الليل ينتظر النور.
الشجاعة شعلة ثابتة تذكرك بجوهرك الحقيقي.$$),
 ('b0000000-0000-4000-8000-000000000004','a0000000-0000-4000-8000-000000000004','القصيدة كاملة',1,$$A book can take you miles away,
Beyond the limits of the day.
With every word upon the page,
You walk across a different age.

Words are bridges built of thought,
Carrying truths so dearly bought.
They link the reader to the sage,
Across the river of time and age.$$,$$يستطيع الكتاب أن يحملك بعيدًا، والكلمات جسور تبنيها الأفكار.
إن المعرفة أبهى تاج للعقل.$$),
 ('b0000000-0000-4000-8000-000000000005','a0000000-0000-4000-8000-000000000005','القصيدة كاملة',1,$$Amidst the silent tapestry of night,
Where distant constellations weave their light,
The restless mind contemplates the deep,
Awake while all the weary shadows sleep.

Time flows relentless like a boundless tide,
Yet in the realm of art and sculpted verse,
We capture fragments of the universe.

The transient hour fades into the past,
Yet noble thoughts eternally will last.$$,$$في خضم الليل الصامت يتأمل العقل أغوار الوجود.
تتلاشى الساعات العابرة، لكن الأفكار النبيلة تظل خالدة.$$)
on conflict (id) do update set text=excluded.text, translation=excluded.translation;

update public.novel_chapters c
set title = n.title
from public.novels n
where c.novel_id = n.id and n.category = 'poetry';

notify pgrst, 'reload schema';
