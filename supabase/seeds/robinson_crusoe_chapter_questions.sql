-- Run after robinson_crusoe.sql and the novel_chapter_questions migration.
-- Adds three English reading-comprehension questions for each of the 20 chapters.
do $q360$
begin
  if (
    select count(*)
    from public.novels n
    join public.novel_chapters c on c.novel_id = n.id
    where n.id = (
      select target.id
      from public.novels target
      where target.title = 'Robinson Crusoe'
        and target.is_published
      order by target.created_at, target.id
      limit 1
    )
  ) <> 20 then
    raise exception
      'Robinson Crusoe must be published with all 20 chapters before loading questions';
  end if;
end
$q360$;

create unique index if not exists novel_chapter_questions_chapter_order_unique
  on public.novel_chapter_questions (chapter_id, sort_order);

with question_seed(
  chapter_order, sort_order, question, options, correct_index, explanation,
  evidence_text
) as (
  values
    (1, 1, 'In which city was Robinson born?',
      jsonb_build_array('York', 'London', 'Bristol', 'Bremen'), 0,
      'ANSWER_AR: يورك | EXPLANATION_AR: يذكر الراوي مدينة يورك عند تعريفه بنفسه. | EXPLANATION_EN: The narrator names York when introducing himself.',
      'city of York'),
    (1, 2, 'What kind of life does Robinson’s father recommend?',
      jsonb_build_array('A balanced middle course with fewer extremes', 'A life of constant travel and danger', 'Leaving home to seek fame', 'Pursuing wealth at any cost'), 0,
      'ANSWER_AR: حياة متوازنة بعيدة عن التطرف والمخاطر | EXPLANATION_AR: يرى الأب أن الاعتدال أقل تعرضًا للمصائب من حياة الترف أو الفقر الشديد. | EXPLANATION_EN: His father argues that a moderate life is less exposed to hardship than either extreme.',
      'middle station had the fewest disasters'),
    (1, 3, 'What most strongly drives Robinson to travel despite his family’s warnings?',
      jsonb_build_array('His restless desire for adventure', 'A mission given to him by his father', 'A search for a missing brother', 'The need to recover from an illness'), 0,
      'ANSWER_AR: رغبته الجامحة في الترحال والمغامرة | EXPLANATION_AR: يعترف روبنسون بأن أفكاره عن الترحال جعلته يصم أذنه عن النصيحة. | EXPLANATION_EN: Robinson admits that his restless ideas made him deaf to good advice.',
      'rambling thoughts'),

    (2, 1, 'What happens to Robinson before he escapes?',
      jsonb_build_array('A Turkish rover captures him and takes him prisoner', 'A storm wrecks his ship', 'He becomes a farmer in Brazil', 'He returns to York with his family'), 0,
      'ANSWER_AR: تأسره سفينة قرصنة تركية وتقتاده أسيرًا | EXPLANATION_AR: تهاجم سفينة سالي سفينة روبنسون، ثم يُنقل هو ورفاقه إلى سالي أسرى. | EXPLANATION_EN: A Turkish rover attacks Robinson’s ship, and he is carried prisoner to Sallee.',
      'Turkish rover'),
    (2, 2, 'Who accompanies Robinson during his escape?',
      jsonb_build_array('Xury', 'Friday', 'The English captain', 'The Spaniard'), 0,
      'ANSWER_AR: زوري | EXPLANATION_AR: يتعاون زوري مع روبنسون ويظل معه خلال رحلة الهرب. | EXPLANATION_EN: Xury cooperates with Robinson and stays with him during the escape.',
      'Xury'),
    (2, 3, 'Where is the vessel Robinson boards bound?',
      jsonb_build_array('The African coast and Guinea', 'Brazil', 'India', 'England'), 0,
      'ANSWER_AR: ساحل أفريقيا وغينيا | EXPLANATION_AR: يذكر الراوي أن السفينة متجهة إلى ساحل أفريقيا في رحلة إلى غينيا. | EXPLANATION_EN: The narrator says the vessel is bound for the African coast on a Guinea voyage.',
      'coast of Africa'),

    (3, 1, 'Why does Robinson reach the island alone?',
      jsonb_build_array('A storm wrecks the ship and the crew drowns', 'The captain abandons him at a port', 'He escapes from captivity with Xury', 'He chooses to settle on the island'), 0,
      'ANSWER_AR: تحطمت السفينة في العاصفة وغرق الطاقم | EXPLANATION_AR: ينجو روبنسون من تحطم السفينة بينما يغرق بقية أفراد الطاقم. | EXPLANATION_EN: Robinson survives the shipwreck while the rest of the crew is lost.',
      'storm'),
    (3, 2, 'What does Robinson need most after reaching land?',
      jsonb_build_array('Safe shelter and supplies for survival', 'A road to a nearby city', 'Only the ship’s gold', 'A way back to Sallee'), 0,
      'ANSWER_AR: مأوى آمن ومؤونة للبقاء | EXPLANATION_AR: بعد الغرق، يحتاج إلى مكان يحميه وإلى الطعام والأدوات اللازمة للحياة. | EXPLANATION_EN: After the wreck, he needs protection and basic supplies to stay alive.',
      'shore'),
    (3, 3, 'Which description best fits Robinson at the end of the chapter?',
      jsonb_build_array('An exhausted survivor facing isolation', 'A wealthy traveler preparing to return home', 'A prisoner waiting to be released', 'A captain leading his crew to Brazil'), 0,
      'ANSWER_AR: ناجٍ مرهق يواجه العزلة | EXPLANATION_AR: يصل روبنسون إلى الجزيرة وحده بعد الغرق، ويكون منهكًا من الرحلة. | EXPLANATION_EN: Robinson reaches the island alone after the wreck, exhausted by the ordeal.',
      'sleep'),

    (4, 1, 'How does Robinson obtain many of his first tools and supplies?',
      jsonb_build_array('He returns to the wreck and salvages what he can', 'He grows them as soon as he arrives', 'He buys them from islanders', 'The Portuguese captain sends them'), 0,
      'ANSWER_AR: يعود إلى الحطام وينقذ ما يستطيع من السفينة | EXPLANATION_AR: يستخرج روبنسون الأدوات والمؤن من السفينة قبل أن يصبح الوصول إليها مستحيلًا. | EXPLANATION_EN: He salvages tools and supplies from the wreck before it becomes unreachable.',
      'ship'),
    (4, 2, 'What priority is shown by building shelter and storing provisions?',
      jsonb_build_array('Creating safety and a plan for survival', 'Preparing a feast for the crew', 'Searching for buried treasure', 'Repairing a large ship immediately'), 0,
      'ANSWER_AR: تأمين مكان آمن وخطة للبقاء | EXPLANATION_AR: يركز روبنسون أولًا على الحماية وتدبير احتياجاته اليومية. | EXPLANATION_EN: Robinson first focuses on protection and meeting his daily needs.',
      'provisions'),
    (4, 3, 'Which quality helps Robinson most during his first weeks?',
      jsonb_build_array('Practical planning and using available resources', 'Waiting for help without working', 'Leaving supplies on the beach', 'Avoiding the tools he has salvaged'), 0,
      'ANSWER_AR: التخطيط العملي واستثمار الموارد المتاحة | EXPLANATION_AR: يعتمد بقاؤه على العمل والاستفادة من الأشياء التي أنقذها من السفينة. | EXPLANATION_EN: His survival depends on work and making use of what he saved from the ship.',
      'ship'),

    (5, 1, 'Why does Robinson begin keeping a journal?',
      jsonb_build_array('To record events and organize his thoughts', 'To send daily letters to England', 'To list the surviving sailors', 'To draw a map of the ship'), 0,
      'ANSWER_AR: لتسجيل الأحداث وتنظيم أفكاره | EXPLANATION_AR: يستخدم روبنسون يومياته لتسجيل ما يحدث ومراجعة تفاصيل حياته الجديدة. | EXPLANATION_EN: Robinson records events and keeps track of the details of his new life.',
      'journal'),
    (5, 2, 'What name does Robinson give the island in his journal?',
      jsonb_build_array('The Island of Despair', 'The Island of Hope', 'Xury’s Island', 'York Island'), 0,
      'ANSWER_AR: جزيرة اليأس | EXPLANATION_AR: يعكس الاسم شعور روبنسون باليأس في بداية عزلته. | EXPLANATION_EN: The name reflects Robinson’s despair at the beginning of his isolation.',
      'Island of Despair'),
    (5, 3, 'What does Robinson’s record-keeping and collecting reveal?',
      jsonb_build_array('He is trying to restore order amid uncertainty', 'He refuses to plan for the future', 'He expects rescue the next day', 'He is focused on trading on the island'), 0,
      'ANSWER_AR: يحاول استعادة النظام وسط الفوضى | EXPLANATION_AR: يساعده تسجيل الأيام وتنظيم الأشياء على التعامل مع حياة جديدة ومجهولة. | EXPLANATION_EN: Recording dates and organizing supplies help him manage an unfamiliar life.',
      'September 30, 1659'),

    (6, 1, 'What does Robinson experience in this chapter?',
      jsonb_build_array('A serious illness that makes him reflect', 'A journey to England', 'His first meeting with Friday', 'Taking a ship back from mutineers'), 0,
      'ANSWER_AR: مرض شديد يدفعه إلى مراجعة نفسه | EXPLANATION_AR: يمر روبنسون بالمرض ويبدأ التفكير في حاله وقراراته. | EXPLANATION_EN: Robinson becomes ill and begins to examine his condition and choices.',
      'ill'),
    (6, 2, 'What gives Robinson spiritual support during his crisis?',
      jsonb_build_array('Reading the Bible and praying', 'Letters from his father', 'A conversation with the English captain', 'Celebrating the harvest'), 0,
      'ANSWER_AR: قراءة الكتاب المقدس والصلاة | EXPLANATION_AR: تدفعه أزمته إلى قراءة الكتاب المقدس والتفكير في إيمانه. | EXPLANATION_EN: His crisis leads him to read the Bible and reflect on his faith.',
      'Bible'),
    (6, 3, 'How does Robinson’s outlook begin to change after his ordeal?',
      jsonb_build_array('He sees survival and remaining resources as reasons for gratitude', 'He decides to take risks without thinking', 'He loses interest in daily life', 'He believes work is useless'), 0,
      'ANSWER_AR: يرى في نجاته وما بقي لديه أسبابًا للامتنان | EXPLANATION_AR: يقارن روبنسون ما فقده بما بقي له، فيتحول من اليأس إلى الامتنان. | EXPLANATION_EN: He compares what he has lost with what remains and moves from despair toward gratitude.',
      'thankful'),

    (7, 1, 'Which two crops does Robinson learn to grow?',
      jsonb_build_array('Barley and rice', 'Wheat and corn', 'Grapes and olives', 'Apples and potatoes'), 0,
      'ANSWER_AR: الشعير والأرز | EXPLANATION_AR: يذكر النص أن روبنسون يزرع الشعير والأرز. | EXPLANATION_EN: The chapter names barley and rice as the crops Robinson plants.',
      'barley and rice'),
    (7, 2, 'Why is farming important to Robinson?',
      jsonb_build_array('It gives him a renewable food supply beyond hunting', 'It helps him build a faster ship', 'It lets him sell crops in a city', 'It helps him leave the island'), 0,
      'ANSWER_AR: توفر له مصدرًا متجددًا للطعام إلى جانب الصيد | EXPLANATION_AR: تقلل الزراعة اعتماده على موارد قد تنفد وتساعده على تخزين الطعام. | EXPLANATION_EN: Farming reduces his dependence on supplies that may run out and lets him store food.',
      'planting'),
    (7, 3, 'What does Robinson’s farming experience demonstrate?',
      jsonb_build_array('Patience, experimentation, and adapting to nature', 'Instant success without effort', 'Complete dependence on other people', 'A refusal to use tools'), 0,
      'ANSWER_AR: الصبر والتجربة والتكيف مع الطبيعة | EXPLANATION_AR: يتعلم روبنسون من متابعة المواسم ويعدّل عمله مع اكتساب الخبرة. | EXPLANATION_EN: By observing the seasons, Robinson learns and adjusts his methods over time.',
      'ten months'),

    (8, 1, 'Why does Robinson explore other parts of the island?',
      jsonb_build_array('To learn its landscape and resources and assess his position', 'To find a ship for Friday to command', 'To escape the Portuguese captain', 'To abandon his shelter permanently'), 0,
      'ANSWER_AR: لمعرفة تضاريس الجزيرة ومواردها وتقييم موقعه | EXPLANATION_AR: يستكشف روبنسون المكان حتى يفهم ما يوفره وكيف يعيش فيه بأمان. | EXPLANATION_EN: He explores to understand the island’s resources and how to live there safely.',
      'see the whole island'),
    (8, 2, 'What does Robinson’s exploration reveal about his way of thinking?',
      jsonb_build_array('He observes and compares before deciding what to do', 'He ignores the dangers around him', 'He abandons his tools and supplies', 'He leaves every decision to chance'), 0,
      'ANSWER_AR: يلاحظ ويقارن قبل أن يقرر | EXPLANATION_AR: تساعده معاينة المكان على تقدير موارده ومخاطره قبل التخطيط. | EXPLANATION_EN: Examining the island helps him assess its resources and risks before planning.',
      'travel quite across'),
    (8, 3, 'What practical resource does Robinson work on preparing after his exploration?',
      jsonb_build_array('Tools for processing grain into food', 'A new cannon from a ship', 'A road to a city', 'A storehouse for money'), 0,
      'ANSWER_AR: أدوات لمعالجة الحبوب وتحضيرها للطعام | EXPLANATION_AR: يخصص روبنسون وقتًا لصنع الأدوات التي يحتاج إليها لمعالجة محصوله. | EXPLANATION_EN: He makes the tools he needs to process the crops he has grown.',
      'utensils proper'),

    (9, 1, 'What does Robinson try to make from clay?',
      jsonb_build_array('Earthen vessels for keeping dry goods', 'A fast boat', 'A small cannon', 'Iron tools'), 0,
      'ANSWER_AR: أواني فخارية لحفظ الأشياء الجافة | EXPLANATION_AR: يفكر في صنع أوانٍ من الطين لحفظ ما يحتاج إلى أن يبقى جافًا. | EXPLANATION_EN: He wants clay vessels to store things that must be kept dry.',
      'earthen vessels'),
    (9, 2, 'How does Robinson entertain himself while working indoors?',
      jsonb_build_array('He teaches his parrot to speak', 'He writes to his father', 'He makes sails for ships', 'He teaches Xury to read'), 0,
      'ANSWER_AR: يدرب ببغاءه على الكلام | EXPLANATION_AR: يتحدث روبنسون إلى ببغائه ويعلمه أن ينطق اسمه. | EXPLANATION_EN: Robinson talks to his parrot and teaches it to say its name.',
      'teaching him to speak'),
    (9, 3, 'Why can Robinson not use the ship’s boat after it reaches the shore?',
      jsonb_build_array('He cannot repair it and launch it into the water', 'He cannot find wood for an oar', 'The captain takes the boat from him', 'He does not know how to swim'), 0,
      'ANSWER_AR: لا يستطيع إصلاح القارب وإنزاله إلى الماء | EXPLANATION_AR: يوضح الراوي أن القارب بعيد عن الماء، ولا يملك الأيدي اللازمة لإصلاحه وإطلاقه. | EXPLANATION_EN: The boat lies beyond the water, and Robinson lacks the help needed to refit and launch it.',
      'launched her into the water'),

    (10, 1, 'What additional resource does Robinson get from keeping goats?',
      jsonb_build_array('Milk, and later butter and cheese', 'Silk and wool', 'Wood for shipbuilding', 'Money to buy supplies'), 0,
      'ANSWER_AR: الحليب ثم الزبدة والجبن | EXPLANATION_AR: يكتشف روبنسون الحليب، ثم يتعلم بعد محاولات صنع الزبدة والجبن. | EXPLANATION_EN: He discovers the milk and, after experimenting, learns to make butter and cheese.',
      'gallon or two of milk'),
    (10, 2, 'What obstacle does Robinson face with his large canoe?',
      jsonb_build_array('He cannot move it to the water or bring the water to it', 'He has too little food for the voyage', 'Friday refuses to accompany him', 'He needs to repair its sail'), 0,
      'ANSWER_AR: يعجز عن نقل القارب إلى الماء أو نقل الماء إليه | EXPLANATION_AR: صنع روبنسون زورقًا كبيرًا جدًا، فعجز عن إنزاله إلى الماء وتركه درسًا للتخطيط الأفضل. | EXPLANATION_EN: The canoe is too large to launch, so he leaves it as a lesson to plan more carefully.',
      'never being able to bring it into the water'),
    (10, 3, 'What change in Robinson’s outlook appears near the end of the chapter?',
      jsonb_build_array('He finds reasons for gratitude in a life he once thought hopeless', 'He decides that all his work is worthless', 'He loses the ability to reflect', 'He believes the island has no resources'), 0,
      'ANSWER_AR: يجد أسبابًا للامتنان في حياة ظنها ميؤوسًا منها | EXPLANATION_AR: ينتقل روبنسون من التركيز على الحرمان إلى تقدير ما توفر له. | EXPLANATION_EN: Robinson shifts from focusing on deprivation to valuing the provisions he has gained.',
      'praise Him'),

    (11, 1, 'What discovery makes Robinson fear that visitors have come to the island?',
      jsonb_build_array('A human footprint in the sand', 'A new boat near his shelter', 'A letter from his father', 'A herd of goats'), 0,
      'ANSWER_AR: أثر قدم بشرية في الرمل | EXPLANATION_AR: يجد روبنسون أثر قدم لا يستطيع تفسيره على أنه أثر حيوان. | EXPLANATION_EN: Robinson finds a footprint that he cannot explain as an animal’s track.',
      'foot'),
    (11, 2, 'How does Robinson react to the footprint?',
      jsonb_build_array('He becomes more cautious and strengthens his precautions', 'He announces his location to visitors', 'He leaves all his weapons on the beach', 'He sails away without preparation'), 0,
      'ANSWER_AR: يزداد حذرًا ويتخذ تدابير للحماية | EXPLANATION_AR: يدفعه الخوف إلى مراجعة وسائل الدفاع والاستعداد لاحتمال الخطر. | EXPLANATION_EN: Fear leads him to review his defenses and prepare for possible danger.',
      'preservation'),
    (11, 3, 'Why does the footprint frighten Robinson so deeply?',
      jsonb_build_array('After years alone, another person seems like a serious threat', 'He is certain the island contains cities', 'He decides to ignore the footprint', 'He thinks he made the print himself'), 0,
      'ANSWER_AR: لأن احتمال وجود إنسان آخر يصبح مصدر تهديد بعد سنوات العزلة | EXPLANATION_AR: اعتاد روبنسون الاعتقاد أن الجزيرة خالية، لذلك يثير الأثر خوفه. | EXPLANATION_EN: He has long believed the island is uninhabited, so the print alarms him.',
      'mere fear'),

    (12, 1, 'Why does Robinson prepare an additional refuge?',
      jsonb_build_array('To protect himself and his supplies from possible danger', 'To find a road to York', 'To hide the captain’s ship', 'To abandon his crops'), 0,
      'ANSWER_AR: لحماية نفسه ومؤنه من الأخطار المحتملة | EXPLANATION_AR: يدفعه القلق على سلامته ومخزونه إلى تجهيز ملاذ أكثر أمانًا. | EXPLANATION_EN: Concern for his safety and stores leads him to prepare a more secure refuge.',
      'cave'),
    (12, 2, 'Why is Robinson careful to protect his goats?',
      jsonb_build_array('They provide a food supply he does not want to lose', 'They prevent him from farming', 'They let him buy a ship', 'They tell him when the captain will arrive'), 0,
      'ANSWER_AR: لأنها توفر له مصدرًا للطعام لا يريد خسارته | EXPLANATION_AR: أصبح القطيع موردًا مهمًا، لذلك يقلق روبنسون من فقدانه. | EXPLANATION_EN: The herd has become an important resource, so Robinson is concerned about losing it.',
      'herd of goats'),
    (12, 3, 'Which description best summarizes Robinson’s response to danger?',
      jsonb_build_array('He combines caution with organized work to protect what he has built', 'He leaves his provisions exposed', 'He faces every danger without thinking', 'He stops watching the island'), 0,
      'ANSWER_AR: يجمع بين الحذر والعمل المنظم لحماية ما بناه | EXPLANATION_AR: يحاول روبنسون تجنب الخطر مع الحفاظ على مأواه وموارده. | EXPLANATION_EN: He tries to avoid danger while protecting his shelter and resources.',
      'gunpowder'),

    (13, 1, 'What does Robinson discover near the shore?',
      jsonb_build_array('The wreck of a Spanish ship', 'An English harbor', 'His parents’ house', 'The Portuguese captain’s ship'), 0,
      'ANSWER_AR: حطام سفينة إسبانية | EXPLANATION_AR: يصف الراوي سفينة عالقة بين صخرتين ويذكر أن بناءها إسباني. | EXPLANATION_EN: The narrator describes a ship trapped between rocks and identifies it as Spanish.',
      'was Spanish'),
    (13, 2, 'How does Robinson regard the money he finds on the ship?',
      jsonb_build_array('It is of little use on the island, though he keeps it', 'It is more important than food and water', 'It can take him straight to England', 'He trades it with islanders'), 0,
      'ANSWER_AR: قليل النفع في الجزيرة رغم احتفاظه به | EXPLANATION_AR: يفهم روبنسون أن المال لا يلبي احتياجاته اليومية مثل الطعام والأدوات. | EXPLANATION_EN: He realizes money cannot meet his daily needs as food and tools can.',
      'money'),
    (13, 3, 'What idea is shown by Robinson’s attitude toward money?',
      jsonb_build_array('An object’s value depends on a person’s needs and situation', 'Gold is the most useful resource everywhere', 'Survival requires no tools', 'Wealth always guarantees safety'), 0,
      'ANSWER_AR: قيمة الشيء تعتمد على حاجة الإنسان وظروفه | EXPLANATION_AR: في العزلة، تصبح المؤن والأدوات أنفع لروبنسون من المال. | EXPLANATION_EN: In isolation, provisions and tools are more useful to Robinson than money.',
      'gold'),

    (14, 1, 'Whom does Robinson rescue and make his companion?',
      jsonb_build_array('Friday', 'Xury', 'Will Atkins', 'The English captain'), 0,
      'ANSWER_AR: فرايداي | EXPLANATION_AR: ينقذ روبنسون أسيرًا من الخطر، وتبدأ بينهما صحبة جديدة. | EXPLANATION_EN: Robinson saves a prisoner from danger, and a new companionship begins.',
      'Friday'),
    (14, 2, 'Why does Robinson name his companion Friday?',
      jsonb_build_array('He rescues him on a Friday', 'It is Robinson’s father’s name', 'Friday chooses it before they meet', 'It is the name of the ship'), 0,
      'ANSWER_AR: لأنه أنقذه يوم الجمعة | EXPLANATION_AR: يربط روبنسون اسم رفيقه بيوم لقائهما وإنقاذه. | EXPLANATION_EN: Robinson links his companion’s name to the day they meet and he is rescued.',
      'Friday'),
    (14, 3, 'What is the most important change in Robinson’s life after this meeting?',
      jsonb_build_array('He is no longer completely alone and has someone to talk with', 'He loses his shelter and supplies', 'He returns to England at once', 'He stops working on the island'), 0,
      'ANSWER_AR: لم يعد وحيدًا تمامًا وأصبح له رفيق يتحدث معه | EXPLANATION_AR: ينهي وجود فرايداي جانبًا من عزلة روبنسون الطويلة ويغير حياته اليومية. | EXPLANATION_EN: Friday’s presence ends Robinson’s human isolation and changes his daily life.',
      'talk to him'),

    (15, 1, 'Which skill does Robinson help Friday develop?',
      jsonb_build_array('Understanding and speaking English', 'Commanding an English ship', 'Writing a journal in Latin', 'Trading in Brazil'), 0,
      'ANSWER_AR: فهم الإنجليزية والتواصل بها | EXPLANATION_AR: يبدأ روبنسون بتعليم فرايداي كلمات تساعدهما على التفاهم. | EXPLANATION_EN: Robinson begins teaching Friday words that help them communicate.',
      'speak'),
    (15, 2, 'How does Friday behave toward Robinson?',
      jsonb_build_array('He is curious, learns quickly, and takes part in daily life', 'He refuses all cooperation', 'He cannot learn anything', 'He only thinks about leaving alone'), 0,
      'ANSWER_AR: فضولي وسريع التعلم ويشارك في الحياة اليومية | EXPLANATION_AR: يستجيب فرايداي للتعلم ويشارك روبنسون العمل والتفاصيل اليومية. | EXPLANATION_EN: Friday responds to learning and shares work and daily life with Robinson.',
      'Friday'),
    (15, 3, 'What does Friday’s conversation about home reveal?',
      jsonb_build_array('He has family and connections he wants to return to', 'He knows nobody beyond the island', 'He is an English ship captain', 'He has lived with Robinson since childhood'), 0,
      'ANSWER_AR: له أسرة وروابط يريد العودة إليها | EXPLANATION_AR: تكشف أحاديث فرايداي عن أسرته وماضيه ورغبته في العودة إلى وطنه. | EXPLANATION_EN: Friday’s conversations reveal his family, his past, and his wish to return home.',
      'father'),

    (16, 1, 'Which two prisoners do Robinson and Friday rescue?',
      jsonb_build_array('Friday’s father and a Spaniard', 'Robinson’s parents', 'Xury and the Portuguese captain', 'Atkins and the English captain'), 0,
      'ANSWER_AR: والد فرايداي ورجل إسباني | EXPLANATION_AR: تشمل عملية الإنقاذ والد فرايداي ورجلًا إسبانيًا. | EXPLANATION_EN: The rescue includes Friday’s father and a Spanish prisoner.',
      'Spaniard'),
    (16, 2, 'What changes after the two prisoners are freed?',
      jsonb_build_array('The group grows and can cooperate to seek help', 'Robinson loses all his tools', 'Everyone decides to remain separate', 'The ship leaves without a crew'), 0,
      'ANSWER_AR: تكبر المجموعة وتستطيع التعاون لطلب المساعدة | EXPLANATION_AR: يزداد عدد الناجين، ويصبح التخطيط والعمل المشترك ممكنًا. | EXPLANATION_EN: More survivors are together, making joint planning and action possible.',
      'four of us'),
    (16, 3, 'Why is Robinson concerned that Friday may leave?',
      jsonb_build_array('He may be left alone after Friday became his closest companion', 'Friday may take the captain’s ship', 'Friday may sell the crops', 'Friday may refuse to learn English'), 0,
      'ANSWER_AR: يخشى أن يعود إلى الوحدة بعد رحيل رفيقه | EXPLANATION_AR: يكشف قلق روبنسون عن أهمية الصحبة التي وجدها في فرايداي. | EXPLANATION_EN: Robinson’s concern shows how important his new companionship with Friday has become.',
      'Friday'),

    (17, 1, 'What new danger arrives on the island?',
      jsonb_build_array('Mutinous sailors with their captain held prisoner', 'A storm that destroys Robinson’s shelter', 'An army from Portugal', 'A letter ordering Robinson home'), 0,
      'ANSWER_AR: بحارة متمردون يحتجزون قبطانهم | EXPLANATION_AR: يصل البحارة بعد تمردهم على القبطان وتركه في الجزيرة. | EXPLANATION_EN: The sailors have mutinied against their captain and left him on the island.',
      'mutinied'),
    (17, 2, 'Why does Robinson avoid rushing into an unplanned fight?',
      jsonb_build_array('He watches the situation and prepares to rescue the captain', 'He does not know where the island is', 'He has lost all his weapons', 'He has decided to abandon the captain'), 0,
      'ANSWER_AR: يراقب الموقف ويستعد لإنقاذ القبطان | EXPLANATION_AR: يتعامل روبنسون بحذر ويبحث عن فرصة عملية للتدخل. | EXPLANATION_EN: Robinson acts cautiously and looks for a practical chance to intervene.',
      'captain'),
    (17, 3, 'Why is the English captain important to Robinson?',
      jsonb_build_array('His ship may offer a way off the island', 'He sends Robinson back to captivity in Sallee', 'He keeps Robinson from seeing Friday', 'He makes Robinson abandon his supplies'), 0,
      'ANSWER_AR: سفينته قد تفتح طريقًا لمغادرة الجزيرة | EXPLANATION_AR: تمثل السفينة فرصة حقيقية للخروج بعد سنوات طويلة من العزلة. | EXPLANATION_EN: The ship offers a real chance to leave after many years of isolation.',
      'voyage'),

    (18, 1, 'What is the immediate goal of Robinson’s cooperation with the captain?',
      jsonb_build_array('Helping the captain recover his ship from the mutineers', 'Building a new shelter', 'Planting barley and rice', 'Finding a Spanish wreck'), 0,
      'ANSWER_AR: مساعدة القبطان على استعادة سفينته من المتمردين | EXPLANATION_AR: يتعاون روبنسون والقبطان لإنهاء التمرد واستعادة السيطرة على السفينة. | EXPLANATION_EN: Robinson and the captain work together to end the mutiny and regain control of the ship.',
      'ship'),
    (18, 2, 'How does Robinson contribute to the plan’s success?',
      jsonb_build_array('He uses his experience and planning to support the captain', 'He leaves the captain to face them alone', 'He destroys the ship before they arrive', 'He asks the mutineers to lead the group'), 0,
      'ANSWER_AR: يستخدم خبرته وتخطيطه لمساندة القبطان | EXPLANATION_AR: تساعد خبرة روبنسون في تنظيم المواجهة واستعادة السفينة. | EXPLANATION_EN: Robinson’s experience helps organize the confrontation and recover the ship.',
      'captain'),
    (18, 3, 'Why is recovering the ship a turning point for Robinson?',
      jsonb_build_array('It gives him a real opportunity to leave the island', 'It returns him to captivity', 'It prevents him from seeing his family', 'It forces him to destroy his farm'), 0,
      'ANSWER_AR: تمنحه فرصة حقيقية لمغادرة الجزيرة | EXPLANATION_AR: تتيح السفينة الانتقال من النجاة على الجزيرة إلى رحلة العودة. | EXPLANATION_EN: The ship makes it possible to move from surviving on the island to traveling home.',
      'sail'),

    (19, 1, 'What does Robinson do after leaving the island?',
      jsonb_build_array('He returns to England after a long absence', 'He reaches York at the beginning of the story', 'He becomes a prisoner of the mutineers', 'He settles in Sallee'), 0,
      'ANSWER_AR: يعود إلى إنجلترا بعد غياب طويل | EXPLANATION_AR: يتابع الفصل رحلة روبنسون بعد مغادرته الجزيرة وعودته إلى إنجلترا. | EXPLANATION_EN: The chapter follows Robinson’s journey away from the island and back to England.',
      'England'),
    (19, 2, 'What does Robinson’s return reveal about his life?',
      jsonb_build_array('His years of experience continue to shape him', 'He learned nothing on the island', 'Money alone solved every problem', 'He returned exactly as he was before'), 0,
      'ANSWER_AR: تظل سنوات الخبرة مؤثرة في حياته | EXPLANATION_AR: يعود روبنسون حاملًا خبرة طويلة وتغيرًا في نظرته إلى الحياة. | EXPLANATION_EN: Robinson returns with long experience and a changed view of life.',
      'years'),
    (19, 3, 'How does Robinson approach his future after returning?',
      jsonb_build_array('He reorganizes his life and attends to practical matters', 'He refuses to make any decisions', 'He begins a reckless adventure at once', 'He gives away everything he owns'), 0,
      'ANSWER_AR: يعيد ترتيب حياته ويتابع شؤونه العملية | EXPLANATION_AR: بعد العودة، ينظم روبنسون شؤونه وأملاكه ويفكر في الاستقرار. | EXPLANATION_EN: After returning, he organizes his affairs and considers a more settled life.',
      'estate'),

    (20, 1, 'How does Friday deal with the bear?',
      jsonb_build_array('He uses agility and cleverness instead of a direct attack', 'He faces it without moving or planning', 'He abandons his companions and runs away', 'He tries to feed it all their supplies'), 0,
      'ANSWER_AR: يستخدم خفة الحركة والذكاء بدل المواجهة المباشرة | EXPLANATION_AR: يعتمد فرايداي على حيلة وحركة سريعة أثناء تعامله مع الدب. | EXPLANATION_EN: Friday relies on a clever tactic and quick movement when dealing with the bear.',
      'Friday and the bear'),
    (20, 2, 'What does the encounter reveal about Friday?',
      jsonb_build_array('His courage, flexibility, and quick thinking', 'An inability to learn from experience', 'A refusal to help his companions', 'A fear of every animal'), 0,
      'ANSWER_AR: شجاعته ومرونته وسرعة تفكيره | EXPLANATION_AR: يتصرف فرايداي بثقة وذكاء فيحوّل موقفًا مفاجئًا إلى موقف يمكن السيطرة عليه. | EXPLANATION_EN: Friday acts confidently and cleverly, turning a surprising situation into one he can manage.',
      'surprising manner'),
    (20, 3, 'What does the ending suggest about Robinson’s adventures?',
      jsonb_build_array('His island story ends, but further adventures follow', 'Everything that happened was a dream', 'He never leaves the island', 'Friday is the narrator'), 0,
      'ANSWER_AR: تنتهي حكاية الجزيرة وتستمر مغامراته لاحقًا | EXPLANATION_AR: يلمح الراوي إلى مغامرات جديدة في جزء لاحق من حكايته. | EXPLANATION_EN: The narrator points to further adventures in a later part of the story.',
      'Second Part of my Story')
),
novel_target as (
  select id
  from public.novels
  where title = 'Robinson Crusoe'
    and is_published
  order by created_at, id
  limit 1
)
insert into public.novel_chapter_questions
  (novel_id, chapter_id, question, options, correct_index, explanation,
   evidence_text, question_type, sort_order)
select
  n.id,
  c.id,
  q.question,
  case mod(q.chapter_order + q.sort_order, 4)
    when 0 then q.options
    when 1 then jsonb_build_array(
      q.options -> 1, q.options -> 0, q.options -> 2, q.options -> 3
    )
    when 2 then jsonb_build_array(
      q.options -> 1, q.options -> 2, q.options -> 0, q.options -> 3
    )
    else jsonb_build_array(
      q.options -> 1, q.options -> 2, q.options -> 3, q.options -> 0
    )
  end,
  mod(q.chapter_order + q.sort_order, 4),
  q.explanation,
  q.evidence_text,
  'mcq',
  q.sort_order
from question_seed q
cross join novel_target n
join public.novel_chapters c
  on c.novel_id = n.id
  and c.sort_order = q.chapter_order
on conflict (chapter_id, sort_order) do update
set question = excluded.question,
    options = excluded.options,
    correct_index = excluded.correct_index,
    explanation = excluded.explanation,
    evidence_text = excluded.evidence_text,
    question_type = excluded.question_type;
