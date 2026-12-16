alter table public.novel_characters
  add column if not exists biography text not null default '';

alter table public.novel_characters
  add constraint novel_characters_id_novel_unique unique (id, novel_id);

create table if not exists public.novel_character_relationships (
  id uuid primary key default gen_random_uuid(),
  novel_id uuid not null references public.novels(id) on delete cascade,
  source_character_id uuid not null,
  target_character_id uuid not null,
  relationship_label text not null
    check (char_length(btrim(relationship_label)) > 0),
  impact_summary text not null
    check (char_length(btrim(impact_summary)) > 0),
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  constraint novel_character_relationships_source_fk
    foreign key (source_character_id, novel_id)
    references public.novel_characters(id, novel_id) on delete cascade,
  constraint novel_character_relationships_target_fk
    foreign key (target_character_id, novel_id)
    references public.novel_characters(id, novel_id) on delete cascade,
  constraint novel_character_relationships_not_self
    check (source_character_id <> target_character_id),
  constraint novel_character_relationships_pair_unique
    unique (novel_id, source_character_id, target_character_id)
);

create index if not exists novel_character_relationships_novel_order_idx
  on public.novel_character_relationships (novel_id, sort_order);

alter table public.novel_character_relationships enable row level security;

drop policy if exists "published novel character relationships are readable"
  on public.novel_character_relationships;
create policy "published novel character relationships are readable"
  on public.novel_character_relationships
  for select
  using (
    exists (
      select 1
      from public.novels n
      where n.id = novel_character_relationships.novel_id
        and n.is_published
    )
  );

grant select on public.novel_character_relationships to anon, authenticated;

