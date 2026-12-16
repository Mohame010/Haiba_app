import '../../domain/novel_entities.dart';

/// Prefer the first dictionary meaning; use the generic translation only when
/// the dictionary did not return any definitions.
String primaryWordMeaning(NovelWord word) {
  for (final meanings in word.meanings.values) {
    for (final meaning in meanings) {
      if (meaning.trim().isNotEmpty) return meaning.trim();
    }
  }
  return word.arabicMeaning;
}

List<MapEntry<String, List<String>>> alternativeWordMeanings(NovelWord word) {
  final primary = primaryWordMeaning(word);
  final result = <MapEntry<String, List<String>>>[];
  for (final entry in word.meanings.entries) {
    final values = entry.value
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty && value != primary)
        .toList();
    if (values.isNotEmpty) result.add(MapEntry(entry.key, values));
  }
  return result;
}
