import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/entities/educational_video_entity.dart';
import '../../../podcasts/domain/entities/podcast_entity.dart';

class EducationalVideosRepository {
  EducationalVideosRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;
  static const _boxName = 'educational_videos_cache_v1';

  Future<Box<dynamic>> _box() async {
    if (Hive.isBoxOpen(_boxName)) return Hive.box<dynamic>(_boxName);
    return Hive.openBox<dynamic>(_boxName);
  }

  Future<List<EducationalVideoEntity>> fetchVideos({
    int? limit,
    int? offset,
  }) async {
    try {
      dynamic query = _client
          .from('educational_videos')
          .select()
          .eq('is_published', true)
          .order('sort_order', ascending: true)
          .order('created_at', ascending: false);

      if (offset != null && limit != null) {
        query = query.range(offset, offset + limit - 1);
      } else if (limit != null) {
        query = query.limit(limit);
      }

      final rows = await query as List<dynamic>;
      final list = rows
          .whereType<Map>()
          .map(
            (r) => EducationalVideoEntity.fromMap(Map<String, dynamic>.from(r)),
          )
          .toList(growable: false);

      if (offset == null || offset == 0) {
        final box = await _box();
        await box.put(
          'videos_list',
          jsonEncode([for (final v in list) v.toMap()]),
        );
      }
      return list;
    } catch (e, stack) {
      debugPrint('[EducationalVideosRepository] Supabase error: $e\n$stack');
      final box = await _box();
      final cached = box.get('videos_list');
      if (cached is String && cached.isNotEmpty) {
        try {
          final decoded = jsonDecode(cached);
          if (decoded is List) {
            return decoded
                .whereType<Map>()
                .map(
                  (m) => EducationalVideoEntity.fromMap(
                    Map<String, dynamic>.from(m),
                  ),
                )
                .toList(growable: false);
          }
        } catch (_) {}
      }
      return const [];
    }
  }

  /// Ensures remote subtitle text file and JSON timestamps file (if stored as
  /// URLs) are downloaded and attached before rendering the teleprompter.
  Future<EducationalVideoEntity> hydrateSubtitles(
    EducationalVideoEntity video,
  ) async {
    var subtitleText = video.subtitleText;
    var timestampsData = video.timestampsData;

    if (subtitleText.trim().isEmpty &&
        video.subtitleUrl != null &&
        video.subtitleUrl!.trim().isNotEmpty) {
      try {
        final res = await http
            .get(Uri.parse(video.subtitleUrl!.trim()))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          subtitleText = utf8.decode(res.bodyBytes);
        }
      } catch (_) {}
    }

    if (timestampsData == null &&
        video.timestampsUrl != null &&
        video.timestampsUrl!.trim().isNotEmpty) {
      try {
        final res = await http
            .get(Uri.parse(video.timestampsUrl!.trim()))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          timestampsData = jsonDecode(utf8.decode(res.bodyBytes));
        }
      } catch (_) {}
    }

    return video.copyWith(
      subtitleText: subtitleText,
      timestampsData: timestampsData,
    );
  }

  Future<EducationalVideoEntity> fetchVideoDetails(String videoId) async {
    final row = await _client
        .from('educational_videos')
        .select()
        .eq('id', videoId)
        .maybeSingle();
    if (row == null) throw StateError('Educational video not found');
    final video = EducationalVideoEntity.fromMap(
      Map<String, dynamic>.from(row),
    );
    final pdfs = video.pdfAttachments.map((pdf) async {
      final resolved = await _resolveAttachmentUrl(pdf.url);
      return PodcastPdfAttachment(
        id: pdf.id,
        title: pdf.title,
        url: resolved,
        description: pdf.description,
        isLocal: pdf.isLocal,
      );
    }).toList();
    return video.copyWith(pdfAttachments: await Future.wait(pdfs));
  }

  Future<String> _resolveAttachmentUrl(String path) async {
    final value = path.trim();
    if (value.startsWith('http://') || value.startsWith('https://'))
      return value;
    final clean = value.replaceFirst(RegExp(r'^/+'), '');
    final objectPath = clean.startsWith('educational-videos/')
        ? clean.substring('educational-videos/'.length)
        : clean;
    return _client.storage.from('educational-videos').getPublicUrl(objectPath);
  }
}