with character_seed(
  novel_title, name, original_name, role_summary, biography, sort_order
) as (
  values
    ('Pride and Prejudice', 'إليزابيث بينيت', 'Elizabeth Bennet',
      'بطلة مستقلة وذكية، تعيد النظر في أحكامها مع تطور علاقتها بدارسي.',
      'تدخل إليزابيث المجتمع بعين ساخرة وعقل مستقل، ولا تمنح المال أو المكانة حقًا تلقائيًا في قلبها. قوتها في قدرتها على الدفاع عن كرامتها، لكن ثقتها بحدسها قد تتحول أحيانًا إلى حكم متسرع. رحلتها ليست بحثًا عن زواج فحسب؛ بل عن حقيقة تليق باحترامها لنفسها.',
      1),
    ('Pride and Prejudice', 'فيتزويليام دارسي', 'Fitzwilliam Darcy',
      'رجل ثري متحفظ، تكشف أفعاله عن إخلاص ونمو يتجاوزان انطباعه الأول.',
      'يصل دارسي محاطًا بالثروة والسمعة، فيُقرأ صمته على أنه كبرياء بارد. ما يميزه لا يظهر في المجاملات، بل في القرارات التي يتخذها حين لا يراه أحد. علاقته بإليزابيث تجبره على مراجعة امتيازاته وتعلّم الإصغاء بدل الاكتفاء بتوقع الطاعة.',
      2),
    ('Pride and Prejudice', 'جين بينيت', 'Jane Bennet',
      'أخت إليزابيث الكبرى؛ لطفها وصدقها يجعلانها مركزًا عاطفيًا للعائلة.',
      'تميل جين إلى حسن الظن، وتمنح الآخرين أفضل تفسير ممكن. لطفها يمنح إليزابيث مساحة آمنة، لكنه يجعلها أحيانًا أبطأ في ملاحظة النوايا الخفية. علاقتها ببينغلي تضع صدق المشاعر في مواجهة تدخل المحيطين بهما.',
      3),
    ('Pride and Prejudice', 'السيد بينغلي', 'Mr. Bingley',
      'جار ودود يقع في حب جين، لكنه يتأثر بسهولة بآراء أصدقائه وأسرته.',
      'يصل بينغلي إلى الحي بروح منفتحة وسهولة في تكوين الصداقات. حبه لجين صادق، إلا أن طيبته تتحول أحيانًا إلى تردد حين يثق بتقدير الآخرين أكثر من حكمه. اختياراته تكشف أن النية الحسنة تحتاج إلى شجاعة كي تصبح موقفًا.',
      4),
    ('Pride and Prejudice', 'كارولاين بينغلي', 'Caroline Bingley',
      'أخت بينغلي؛ تستخدم المكانة الاجتماعية للتأثير في اختيارات أخيها ومنافستها لإليزابيث.',
      'تتقن كارولاين المجاملة الراقية، لكنها تنظر إلى الزواج بوصفه طريقًا إلى المكانة. تحاول إبعاد جين عن أخيها والتقليل من شأن إليزابيث أمام دارسي. تكشف شخصيتها كيف يمكن للتهذيب أن يتحول إلى أداة ضغط ومنافسة.',
      5),
    ('Pride and Prejudice', 'السيد بينيت', 'Mr. Bennet',
      'أب ساخر يحب إليزابيث، لكن انسحابه من شؤون الأسرة يترك بناته أمام عواقب قراراتهن.',
      'يمتلك السيد بينيت ذكاءً ساخرًا وقدرة على قراءة الناس، ويجد في إليزابيث رفيقة فكرية. لكنه يفضّل المراقبة والتعليق على التدخل حين تحتاج أسرته إلى توجيه عملي. شخصيته تجمع بين البصيرة والتقصير، وتوضح أن فهم الخطأ لا يكفي ما لم يتبعه فعل.',
      6),
    ('Pride and Prejudice', 'السيدة بينيت', 'Mrs. Bennet',
      'أم قلقة على مستقبل بناتها، يدفعها خوفها إلى البحث المحموم عن زيجات مناسبة.',
      'تبدو السيدة بينيت صاخبة ومندفعة، لكن وراء ذلك قلق حقيقي على أمان بناتها في عالم لا يمنح النساء استقلالًا ماليًا. تضغط باتجاه الزواج من أصحاب الثروة، ولا تميّز دائمًا بين المكانة والطمأنينة. ضجيجها يربك الأسرة، بينما يذكّر القارئ بحدود الخيارات المتاحة لها.',
      7),
    ('Pride and Prejudice', 'ليديا بينيت', 'Lydia Bennet',
      'أصغر بنات بينيت؛ اندفاعها وراء الإثارة يضع سمعة الأسرة واستقرارها على المحك.',
      'تتحرك ليديا بحماس وتبحث عن الاهتمام والمغامرة، من دون أن تزن العواقب. قراراتها السريعة تكشف أثر غياب الحدود والإرشاد داخل الأسرة. قصتها تدفع بقية الشخصيات إلى مواجهة مسؤولياتهم بدل الاكتفاء بالسخرية من تصرفاتها.',
      8),
    ('Pride and Prejudice', 'جورج ويكهام', 'George Wickham',
      'ضابط ساحر يخفي وراء روايته المقنعة مصلحة شخصية ونزعة إلى استغلال ثقة الآخرين.',
      'يعرف ويكهام كيف يكسب التعاطف بسرعة، ويقدّم ماضيه بطريقة تجعله يبدو ضحية. ينجح في توجيه انطباع إليزابيث قبل أن تتوفر لها الصورة كاملة. دوره محوري لأنه يختبر الفرق بين السحر الشخصي والصدق، وبين الانطباع والدليل.',
      9),
    ('Pride and Prejudice', 'شارلوت لوكاس', 'Charlotte Lucas',
      'صديقة إليزابيث؛ تختار الأمان العملي في الزواج، فتقدم منظورًا مختلفًا عن الحب.',
      'تفكر شارلوت بواقعية في حدود الخيارات المتاحة للنساء من حولها. قرارها بالزواج من كولينز لا يطابق حلم إليزابيث، لكنه يكشف كيف يمكن للظروف أن تجعل الأمان أولوية. صداقتهما تستمر رغم اختلافهما، وتمنح الرواية نقاشًا أعمق عن الاختيار والاستقلال.',
      10),
    ('Pride and Prejudice', 'السيد كولينز', 'Mr. Collins',
      'قريب متكلف يبالغ في إرضاء أصحاب النفوذ، ويربط قيمته بالرتبة والقبول الاجتماعي.',
      'يتحدث كولينز بثقة عن التواضع، بينما يراقب باستمرار ردود فعل من يملكون سلطة عليه. عرضه على إليزابيث ثم ارتباطه بشارلوت يحرّكان مسارات عدة داخل العائلة. طابعه الكوميدي يخفي نقدًا لطريقة تحويل الزواج والامتياز إلى معاملات اجتماعية.',
      11),
    ('Pride and Prejudice', 'الليدي كاثرين دي بورغ', 'Lady Catherine de Bourgh',
      'سيدة نافذة تحاول فرض إرادتها على إليزابيث ودارسي باسم النسب والمكانة.',
      'تعتاد الليدي كاثرين أن تتحول رغبتها إلى أمر، وتستخدم المال والنسب لتوجيه قرارات الآخرين. مواجهتها مع إليزابيث تضع استقلال الشخصية أمام سلطة الطبقة مباشرة. حضورها يختبر ما إذا كان النفوذ قادرًا على إسكات من تعرف قيمة صوتها.',
      12),
    ('Pride and Prejudice', 'جورجيانا دارسي', 'Georgiana Darcy',
      'أخت دارسي الصغرى؛ تكشف طبيعتها الرقيقة جانبًا أكثر دفئًا من شخصية أخيها.',
      'جورجيانا شابة خجولة وطيبة القلب، تثق بأخيها وتجد لديه حماية حقيقية. حضورها يمنح إليزابيث فرصة لرؤية دارسي خارج المجالس والانطباعات الأولى. قصتها تبرز هشاشة الثقة حين يقترب منها أشخاص لا يضعون مصلحتها في اعتبارهم.',
      13),
    ('Pride and Prejudice', 'السيد غاردينر', 'Mr. Gardiner',
      'عم إليزابيث؛ يجمع بين الرزانة والعمل ويقف إلى جانب الأسرة وقت الأزمات.',
      'لا يكتفي السيد غاردينر بالتعاطف اللفظي، بل يستخدم حكمته وعلاقاته لمساندة أسرة بينيت. هدوؤه واحترامه للآخرين يقدمان صورة مختلفة عن التفاخر الطبقي. دعمه يخفف من آثار قرارات لم يكن هو من اتخذها.',
      14),
    ('Pride and Prejudice', 'السيدة غاردينر', 'Mrs. Gardiner',
      'خالة إليزابيث ومستشارتها الأقرب؛ تساعدها على التفكير بهدوء قبل إصدار الأحكام.',
      'تجمع السيدة غاردينر بين دفء العائلة ونظرة عملية لا تخلو من الحذر. تشجع إليزابيث على ألا تجعل الانطباع الأول حكمًا نهائيًا، وترافقها في لحظات توسّع فهمها للأشخاص والأماكن. تأثيرها هادئ، لكنه يمنح إليزابيث مساحة آمنة للمراجعة.',
      15),
    ('Pride and Prejudice', 'العقيد فيتزويليام', 'Colonel Fitzwilliam',
      'قريب دارسي؛ تكشف محادثته مع إليزابيث جانبًا مهمًا من قرار دارسي السابق.',
      'يظهر العقيد فيتزويليام في زيارة قصيرة إلى كينت، لكنه يتحدث بصراحة لا يقصد بها كشف الأسرار. ملاحظته عن مساعدة دارسي لصديق تضع إليزابيث أمام معلومة تغيّر تفسيرها لما حدث. دوره يوضح كيف قد تغيّر جملة عابرة مسار فهم كامل.',
      16),
    ('Pride and Prejudice', 'ماري بينيت', 'Mary Bennet',
      'إحدى أخوات إليزابيث؛ تميل إلى الوعظ وإظهار ثقافتها، وتكشف اختلافات الأخوات داخل الأسرة.',
      'تحاول ماري إثبات جديتها بالقراءة والعزف وإطلاق الأحكام الأخلاقية. رغبتها في الظهور لا تمنحها دائمًا فهمًا أعمق لمن حولها، لكنها ترسم تنوعًا واضحًا بين الأخوات. وجودها يضيف مرآة أخرى لطريقة تعامل الأسرة مع الانتباه والقبول.',
      17),
    ('Pride and Prejudice', 'كاثرين «كيتي» بينيت', 'Kitty Bennet',
      'أخت إليزابيث؛ تتأثر بليديا وتنجرف وراء أجواء المرح والاهتمام.',
      'تتبع كيتي أختها الأصغر في كثير من تصرفاتها، وتبحث عن مكان لها داخل المجموعة. اعتمادها على ليديا يجعلها عرضة لتكرار اندفاعها، بينما يكشف اختلاف مسارها لاحقًا أهمية البيئة التي تحيط بالشخص. شخصيتها تبرز كيف تنتقل العادات بين الأخوات.',
      18),
    ('Pride and Prejudice', 'آن دي بورغ', 'Anne de Bourgh',
      'ابنة الليدي كاثرين؛ يخطط المحيطون بها لمستقبلها من دون أن يمنحوها حضورًا قويًا في القرار.',
      'تعيش آن تحت ظل أمها ونفوذها، وتظهر غالبًا بوصفها جزءًا من خطة عائلية أوسع. قلة كلامها واختياراتها المتاحة تبرز التباين بينها وبين إليزابيث التي تتمسك بحقها في الرفض. وجودها يكشف أثر التوقعات الطبقية على حياة النساء.',
      19),
    ('Pride and Prejudice', 'السير ويليام لوكاس', 'Sir William Lucas',
      'والد شارلوت؛ يمثل الصعود الاجتماعي وحماسة العائلة للمناسبات والرتب.',
      'يفتخر السير ويليام بمكانته الجديدة ويستمتع بالاقتراب من أصحاب النفوذ. حماسته الاجتماعية تؤثر في توقعات ابنته شارلوت وفي أجواء الزيارات واللقاءات. حضوره يضيف صورة لعائلة ترى في الاعتراف الاجتماعي إنجازًا يستحق الاحتفاء.',
      20),
    ('Pride and Prejudice', 'لويزا هيرست', 'Louisa Hurst',
      'أخت بينغلي؛ تساند كارولاين في أحكامها الطبقية وتشاركها الضغط على جين وإليزابيث.',
      'تتحرك لويزا غالبًا ضمن دائرة أختها كارولاين وزوجها، وتدعم نظرتها المتعالية إلى عائلة بينيت. مشاركتها تجعل الإقصاء الاجتماعي يبدو كأنه رأي جماعي لا موقف فردي. دورها يوضح كيف تتضاعف قوة التحيز حين تتبناه مجموعة.',
      21),
    ('Pride and Prejudice', 'السيد هيرست', 'Mr. Hurst',
      'زوج لويزا هيرست؛ أحد أفراد دائرة بينغلي الاجتماعية، ويعكس لامبالاتها بالأشخاص خارج طبقته.',
      'يميل السيد هيرست إلى الراحة والاهتمام بما يسلّيه، ولا يبدي فضولًا حقيقيًا تجاه من حوله. صمته ومسايرته لدائرة زوجته يساهمان في رسم مناخ اجتماعي يقيس الناس بمكانتهم. حضوره صغير، لكنه يعزز صورة المجموعة التي تحاصر بينغلي بالآراء.',
      22)
),
novel_target as (
  select id
  from public.novels
  where title = 'Pride and Prejudice'
    and is_published
  order by created_at, id
  limit 1
)
insert into public.novel_characters
  (novel_id, name, original_name, role_summary, biography, sort_order)
