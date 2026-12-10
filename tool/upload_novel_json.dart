import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first == '--help') {
    stderr.writeln(
      'Usage: dart run tool/upload_novel_json.dart <file.json> [--publish]',
    );
    exit(args.isEmpty ? 64 : 0);
  }

  final file = File(args.first);
  if (!await file.exists()) {
    stderr.writeln('JSON file not found: ${file.path}');
    exit(66);
  }

  final url = Platform.environment['SUPABASE_URL'];
  final serviceRoleKey = Platform.environment['SUPABASE_SERVICE_ROLE_KEY'];
  if (url == null || serviceRoleKey == null) {
    stderr.writeln(
      'Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY before running.',
    );
    exit(78);
  }

  final raw = await file.readAsString();
  final decoded = jsonDecode(_cleanPastedJson(raw));
  if (decoded is! Map)
    throw const FormatException('Root JSON must be an object.');
  final novel = Map<String, dynamic>.from(decoded);
  final chapters = (novel['chapters'] as List? ?? const [])
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
  if (chapters.isEmpty)
    throw const FormatException('The novel has no chapters.');

  final client = SupabaseClient(url, serviceRoleKey);
  final title = novel['title']?.toString().trim();
  if (title == null || title.isEmpty) {
    throw const FormatException('The novel title is missing.');
  }

  final existing = await client
      .from('novels')
      .select('id')
      .eq('title', title)
      .maybeSingle();
  if (existing != null) {
    throw StateError(
      'A novel with this title already exists. Upload cancelled.',
    );
  }

  final publish = args.contains('--publish');
  final inserted = await client
      .from('novels')
      .insert({
        'title': title,
        'description': novel['description']?.toString() ?? '',
        'level': _level(novel['level']),
        'is_free': novel['is_free'] == true,
        'is_published': publish,
      })
      .select('id')
      .single();
  final novelId = inserted['id'].toString();

  final wordsByKey = <String, Map<String, dynamic>>{};
  for (final chapter in chapters) {
    final chapterInserted = await client
        .from('novel_chapters')
        .insert({
          'novel_id': novelId,
          'title': chapter['title']?.toString() ?? 'Chapter',
          'sort_order': (chapter['sort_order'] as num?)?.toInt() ?? 0,
          'text': chapter['text']?.toString() ?? '',
          'translation': chapter['translation']?.toString() ?? '',
          'audio_url': chapter['audio_url'],
        })
        .select('id')
        .single();

    final chapterWords = (chapter['words'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item));
    for (final word in chapterWords) {
      final value = word['word']?.toString().trim().toLowerCase();
      if (value == null || value.isEmpty) continue;
      wordsByKey.putIfAbsent(value, () => word);
    }
    stdout.writeln(
      'Uploaded chapter ${chapterInserted['id']}: ${chapter['title']}',
    );
  }

  final allWords = (novel['all_words'] as List? ?? const [])
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item));
  for (final word in allWords) {
    final value = word['word']?.toString().trim().toLowerCase();
    if (value != null && value.isNotEmpty) wordsByKey[value] = word;
  }

  if (wordsByKey.isNotEmpty) {
    await client.from('novel_words').insert([
      for (final word in wordsByKey.values)
        {
          'novel_id': novelId,
          'word': word['word']?.toString().trim().toLowerCase(),
          'arabic_meaning': word['arabic_meaning']?.toString() ?? '',
          'context_meaning': word['context_meaning']?.toString() ?? '',
          'transcription': word['transcription']?.toString() ?? '',
        },
    ]);
  }

  stdout.writeln(
    'Done. Novel $novelId uploaded with ${chapters.length} chapters and '
    '${wordsByKey.length} words. Published: $publish',
  );
}

String _cleanPastedJson(String value) {
  return value
      .replaceAll('&#x20;', ' ')
      .replaceAll(RegExp(r'\\\s*(\r?\n)'), '')
      .trim();
}

String _level(Object? value) {
  final level = value?.toString().toLowerCase();
  if (level == 'beginner' || level == 'intermediate' || level == 'advanced') {
    return level!;
  }
  return 'beginner';
}
