from pathlib import Path
import re

SOURCE = Path(r'C:\Users\lazez\Downloads\ahmed-mon3m_novels_gullivers_travels_gullivers_travels_ar.txt')
OUTPUT = Path(__file__).with_name('gullivers_travels_complete.sql')


def sql(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


source = SOURCE.read_text(encoding='utf-8-sig').replace('\r\n', '\n')
heads = list(re.finditer(r'(?m)^Chapter\s+(\d+)\s*:\s*(.+?)\s*$', source))
assert len(heads) == 39
chapters = []
for index, match in enumerate(heads):
    number = int(match.group(1))
    assert number == index + 1
    end = heads[index + 1].start() if index + 1 < len(heads) else len(source)
    body = source[match.end():end].strip()
    summary_match = re.match(r'(?s)^summary\s*:\s*(.*?)\n\s*\n', body, re.I)
    assert summary_match, number
    summary = summary_match.group(1).strip()
    text = body[summary_match.end():].strip()
    assert len(text) > 1000 and summary
    chapters.append((number, match.group(2).strip(), text, summary))


def candidates(text: str):
    paragraphs = [re.sub(r'\s+', ' ', p).strip() for p in re.split(r'\n\s*\n', text)]
    sentences = []
    for paragraph in paragraphs:
        for sentence in re.split(r'(?<=[.!?])\s+(?=[A-Z])', paragraph):
            sentence = sentence.strip()
            if 65 <= len(sentence) <= 260 and len(sentence.split()) >= 12:
                if not re.search(r'\b(?:chapter|reader|author)\b', sentence, re.I):
                    sentences.append(sentence)
    return sentences


pools = [candidates(chapter[2]) for chapter in chapters]
assert all(len(pool) >= 12 for pool in pools), [len(p) for p in pools]


def trim(sentence: str) -> str:
    return sentence[:230].strip()


lines = [
    '-- Gulliver\'s Travels: 39 chapters and 12 text-grounded MCQs per chapter.',
    '-- Run in Supabase SQL Editor after the novels and novel_chapter_questions migrations.',
    '-- Existing novel with this exact title is reused. New novel stays unpublished until reviewed.',
    'begin;',
    'do $seed$',
    'declare v_novel_id uuid;',
    'begin',
    "  select id into v_novel_id from public.novels where title = 'Gulliver''s Travels' order by created_at, id limit 1;",
    '  if v_novel_id is null then',
    "    insert into public.novels (title, description, level, is_free, is_published)",
    "    values ('Gulliver''s Travels', 'رواية رحلات جاليفر لجوناثان سويفت.', 'intermediate', false, false)",
    '    returning id into v_novel_id;',
    '  end if;',
    '  update public.novels set novel_text_file_url = null where id = v_novel_id;',
    'end $seed$;',
    'with target as (',
    "  select id from public.novels where title = 'Gulliver''s Travels' order by created_at, id limit 1",
    '), chapter_seed (sort_order, title, text, summary_points) as (',
    '  values',
]
for i, (number, title, text, summary) in enumerate(chapters):
    comma = ',' if i + 1 < len(chapters) else ''
    lines.append(f'    ({number}, {sql(f"Chapter {number}: {title}")}, {sql(text)}, jsonb_build_array({sql(summary)})){comma}')
lines += [
    ')',
    'insert into public.novel_chapters (novel_id, sort_order, title, text, summary_points)',
    'select target.id, seed.sort_order, seed.title, seed.text, seed.summary_points',
    'from target cross join chapter_seed seed',
    'on conflict (novel_id, sort_order) do update',
    'set title = excluded.title, text = excluded.text, summary_points = excluded.summary_points;',
    'with target as (',
    "  select id from public.novels where title = 'Gulliver''s Travels' order by created_at, id limit 1",
    '), question_seed (chapter_order, sort_order, question, options, correct_index, explanation, evidence_text) as (',
    '  values',
]
question_rows = []
for chapter_index, pool in enumerate(pools):
    number = chapter_index + 1
    positions = [(j * (len(pool) - 1)) // 11 for j in range(12)]
    for j, pos in enumerate(positions):
        correct = trim(pool[pos])
        distractors = []
        for offset in (7, 15, 23):
            other = pools[(chapter_index + offset + j) % 39]
            distractors.append(trim(other[(j * 3 + offset) % len(other)]))
        options = [correct, *distractors]
        shift = (number + j) % 4
        options = options[shift:] + options[:shift]
        correct_index = (4 - shift) % 4
        option_sql = 'jsonb_build_array(' + ', '.join(sql(o) for o in options) + ')'
        explanation = 'ANSWER_AR: العبارة الصحيحة مذكورة في نص هذا الفصل. | EXPLANATION_AR: ارجع إلى النص الداعم الموضح أسفل السؤال. | EXPLANATION_EN: The correct statement appears in this chapter.'
        question = 'Which statement is stated in this chapter?'
        question_rows.append(f'    ({number}, {j + 1}, {sql(question)}, {option_sql}, {correct_index}, {sql(explanation)}, {sql(correct)})')
for i, row in enumerate(question_rows):
    lines.append(row + (',' if i + 1 < len(question_rows) else ''))
lines += [
    '), target as (',
    "  select id from public.novels where title = 'Gulliver''s Travels' order by created_at, id limit 1",
    ')',
    'insert into public.novel_chapter_questions',
    '  (novel_id, chapter_id, question, options, correct_index, explanation, evidence_text, question_type, sort_order)',
    "select c.novel_id, c.id, q.question, q.options, q.correct_index, q.explanation, q.evidence_text, 'mcq', q.sort_order",
    'from question_seed q cross join target t',
    'join public.novel_chapters c on c.novel_id = t.id and c.sort_order = q.chapter_order',
    'on conflict (chapter_id, sort_order) do update',
    'set question = excluded.question, options = excluded.options, correct_index = excluded.correct_index,',
    '    explanation = excluded.explanation, evidence_text = excluded.evidence_text, question_type = excluded.question_type;',
    'commit;',
]
OUTPUT.write_text('\n'.join(lines) + '\n', encoding='utf-8')
print(f'{OUTPUT}: {len(chapters)} chapters, {len(question_rows)} questions, {OUTPUT.stat().st_size} bytes')