select n.id, c.name, c.original_name, c.role_summary, c.biography, c.sort_order
from character_seed c
cross join novel_target n
on conflict (novel_id, sort_order) do update
set name = excluded.name,
    original_name = excluded.original_name,
    role_summary = excluded.role_summary,
    biography = excluded.biography;

with relationship_seed(
  novel_title,
  source_original_name,
  target_original_name,
  relationship_label,
  impact_summary,
  sort_order
) as (
  values
    ('Pride and Prejudice', 'Elizabeth Bennet', 'Fitzwilliam Darcy',
      'من سوء فهم إلى احترام متبادل',
      'تبدأ العلاقة بأحكام متبادلة؛ ومع انكشاف الحقائق يراجع كل منهما صورته عن الآخر، فيدفعهما ذلك إلى نضج عاطفي وشخصي.',
      1),
    ('Pride and Prejudice', 'Jane Bennet', 'Mr. Bingley',
      'حب صادق يتأثر بالآخرين',
      'رقة جين تجذب بينغلي، لكن تردده وتأثره بنصائح محيطه يبعدانهما مؤقتًا ويختبر قدرتهما على اختيار ما يريدانه.',
      2),
    ('Pride and Prejudice', 'Fitzwilliam Darcy', 'Mr. Bingley',
      'صداقة ونفوذ',
      'يثق بينغلي بحكم دارسي، لذلك يؤثر رأيه في ابتعاده عن جين. لاحقًا يراجع دارسي تدخله ويسعى إلى تصحيح أثره.',
      3),
    ('Pride and Prejudice', 'Caroline Bingley', 'Jane Bennet',
      'منافسة طبقية',
      'تحاول كارولاين إضعاف تقارب جين من أخيها، مستخدمة المسافة الاجتماعية لإقناعه بأن العلاقة لا تناسبه.',
      4),
    ('Pride and Prejudice', 'Caroline Bingley', 'Elizabeth Bennet',
      'خصومة ومنافسة',
      'تقلل كارولاين من شأن إليزابيث أمام دارسي، لكن ثبات إليزابيث وذكاءها يحولان محاولات الإحراج إلى اختبار يكشف شخصيتيهما.',
      5),
    ('Pride and Prejudice', 'George Wickham', 'Elizabeth Bennet',
      'سحر مضلل',
      'يكسب ويكهام ثقة إليزابيث برواية مؤثرة عن ماضيه، فتؤثر المعلومات الناقصة في حكمها على دارسي قبل ظهور الصورة الأوسع.',
      6),
    ('Pride and Prejudice', 'Fitzwilliam Darcy', 'George Wickham',
      'عداء قديم',
      'تاريخ ويكهام مع دارسي يكشف الفرق بين المظهر والحقيقة، ويغيّر فهم إليزابيث للأحداث بعد أن تتعرف إلى الوقائع.',
      7),
    ('Pride and Prejudice', 'Lydia Bennet', 'George Wickham',
      'اندفاع واستغلال',
      'انجذاب ليديا للمغامرة يتيح لويكهام استغلال تهورها، وتحوّل قراراتهما الخاصة إلى أزمة تمس سمعة الأسرة كلها.',
      8),
    ('Pride and Prejudice', 'Mr. Bennet', 'Elizabeth Bennet',
      'أب وابنة متقاربان',
      'يشترك الاثنان في السخرية وسرعة الملاحظة، ويمنحها تفهمه شعورًا بالثقة؛ لكن انسحابه من مسؤوليات الأسرة يتركها أمام نتائج مؤلمة.',
      9),
    ('Pride and Prejudice', 'Mrs. Bennet', 'Lydia Bennet',
      'تشجيع بلا ضوابط',
      'تشارك السيدة بينيت ليديا حماسها للظهور والمرح من دون توجيه كافٍ، فتتضخم المخاطرة ويصبح إصلاح آثارها أكثر صعوبة.',
      10),
    ('Pride and Prejudice', 'Mr. Bennet', 'Lydia Bennet',
      'إهمال ومسؤولية',
      'تسمح سخرية السيد بينيت وانسحابه من شؤون ابنته بمرور تصرفات متهورة بلا حدود واضحة، ثم يضطر إلى مواجهة الثمن العائلي لذلك.',
      11),
    ('Pride and Prejudice', 'Charlotte Lucas', 'Elizabeth Bennet',
      'صداقة واختلاف في الاختيار',
      'تُبقي شارلوت على صداقتها بإليزابيث رغم اختلاف نظرتهما للزواج، وتدفعها رؤيتها العملية إلى التفكير في القيود التي تواجه النساء.',
      12),
    ('Pride and Prejudice', 'Mr. Collins', 'Charlotte Lucas',
      'زواج قائم على الأمان',
      'يمنح ارتباط شارلوت بكولينز استقرارًا اجتماعيًا، لكنه يجعل إليزابيث ترى بوضوح الفارق بين الأمان الذي تختاره صديقتها والحب الذي ترفض التنازل عنه.',
      13),
    ('Pride and Prejudice', 'Lady Catherine de Bourgh', 'Elizabeth Bennet',
      'سلطة في مواجهة استقلال',
      'تحاول الليدي كاثرين فرض حدود طبقية على إليزابيث، فتدفعها المواجهة إلى إعلان حقها في الاختيار بثقة أكبر.',
      14),
    ('Pride and Prejudice', 'Lady Catherine de Bourgh', 'Fitzwilliam Darcy',
      'عمة وضغط عائلي',
      'تتوقع الليدي كاثرين أن يلتزم دارسي بخطة الزواج التي رسمتها، بينما تكشف مقاومته للضغط مقدار استقلاله عن توقعات طبقته.',
      15),
    ('Pride and Prejudice', 'Georgiana Darcy', 'Fitzwilliam Darcy',
      'أخوة وحماية',
      'يمنح دارسي جورجيانا حماية وثقة، ويظهر تعامله معها جانبًا حنونًا يوازن صورته المتحفظة أمام المجتمع.',
      16),
    ('Pride and Prejudice', 'Mr. Gardiner', 'Elizabeth Bennet',
      'دعم عائلي موثوق',
      'يمنحها خالها نصيحة هادئة ومساندة عملية، فيكون نموذجًا لعلاقة عائلية تقوم على الاحترام لا على الضغط.',
      17),
    ('Pride and Prejudice', 'Mr. Gardiner', 'Lydia Bennet',
      'مساندة في أزمة',
      'يتحرك السيد غاردينر للمساعدة عندما تضع ليديا الأسرة في مأزق، ويحوّل التعاطف إلى عمل فعلي يخفف تبعات الأزمة.',
      18),
    ('Pride and Prejudice', 'Colonel Fitzwilliam', 'Elizabeth Bennet',
      'معلومة تغيّر الانطباع',
      'تكشف محادثته غير المقصودة مع إليزابيث معلومة عن تدخل دارسي لمصلحة صديق، فتبدأ في مراجعة حكمها السابق.',
      19),
    ('Pride and Prejudice', 'Anne de Bourgh', 'Lady Catherine de Bourgh',
      'أم وابنة تحت الوصاية',
      'تدير الليدي كاثرين مستقبل آن وفق توقعاتها، فتظهر آن كطرف قليل الصوت وتبرز المقارنة مع استقلال إليزابيث.',
      20),
    ('Pride and Prejudice', 'Sir William Lucas', 'Charlotte Lucas',
      'أب وتوقعات اجتماعية',
      'يعزز اهتمام السير ويليام بالمكانة والزيارات توقعات أسرته الاجتماعية، بينما تختار شارلوت مسارًا عمليًا يناسب ظروفها.',
      21),
    ('Pride and Prejudice', 'Louisa Hurst', 'Jane Bennet',
      'إقصاء اجتماعي',
      'تساند لويزا موقف كارولاين المتعالي من جين، فيزيد ضغط المجموعة على بينغلي ويصعّب عليه الإصغاء إلى مشاعره.',
      22),
    ('Pride and Prejudice', 'Mr. Hurst', 'Caroline Bingley',
      'مسايرة اجتماعية',
      'تمنح مسايرة هيرست لدائرة زوجته أحكامها مناخًا جماعيًا، فتبدو مواقفها تجاه عائلة بينيت وكأنها معيار اجتماعي مشترك.',
      23),
    ('Pride and Prejudice', 'Mary Bennet', 'Elizabeth Bennet',
      'أختان بطريقتين مختلفتين',
      'تسلط ماري الضوء على اختلاف الأخوات في طلب الاهتمام والتعبير عن المعرفة، وتمنح إليزابيث مرآة عائلية أخرى تقيس بها نفسها.',
      24),
    ('Pride and Prejudice', 'Kitty Bennet', 'Lydia Bennet',
      'تأثر وتقليد',
      'تتبع كيتي ليديا في كثير من سلوكها، فتظهر كيف يمكن لاندفاع شخص واحد أن يصبح نموذجًا تتبعه أخته.',
      25)
),
novel_target as (
  select id
  from public.novels
  where title = 'Pride and Prejudice'
    and is_published
  order by created_at, id
  limit 1
),
resolved_relationships as (
  select
    n.id as novel_id,
    source_character.id as source_character_id,
    target_character.id as target_character_id,
    r.relationship_label,
    r.impact_summary,
    r.sort_order
  from relationship_seed r
  cross join novel_target n
  join public.novel_characters source_character
    on source_character.novel_id = n.id
    and source_character.original_name = r.source_original_name
  join public.novel_characters target_character
    on target_character.novel_id = n.id
    and target_character.original_name = r.target_original_name
)
insert into public.novel_character_relationships
  (novel_id, source_character_id, target_character_id,
   relationship_label, impact_summary, sort_order)
select novel_id, source_character_id, target_character_id,
       relationship_label, impact_summary, sort_order
from resolved_relationships
on conflict (novel_id, source_character_id, target_character_id) do update
set relationship_label = excluded.relationship_label,
    impact_summary = excluded.impact_summary,
    sort_order = excluded.sort_order;
