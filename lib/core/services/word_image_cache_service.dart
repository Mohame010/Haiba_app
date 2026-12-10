import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class WordImageCacheService {
  WordImageCacheService._();
  static final WordImageCacheService instance = WordImageCacheService._();

  Directory? _cacheDir;
  File? _indexFile;
  Future<void>? _initFuture;
  final Map<String, _CachedWordImageEntry> _entries = {};

  String _normalizeWord(String word) => word.trim().toLowerCase();

  Future<void> ensureInitialized() => _initFuture ??= _initialize();

  Future<void> _initialize() async {
    try {
      final base = await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/word_image_cache');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;
      final indexFile = File('${dir.path}/word_images_index.json');
      _indexFile = indexFile;
      if (await indexFile.exists()) {
        final raw = await indexFile.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              if (entry.value is Map) {
                final parsed = _CachedWordImageEntry.fromMap(
                  Map<String, dynamic>.from(entry.value as Map),
                );
                if (parsed.fileName.isNotEmpty) {
                  _entries[_normalizeWord(entry.key.toString())] = parsed;
                }
              }
            }
          }
        }
      }
    } catch (_) {
      // Keep service resilient if storage is temporarily unavailable.
    }
  }

  File? getCachedImageFileSync(String word) {
    final dir = _cacheDir;
    if (dir == null) return null;
    final key = _normalizeWord(word);
    if (key.isEmpty) return null;
    final entry = _entries[key];
    if (entry == null) return null;
    final file = File('${dir.path}/${entry.fileName}');
    if (file.existsSync() && file.lengthSync() > 0) {
      return file;
    }
    return null;
  }

  Future<File?> getCachedImageFile(String word) async {
    await ensureInitialized();
    return getCachedImageFileSync(word);
  }

  Future<File?> cacheWordImage({
    required String word,
    required String imageUrl,
  }) async {
    final normalizedWord = _normalizeWord(word);
    final cleanUrl = imageUrl.trim();
    if (normalizedWord.isEmpty || cleanUrl.isEmpty) return null;

    await ensureInitialized();
    final dir = _cacheDir;
    if (dir == null) return null;

    final existing = _entries[normalizedWord];
    if (existing != null && existing.url == cleanUrl) {
      final existingFile = File('${dir.path}/${existing.fileName}');
      if (await existingFile.exists() && await existingFile.length() > 0) {
        return existingFile;
      }
    }

    try {
      final response = await http
          .get(
            Uri.parse(cleanUrl),
            headers: const {
              'User-Agent': 'Q360Education/1.0 (educational word lookup)',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }

      final hash = md5.convert(utf8.encode(normalizedWord)).toString();
      final fileName = '$hash.img';
      final targetFile = File('${dir.path}/$fileName');
      final tempFile = File('${targetFile.path}.tmp');
      await tempFile.writeAsBytes(response.bodyBytes, flush: true);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tempFile.rename(targetFile.path);

      _entries[normalizedWord] = _CachedWordImageEntry(
        fileName: fileName,
        url: cleanUrl,
        updatedAt: DateTime.now().toIso8601String(),
      );
      await _persistIndex();
      return targetFile;
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistIndex() async {
    final indexFile = _indexFile;
    if (indexFile == null) return;
    try {
      final encoded = jsonEncode({
        for (final entry in _entries.entries) entry.key: entry.value.toMap(),
      });
      final tempFile = File('${indexFile.path}.tmp');
      await tempFile.writeAsString(encoded, flush: true);
      if (await indexFile.exists()) {
        await indexFile.delete();
      }
      await tempFile.rename(indexFile.path);
    } catch (_) {
      // Ignore index persistence failure; cached files remain intact.
    }
  }
}

class _CachedWordImageEntry {
  const _CachedWordImageEntry({
    required this.fileName,
    required this.url,
    required this.updatedAt,
  });

  final String fileName;
  final String url;
  final String updatedAt;

  factory _CachedWordImageEntry.fromMap(Map<String, dynamic> map) =>
      _CachedWordImageEntry(
        fileName: map['file']?.toString() ?? '',
        url: map['url']?.toString() ?? '',
        updatedAt: map['updatedAt']?.toString() ?? '',
      );

  Map<String, dynamic> toMap() => {
    'file': fileName,
    'url': url,
    'updatedAt': updatedAt,
  };
}
