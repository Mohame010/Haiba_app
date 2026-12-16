-- The Bridge Between Us - original B1/B2 educational novel
-- Run after the English novels schema migrations.
-- Safe to rerun: the same novel and vocabulary are updated in place.

do $$
declare
  v_novel_id uuid;
begin
  select id into v_novel_id
  from public.novels
  where title = 'The Bridge Between Us'
  order by created_at
  limit 1;

  if v_novel_id is null then
    v_novel_id := gen_random_uuid();
    insert into public.novels (id, title, description, level, is_free, is_published)
    values (
      v_novel_id,
      'The Bridge Between Us',
      'A university student returns to her grandparents'' village and discovers that rebuilding an old bridge can reconnect a divided community. This original B1-B2 reader practices past and present tenses, reported ideas, conditionals, feelings, education, work, nature, and community vocabulary.',
      'intermediate',
      true,
      true
    );
  else
    update public.novels
    set description = 'A university student returns to her grandparents'' village and discovers that rebuilding an old bridge can reconnect a divided community. This original B1-B2 reader practices past and present tenses, reported ideas, conditionals, feelings, education, work, nature, and community vocabulary.',
        level = 'intermediate',
        is_free = true,
        is_published = true
    where id = v_novel_id;
  end if;

  delete from public.novel_chapters where novel_id = v_novel_id;

  insert into public.novel_chapters (novel_id, title, sort_order, text, translation)
  values
  (v_novel_id, 'Chapter 1: The Return', 1,
$text$When Maya arrived in Al-Nour, the village looked smaller than she remembered.
The river still curved around the fields, but the old wooden bridge had disappeared after a winter storm.
Without the bridge, people on the eastern bank had to travel twelve kilometers to reach the school, the market, and the health center.
Maya had come home for the summer because her grandmother was ill, yet she soon understood that the missing bridge affected everyone.
At dinner, her grandfather said, “We have asked the council for help, but they believe a new bridge will cost too much.”
Maya looked across the dark garden and made a quiet decision.
If nobody had a practical plan, she would try to create one.$text$,
$translation$عندما وصلت مايا إلى النور، بدت القرية أصغر مما تتذكر.
كان النهر لا يزال يلتف حول الحقول، لكن الجسر الخشبي القديم اختفى بعد عاصفة شتوية.
ومن دون الجسر، كان على سكان الضفة الشرقية أن يسافروا اثني عشر كيلومترًا للوصول إلى المدرسة والسوق والمركز الصحي.
كانت مايا قد عادت إلى المنزل لقضاء الصيف لأن جدتها كانت مريضة، لكنها سرعان ما فهمت أن الجسر المفقود يؤثر في الجميع.
في العشاء، قال جدها: «لقد طلبنا المساعدة من المجلس، لكنهم يعتقدون أن بناء جسر جديد سيكلف كثيرًا».
نظرت مايا عبر الحديقة المظلمة واتخذت قرارًا هادئًا.
إذا لم يكن لدى أحد خطة عملية، فسوف تحاول أن تضع واحدة.$translation$),
  (v_novel_id, 'Chapter 2: A Difficult Meeting', 2,
$text$The next morning, Maya visited the village council with a notebook full of questions.
The council members listened politely, but most of them seemed tired of promises that had never become real projects.
One member explained that engineers had already inspected the river, while another warned that the current became dangerous in spring.
Maya did not pretend to know everything, so she asked whether students could collect information from the families who used the bridge.
The oldest member smiled and said that good questions were often the beginning of good solutions.
Before she left, he gave her a folder of old maps.
The maps showed that the bridge had once connected more than two hundred families.
Maya realized that she was not only studying a problem; she was studying the history of her own community.$text$,
$translation$في صباح اليوم التالي، زارت مايا مجلس القرية ومعها دفتر مليء بالأسئلة.
استمع أعضاء المجلس بأدب، لكن معظمهم بدوا متعبين من الوعود التي لم تتحول قط إلى مشروعات حقيقية.
أوضح أحد الأعضاء أن المهندسين فحصوا النهر بالفعل، بينما حذر عضو آخر من أن التيار يصبح خطيرًا في الربيع.
لم تتظاهر مايا بأنها تعرف كل شيء، لذلك سألت عما إذا كان الطلاب يستطيعون جمع معلومات من العائلات التي كانت تستخدم الجسر.
ابتسم أكبر الأعضاء سنًا وقال إن الأسئلة الجيدة غالبًا ما تكون بداية الحلول الجيدة.
قبل أن تغادر، أعطاها ملفًا من الخرائط القديمة.
أظهرت الخرائط أن الجسر كان قد ربط أكثر من مئتي عائلة.
أدركت مايا أنها لا تدرس مشكلة فحسب؛ بل تدرس تاريخ مجتمعها نفسه.$translation$),
  (v_novel_id, 'Chapter 3: The Notebook', 3,
$text$Maya invited five teenagers to join her research team.
At first, they were uncertain because they expected boring work, but she divided the tasks fairly and allowed everyone to choose a role.
Salma interviewed farmers, Karim measured the distance to the nearest road, and Youssef photographed the damaged riverbanks.
Maya created a simple table for their results and taught the group how to compare evidence instead of repeating opinions.
During the interviews, an elderly farmer told Salma that his grandchildren had stopped visiting because the journey was too long.
Another woman said that she had missed a medical appointment during the last flood.
The team began to understand that the bridge was not merely a structure made of wood and metal.
It represented access, safety, and the right to participate in village life.$text$,
$translation$دعت مايا خمسة مراهقين للانضمام إلى فريق بحثها.
في البداية، كانوا غير متأكدين لأنهم توقعوا عملًا مملًا، لكنها قسمت المهام بعدل وسمحت للجميع باختيار دور.
أجرت سلمى مقابلات مع المزارعين، وقاس كريم المسافة إلى أقرب طريق، وصور يوسف ضفاف النهر المتضررة.
أنشأت مايا جدولًا بسيطًا لنتائجهم وعلمت المجموعة كيف تقارن الأدلة بدلًا من تكرار الآراء.
خلال المقابلات، أخبر مزارع مسن سلمى أن أحفاده توقفوا عن الزيارة لأن الرحلة طويلة جدًا.
وقالت امرأة أخرى إنها فاتتها زيارة طبية خلال الفيضان الأخير.
بدأ الفريق يفهم أن الجسر لم يكن مجرد هيكل مصنوع من الخشب والمعدن.
لقد كان يمثل الوصول والأمان والحق في المشاركة في حياة القرية.$translation$),
  (v_novel_id, 'Chapter 4: Two Different Ideas', 4,
$text$When the team presented its first report, the meeting became unexpectedly tense.
Some residents wanted a wide concrete bridge for cars, while others preferred a narrow wooden bridge that could be built quickly by local workers.
The two groups began to speak as if they were enemies.
Maya asked them to list the advantages and disadvantages of both ideas.
A concrete bridge would last longer, but it would require a large budget and outside contractors.
A wooden bridge would be cheaper, but it might need regular repairs.
After a long discussion, the residents agreed to ask an engineer for an honest estimate instead of choosing from fear or pride.
Maya learned that disagreement was not always a wall.
Sometimes, if people listened carefully, it could become a door to a better decision.$text$,
$translation$عندما قدم الفريق تقريره الأول، أصبح الاجتماع متوترًا بشكل غير متوقع.
أراد بعض السكان جسرًا خرسانيًا واسعًا للسيارات، بينما فضل آخرون جسرًا خشبيًا ضيقًا يمكن للعمال المحليين بناؤه بسرعة.
بدأت المجموعتان تتحدثان وكأنهما عدوان.
طلبت مايا منهما أن تسجلا مزايا وعيوب الفكرتين.
سيعيش الجسر الخرساني مدة أطول، لكنه سيحتاج إلى ميزانية كبيرة ومقاولين من خارج القرية.
أما الجسر الخشبي فسيكون أرخص، لكنه قد يحتاج إلى إصلاحات منتظمة.
بعد نقاش طويل، وافق السكان على طلب تقدير صادق من مهندس بدلًا من الاختيار بدافع الخوف أو الكبرياء.
تعلمت مايا أن الاختلاف ليس دائمًا جدارًا.
ففي بعض الأحيان، إذا استمع الناس بعناية، يمكن أن يتحول إلى باب يقود إلى قرار أفضل.$translation$),
  (v_novel_id, 'Chapter 5: The Unexpected Visitor', 5,
$text$Three days later, an engineer named Daniel arrived from the capital.
He examined the river, studied the old maps, and asked the teenagers to explain their findings.
Daniel was impressed by their careful notes, but he warned them that a safe bridge required more than enthusiasm.
It needed a strong design, trained workers, and a maintenance plan.
He offered to prepare a free proposal if the village could provide volunteers and some local materials.
That evening, Maya read the proposal with her grandfather.
He remembered that the village had once cooperated to repair the school roof after a fire.
“People are not waiting for a perfect leader,” he said.
“They are waiting for someone to show them that cooperation is still possible.”
The words gave Maya courage, but they also made her responsibility clear.$text$,
$translation$بعد ثلاثة أيام، وصل مهندس يُدعى دانيال من العاصمة.
فحص النهر، ودرس الخرائط القديمة، وطلب من المراهقين أن يشرحوا نتائجهم.
أُعجب دانيال بملاحظاتهم الدقيقة، لكنه حذرهم من أن الجسر الآمن يحتاج إلى أكثر من الحماس.
إنه يحتاج إلى تصميم قوي، وعمال مدربين، وخطة صيانة.
عرض أن يعد اقتراحًا مجانيًا إذا استطاعت القرية توفير متطوعين وبعض المواد المحلية.
في ذلك المساء، قرأت مايا الاقتراح مع جدها.
تذكر أن القرية تعاونت ذات مرة لإصلاح سقف المدرسة بعد حريق.
قال: «الناس لا ينتظرون قائدًا مثاليًا».
«إنهم ينتظرون شخصًا يريهم أن التعاون لا يزال ممكنًا».
منحت الكلمات مايا شجاعة، لكنها أوضحت لها مسؤوليتها أيضًا.$translation$),
  (v_novel_id, 'Chapter 6: The Storm', 6,
$text$The work began on a bright Monday, but the weather changed before noon.
Dark clouds gathered above the river, and the wind pushed dust across the construction area.
Daniel ordered everyone to move the tools to higher ground.
For several hours, heavy rain filled the river and damaged part of the temporary path.
Nobody was hurt, yet the volunteers felt discouraged when they saw the water carrying away their careful preparations.
Maya wanted to cry, but Salma reminded her that a delay was not the same as a failure.
The next day, the team reviewed its plan and identified a weak point near the eastern bank.
They strengthened that area before continuing.
The storm had taken time from them, but it had also revealed a danger that could have caused a serious accident later.$text$,
$translation$بدأ العمل في يوم اثنين مشمس، لكن الطقس تغير قبل الظهر.
تجمعت السحب الداكنة فوق النهر، ودفع الريح الغبار عبر منطقة البناء.
أمر دانيال الجميع بنقل الأدوات إلى أرض أعلى.
لساعات عدة، ملأ المطر الغزير النهر وأتلف جزءًا من الطريق المؤقت.
لم يُصب أحد بأذى، لكن المتطوعين شعروا بالإحباط عندما رأوا المياه تجرف استعداداتهم الدقيقة.
أرادت مايا أن تبكي، لكن سلمى ذكّرتها بأن التأخير ليس الفشل نفسه.
في اليوم التالي، راجع الفريق خطته وحدد نقطة ضعيفة بالقرب من الضفة الشرقية.
قووا تلك المنطقة قبل مواصلة العمل.
لقد سرقت العاصفة وقتًا منهم، لكنها كشفت أيضًا عن خطر كان يمكن أن يسبب حادثًا خطيرًا في وقت لاحق.$translation$),
  (v_novel_id, 'Chapter 7: The Opening', 7,
$text$After six weeks, the bridge was ready for its first inspection.
It was not luxurious, and it could not carry heavy trucks, but it was stable, accessible, and strong enough for people, bicycles, and small carts.
The council organized an opening ceremony beside the river.
Children carried paper flags, farmers brought food, and the students displayed photographs of the project.
The oldest council member thanked Maya and then corrected himself.
He said that no single person had built the bridge.
The bridge belonged to every person who had contributed an hour, a tool, an idea, or a word of encouragement.
When Maya crossed to the eastern bank, she saw her grandmother waiting there with a small blue scarf.
For the first time, the distance between the two sides felt smaller than the river itself.$text$,
$translation$بعد ستة أسابيع، أصبح الجسر جاهزًا لأول فحص.
لم يكن فاخرًا، ولم يكن يستطيع حمل الشاحنات الثقيلة، لكنه كان ثابتًا وسهل الاستخدام وقويًا بما يكفي للناس والدراجات والعربات الصغيرة.
نظم المجلس حفل افتتاح بجانب النهر.
حمل الأطفال أعلامًا ورقية، وأحضر المزارعون الطعام، وعرض الطلاب صورًا للمشروع.
شكر أكبر أعضاء المجلس مايا ثم صحح كلامه.
قال إن شخصًا واحدًا لم يبنِ الجسر.
كان الجسر ملكًا لكل شخص ساهم بساعة أو أداة أو فكرة أو كلمة تشجيع.
عندما عبرت مايا إلى الضفة الشرقية، رأت جدتها تنتظرها وهي ترتدي وشاحًا أزرق صغيرًا.
ولأول مرة، بدت المسافة بين الضفتين أصغر من النهر نفسه.$translation$),
  (v_novel_id, 'Chapter 8: More Than a Bridge', 8,
$text$At the end of the summer, Maya returned to university with a different understanding of education.
She had believed that learning meant collecting information and passing examinations.
Now she knew that knowledge became powerful when it helped people notice a problem, discuss it respectfully, and act together.
The village still faced difficulties, including limited jobs and unreliable electricity.
However, the residents had created a committee to protect the bridge and plan future improvements.
Maya promised to return during the next holiday.
She also promised to teach the younger students how to record their ideas and test practical solutions.
On the train, she opened her notebook and wrote the title of her university project: “The Bridge Between Us.”
Under the title, she added one sentence: A community changes when ordinary people decide that their actions matter.$text$,
$translation$في نهاية الصيف، عادت مايا إلى الجامعة بفهم مختلف للتعليم.
كانت تعتقد أن التعلم يعني جمع المعلومات واجتياز الامتحانات.
أما الآن، فقد عرفت أن المعرفة تصبح قوية عندما تساعد الناس على ملاحظة مشكلة ومناقشتها باحترام والعمل معًا.
كانت القرية لا تزال تواجه صعوبات، منها قلة الوظائف وعدم انتظام الكهرباء.
ومع ذلك، أنشأ السكان لجنة لحماية الجسر والتخطيط لتحسينات مستقبلية.
وعدت مايا بالعودة خلال العطلة القادمة.
كما وعدت أن تعلم الطلاب الأصغر سنًا كيف يسجلون أفكارهم ويختبرون الحلول العملية.
في القطار، فتحت دفترها وكتبت عنوان مشروعها الجامعي: «الجسر بيننا».
وتحت العنوان أضافت جملة واحدة: يتغير المجتمع عندما يقرر الناس العاديون أن أفعالهم مهمة.$translation$);

  insert into public.novel_words
    (novel_id, word, arabic_meaning, context_meaning, transcription)
  values
    (v_novel_id, 'arrive', 'يصل', 'يأتي إلى مكان', '/əˈraɪv/'),
    (v_novel_id, 'curve', 'ينحني / يلتف', 'يتخذ شكلًا غير مستقيم', '/kɜːrv/'),
    (v_novel_id, 'disappear', 'يختفي', 'لا يعود ظاهرًا', '/ˌdɪsəˈpɪr/'),
    (v_novel_id, 'affect', 'يؤثر في', 'يغير حالة شخص أو شيء', '/əˈfekt/'),
    (v_novel_id, 'council', 'مجلس', 'مجموعة مسؤولة عن اتخاذ القرارات', '/ˈkaʊnsəl/'),
    (v_novel_id, 'practical', 'عملي', 'مفيد وقابل للتطبيق', '/ˈpræktɪkəl/'),
    (v_novel_id, 'promise', 'وعد', 'كلام يلتزم فيه الشخص بفعل شيء', '/ˈprɑːmɪs/'),
    (v_novel_id, 'inspect', 'يفحص', 'ينظر بعناية للتأكد من الحالة', '/ɪnˈspekt/'),
    (v_novel_id, 'current', 'تيار', 'حركة الماء في اتجاه معين', '/ˈkɜːrənt/'),
    (v_novel_id, 'uncertain', 'غير متأكد', 'لا يعرف ماذا يصدق أو يفعل', '/ʌnˈsɜːrtən/'),
    (v_novel_id, 'fairly', 'بعدل', 'بطريقة متساوية ومنصفة', '/ˈferli/'),
    (v_novel_id, 'role', 'دور', 'المهمة التي يؤديها الشخص', '/roʊl/'),
    (v_novel_id, 'interview', 'يجري مقابلة', 'يسأل شخصًا للحصول على معلومات', '/ˈɪntərvjuː/'),
    (v_novel_id, 'measure', 'يقيس', 'يحدد الطول أو المسافة أو الكمية', '/ˈmeʒər/'),
    (v_novel_id, 'evidence', 'دليل', 'معلومات تثبت أو تدعم فكرة', '/ˈevɪdəns/'),
    (v_novel_id, 'elderly', 'مسن', 'كبير في السن', '/ˈeldərli/'),
    (v_novel_id, 'ill', 'مريض', 'يعاني من مرض أو اعتلال صحي', '/ɪl/'),
    (v_novel_id, 'represent', 'يمثل', 'يعبر عن معنى أو فكرة', '/ˌreprɪˈzent/'),
    (v_novel_id, 'structure', 'هيكل / بنية', 'شيء مبني من أجزاء مترابطة', '/ˈstrʌktʃər/'),
    (v_novel_id, 'resident', 'ساكن', 'شخص يعيش في مكان', '/ˈrezɪdənt/'),
    (v_novel_id, 'concrete', 'خرسانة / خرساني', 'مادة بناء قوية', '/ˈkɑːnkriːt/'),
    (v_novel_id, 'narrow', 'ضيق', 'ليس واسعًا', '/ˈnæroʊ/'),
    (v_novel_id, 'advantage', 'ميزة', 'شيء مفيد أو إيجابي', '/ədˈvæntɪdʒ/'),
    (v_novel_id, 'disadvantage', 'عيب', 'شيء يسبب صعوبة أو ضررًا', '/ˌdɪsədˈvæntɪdʒ/'),
    (v_novel_id, 'budget', 'ميزانية', 'مبلغ متاح للإنفاق', '/ˈbʌdʒɪt/'),
    (v_novel_id, 'contractor', 'مقاول', 'شخص أو شركة تنفذ أعمال البناء', '/kənˈtræktər/'),
    (v_novel_id, 'repair', 'إصلاح', 'إعادة شيء إلى حالته الجيدة', '/rɪˈper/'),
    (v_novel_id, 'disagreement', 'اختلاف', 'عدم الاتفاق في الرأي', '/ˌdɪsəˈɡriːmənt/'),
    (v_novel_id, 'engineer', 'مهندس', 'متخصص في تصميم وبناء الأشياء', '/ˌendʒɪˈnɪr/'),
    (v_novel_id, 'enthusiasm', 'حماس', 'طاقة واهتمام قويان', '/ɪnˈθuːziæzəm/'),
    (v_novel_id, 'maintenance', 'صيانة', 'العناية بشيء حتى يبقى صالحًا', '/ˈmeɪntənəns/'),
    (v_novel_id, 'volunteer', 'متطوع', 'شخص يعمل دون أجر لمساعدة الآخرين', '/ˌvɑːlənˈtɪr/'),
    (v_novel_id, 'cooperation', 'تعاون', 'عمل الناس معًا لتحقيق هدف', '/koʊˌɑːpəˈreɪʃən/'),
    (v_novel_id, 'responsibility', 'مسؤولية', 'واجب يجب القيام به', '/rɪˌspɑːnsəˈbɪləti/'),
    (v_novel_id, 'courage', 'شجاعة', 'القدرة على التصرف رغم الخوف', '/ˈkɜːrɪdʒ/'),
    (v_novel_id, 'discouraged', 'محبط', 'فاقد للحماس أو الأمل', '/dɪsˈkɜːrɪdʒd/'),
    (v_novel_id, 'temporary', 'مؤقت', 'يستمر لفترة قصيرة', '/ˈtempəreri/'),
    (v_novel_id, 'identify', 'يحدد', 'يتعرف إلى شيء أو مشكلة', '/aɪˈdentɪfaɪ/'),
    (v_novel_id, 'delay', 'تأخير', 'حدوث شيء في وقت متأخر', '/dɪˈleɪ/'),
    (v_novel_id, 'failure', 'فشل', 'عدم تحقيق النتيجة المطلوبة', '/ˈfeɪljər/'),
    (v_novel_id, 'stable', 'ثابت', 'آمن ولا يتحرك بسهولة', '/ˈsteɪbəl/'),
    (v_novel_id, 'accessible', 'سهل الوصول إليه', 'يمكن الوصول إليه أو استخدامه', '/əkˈsesəbəl/'),
    (v_novel_id, 'contribute', 'يساهم', 'يعطي وقتًا أو مالًا أو فكرة للمساعدة', '/kənˈtrɪbjuːt/'),
    (v_novel_id, 'encouragement', 'تشجيع', 'كلمات أو أفعال تمنح الأمل', '/ɪnˈkɜːrɪdʒmənt/'),
    (v_novel_id, 'community', 'مجتمع محلي', 'مجموعة أشخاص يعيشون معًا', '/kəˈmjuːnəti/'),
    (v_novel_id, 'knowledge', 'معرفة', 'معلومات وفهم اكتسبهما الشخص', '/ˈnɑːlɪdʒ/'),
    (v_novel_id, 'powerful', 'قوي / مؤثر', 'له تأثير كبير', '/ˈpaʊərfəl/'),
    (v_novel_id, 'respectfully', 'باحترام', 'بطريقة تظهر التقدير للآخرين', '/rɪˈspektfəli/'),
    (v_novel_id, 'reliable', 'موثوق', 'يمكن الاعتماد عليه', '/rɪˈlaɪəbəl/'),
    (v_novel_id, 'committee', 'لجنة', 'مجموعة منظمة لمهمة محددة', '/kəˈmɪti/'),
    (v_novel_id, 'improvement', 'تحسين', 'تغيير يجعل الشيء أفضل', '/ɪmˈpruːvmənt/'),
    (v_novel_id, 'ordinary', 'عادي', 'ليس خاصًا أو استثنائيًا', '/ˈɔːrdəneri/'),
    (v_novel_id, 'matter', 'يهم', 'يكون ذا أهمية', '/ˈmætər/')
  on conflict (novel_id, word) do update set
    arabic_meaning = excluded.arabic_meaning,
    context_meaning = excluded.context_meaning,
    transcription = excluded.transcription;

  if to_regclass('public.novels') is not null then
    update public.novels n
    set word_dictionary = coalesce(words.dictionary, '{}'::jsonb)
    from (
      select novel_id,
        jsonb_object_agg(lower(word), jsonb_build_object(
          'word', word,
          'arabic_meaning', arabic_meaning,
          'context_meaning', context_meaning,
          'transcription', transcription
        )) as dictionary
      from public.novel_words
      where novel_id = v_novel_id
      group by novel_id
    ) words
    where n.id = words.novel_id;
  end if;
end $$;
