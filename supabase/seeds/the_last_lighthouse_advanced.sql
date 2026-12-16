-- The Last Lighthouse: original advanced-level English reader for Q360.
-- Copyright: original text created for this project; no third-party text is used.
-- Run after supabase/migrations/20261119000001_english_novels.sql.
-- Safe to rerun: the novel is identified by title and its chapters are replaced.

do $$
declare
  v_novel_id uuid;
begin
  select id into v_novel_id
  from public.novels
  where title = 'The Last Lighthouse'
  order by created_at
  limit 1;

  if v_novel_id is null then
    insert into public.novels (title, description, level, is_free, is_published)
    values (
      'The Last Lighthouse',
      'An advanced reader about memory, responsibility, and a coastal community deciding what it is willing to preserve.',
      'advanced', true, true
    ) returning id into v_novel_id;
  else
    update public.novels
    set description = 'An advanced reader about memory, responsibility, and a coastal community deciding what it is willing to preserve.',
        level = 'advanced', is_free = true, is_published = true
    where id = v_novel_id;
  end if;

  delete from public.novel_chapters where novel_id = v_novel_id;

  insert into public.novel_chapters (novel_id, title, sort_order, text, translation)
  values
  (v_novel_id, 'Chapter 1: The Signal', 1, $text$
For thirty-seven years, the lighthouse at Grey Point had answered every storm with the same measured rhythm: three flashes, a pause, then three more. The people of the village had learned to read that rhythm as they read the tide. It meant that the coast was there, that someone was watching, and that the darkness had not yet become absolute.

When Nora Vale returned after her father's death, she expected the tower to be silent. The government had announced that the automated beacon would be switched off at the end of the month. A smaller light, powered from the harbour, would replace it. The decision had been described as efficient, economical, and inevitable.

On her first night back, Nora stood beneath the tower and saw three flashes in the fog.

She checked her watch. The power had already been disconnected.

The next morning, she mentioned the signal to Elias Ward, the retired keeper who lived above the old boathouse. He did not look surprised. Instead, he asked her whether she had seen anyone near the cliff path.

“No,” Nora said. “Why?”

“Because a light can be a warning,” he replied, “but it can also be an invitation.”
$text$, '') ,
  (v_novel_id, 'Chapter 2: The Archive Room', 2, $text$
The lighthouse archive occupied a narrow room beneath the lantern. Nora remembered it as a place of dust and damp paper, but Elias had spent years protecting the records from both. The shelves held logbooks, weather maps, photographs, and letters written by sailors who had survived the reefs.

He unlocked a cabinet and removed a ledger bound in cracked blue leather. Its first pages described a winter storm in 1894. The final entry, written in a hurried hand, mentioned a hidden channel through the rocks and a bell that could be heard only when the wind came from the north.

“The channel is not on the modern charts,” Nora said.

“Modern charts are not always more truthful,” Elias answered. “They are simply newer.”

At the back of the ledger, Nora found a list of names. Some belonged to keepers; others belonged to fishermen who had never worked at the lighthouse. Beside each name was a date and a single word: witnessed, repaired, warned, remembered.

Her father's name appeared last. The word beside it was unfinished.

That evening, the council held a meeting about the closure. The harbour manager presented figures proving that the automated light would cost less. Nora listened until a fisherman stood and asked the question no table had included: what would be lost if the old tower disappeared?

No one answered immediately. Outside, the fog pressed against the windows like a living thing.
$text$, '') ,
  (v_novel_id, 'Chapter 3: The Missing Bell', 3, $text$
Elias led Nora along the cliff before sunrise. The path had collapsed in several places, and the grass concealed loose stones. He stopped beside a wall of black rock and pointed to a narrow opening.

“Your father found this after the storm of 1998,” he said. “He believed the old channel still existed.”

Inside the opening, they discovered a chamber no wider than a corridor. Salt covered the floor. At its end hung an iron bell, green with age, suspended from a beam that looked too strong to belong to the ruined structure.

Nora touched the bell but did not ring it. A small metal plate had been fixed beneath the handle. On it, someone had engraved a sentence: SOUND IS A PROMISE TO THOSE WHO CANNOT SEE.

They returned to the village with photographs and measurements. The evidence was persuasive, but not decisive. The council could not postpone the closure because of a story, even one supported by a century-old ledger.

That afternoon, a research vessel radioed the harbour. Its navigation system had failed in the fog, and the crew had lost their position. The automated harbour light was too weak to reach them. Nora looked toward the dark tower.

Elias did not ask what she intended. He simply handed her the old brass key.
$text$, '') ,
  (v_novel_id, 'Chapter 4: Three Flashes', 4, $text$
The tower had no electricity, but the archive contained oil lamps, a coil of wire, and a mechanism designed to turn a lens by hand. Nora and Elias worked in silence while the fog thickened outside. Their task was not to restore the lighthouse; it was to make it visible for a few minutes.

They carried a lamp to the lantern room and placed it behind the lens. Elias repaired the turning mechanism with a piece of copper wire. Nora climbed the final ladder and opened the shutters.

Below them, the sea had vanished. The village lights floated in the fog, disconnected from the land.

“If this fails,” Nora said, “the vessel will have no reference point.”

“Then make it succeed.”

She turned the handle. The lens moved with a reluctant groan. One flash crossed the fog, then another. On the third, a faint reply appeared far out at sea.

The vessel had seen them.

For the next hour, Nora maintained the rhythm while Elias recorded the bearings. When the rescue boat finally reached the research vessel, the council members arrived at the tower. They had followed the radio traffic and witnessed the signal from the harbour.

The manager looked at the improvised lamp and then at the old mechanism.

“This is not a permanent solution,” he said.

“No,” Nora replied. “It is evidence.”
$text$, '') ,
  (v_novel_id, 'Chapter 5: What We Preserve', 5, $text$
The closure was postponed, but postponement was not victory. The government requested a report explaining why an obsolete tower deserved public money. Nora spent three weeks interviewing residents, examining records, and comparing the old charts with the new ones.

She discovered that the lighthouse had never been only a navigation device. It had been a school during the war, a shelter during floods, and a meeting place when the harbour was rebuilt. Its value was distributed among hundreds of ordinary actions, which made it difficult to calculate and impossible to deny.

The final report did not argue that the past should be protected merely because it was old. Instead, it showed that the tower still answered a present need: it connected knowledge that belonged to different generations. The retired keeper knew the winds. The engineers understood the machinery. The fishermen knew the reefs. The students knew how to preserve and share the records.

When the council read the report, the room divided into those who wanted to save the building and those who feared the cost. Nora understood both sides. Memory could inspire responsibility, but it could also become an excuse for refusing change.

She proposed a compromise: the harbour would keep its automated light, while the lighthouse would become a community safety and learning centre. Its manual beacon would be maintained for emergencies, and its archive would be digitised by local students.

The proposal passed by one vote.
$text$, '') ,
  (v_novel_id, 'Chapter 6: The New Rhythm', 6, $text$
The first winter storm arrived before the renovation was complete. Waves struck the lower rocks, and the new harbour light failed when a power line fell. The lighthouse crew assembled without being summoned. They knew where the lamps were, which doors swelled in wet weather, and how to read the movement of the fog.

Nora climbed to the lantern room with two students and a radio operator. Elias remained below, directing the volunteers. The old mechanism resisted them, then began to turn.

Three flashes crossed the storm.

This time, the signal did not belong to one keeper or one family. It belonged to everyone who had chosen to learn what the tower could still do. The rhythm moved over the water, carrying more than light. It carried a decision: that progress would not be measured only by what a community replaced, but also by what it understood well enough to renew.

At dawn, Nora found Elias outside the tower. He was holding the blue ledger, its pages protected in a new case.

“Your father never finished the word,” he said.

Nora looked at the final line. The ink had faded, but the missing word was clear now. It was not witnessed, repaired, or warned.

It was continued.

Far below, the harbour woke. The automated light blinked once, precisely and without memory. Above it, the lighthouse lens caught the morning sun and returned it in a slow, patient arc.
$text$, '');

  update public.novel_chapters
  set text = regexp_replace(text, '([.!?]) +', E'\\1\n', 'g')
  where novel_id = v_novel_id;
end $$;
