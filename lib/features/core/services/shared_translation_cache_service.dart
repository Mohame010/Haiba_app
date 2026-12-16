import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Loads and publishes complete Gemini translations through the R2 edge function.
class SharedTranslationCacheService {
  SharedTranslationCacheService._();

  static final instance = SharedTranslationCacheService._();

  Future<List<String>?> load({
    required String kind,
    required String id,
    required List<String> sources,
  }) async {
    if (sources.isEmpty) return null;
    final local = await _readLocal(kind, id, sources);
    if (local != null) {
      unawaited(publish(kind: kind, id: id, sources: sources, translations: local));
      return local;
    }
    try {
      final response = await Supabase.instance.client.functions
          .invoke(
            'translation-cache',
            body: {'action': 'get', 'kind': kind, 'id': id, 'sources': sources},
          )
          .timeout(const Duration(seconds: 4));
      final data = response.data;
      if (data is! Map || data['found'] != true) return null;
      final translations = data['translations'];
      if (translations is! List || translations.length != sources.length) {
        return null;
      }
      final result = translations.map((item) => item.toString().trim()).toList();
      if (result.any((item) => item.isEmpty)) return null;
      await _writeLocal(kind, id, sources, result);
      return result;
    } catch (_) {
      return null;
    }
  }

  Future<void> publish({
    required String kind,
    required String id,
    required List<String> sources,
    required List<String> translations,
  }) async {
    if (sources.isEmpty ||
        sources.length != translations.length ||
        translations.any((item) => item.trim().isEmpty)) {
      return;
    }
    await _writeLocal(kind, id, sources, translations);
    try {
      await Supabase.instance.client.functions
          .invoke(
            'translation-cache',
            body: {
              'action': 'put',
              'kind': kind,
              'id': id,
              'sources': sources,
              'translations': translations,
            },
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      // Local Gemini translations are still available when R2 is offline.
    }
  }

  String _clean(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();

  Future<File> _localFile(String kind, String id, List<String> sources) async {
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}/translation_cache/$kind');
    await directory.create(recursive: true);
    final digest = sha256.convert(utf8.encode(
      '$id\u0000${sources.map(_clean).join('\u0000')}',
    )).toString();
    return File('${directory.path}/$digest.txt');
  }

  Future<List<String>?> _readLocal(
    String kind,
    String id,
    List<String> sources,
  ) async {
    try {
      final file = await _localFile(kind, id, sources);
      if (!await file.exists()) return null;
      final lines = (await file.readAsString()).replaceAll('\r', '').trimRight().split('\n');
      if (lines.length != sources.length * 2 + 1 ||
          lines.first != 'Q360-TRANSLATIONS-V1') return null;
      for (var i = 0; i < sources.length; i++) {
        if (lines[i * 2 + 1] != _clean(sources[i]) ||
            lines[i * 2 + 2].trim().isEmpty) return null;
      }
      return [for (var i = 0; i < sources.length; i++) lines[i * 2 + 2]];
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeLocal(
    String kind,
    String id,
    List<String> sources,
    List<String> translations,
  ) async {
    try {
      final file = await _localFile(kind, id, sources);
      final lines = <String>['Q360-TRANSLATIONS-V1'];
      for (var i = 0; i < sources.length; i++) {
        lines.add(_clean(sources[i]));
        lines.add(_clean(translations[i]));
      }
      await file.writeAsString('${lines.join('\n')}\n', flush: false);
    } catch (_) {}
  }
}
