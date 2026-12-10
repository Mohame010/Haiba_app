import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/entities/podcast_entity.dart';
import '../services/podcast_cache_service.dart';

class PodcastsRepository {
  PodcastsRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  /// Fetches published podcast episodes directly from the Supabase `podcasts` table,
  /// with automatic offline caching and fallback.
  Future<List<PodcastEpisode>> fetchEpisodes({
    String? category,
    bool? isFeatured,
    int? limit,
    int? offset,
    bool latestFirst = false,
  }) async {
    try {
      var query = _client.from('podcasts').select().eq('is_published', true);

      if (category != null && category.trim().isNotEmpty) {
        query = query.eq('category', category.trim());
      }
      if (isFeatured != null) {
        query = query.eq('is_featured', isFeatured);
      }

      var orderedQuery = latestFirst
          ? query.order('created_at', ascending: false)
          : query
                .order('sort_order', ascending: true)
                .order('created_at', ascending: false);

      if (offset != null && limit != null) {
        orderedQuery = orderedQuery.range(offset, offset + limit - 1);
      } else if (limit != null) {
        orderedQuery = orderedQuery.limit(limit);
      }

      final rows = await orderedQuery;

      final resolvedRows = await Future.wait(
        rows.whereType<Map>().map(
          (row) => _resolveRowMedia(Map<String, dynamic>.from(row)),
        ),
      );

      final episodes = resolvedRows.map(PodcastEpisode.fromMap).toList();
      if (category == null &&
          isFeatured == null &&
          (offset == null || offset == 0)) {
        unawaited(PodcastCacheService.instance.saveEpisodesList(episodes));
      }
      return episodes;
    } catch (e, stack) {
      debugPrint(
        '[PodcastsRepository] Error fetching podcasts from Supabase: $e\n$stack',
      );
      // Offline fallback: load from secure local cache
      final cached = await PodcastCacheService.instance.getCachedEpisodesList();
      if (cached.isNotEmpty) {
        var result = List<PodcastEpisode>.from(cached);
        if (category != null && category.trim().isNotEmpty) {
          final targetCat = category.trim();
          result = result
              .where((ep) => ep.category.trim() == targetCat)
              .toList();
        }
        if (latestFirst) {
          result.sort(_compareByLatest);
        }
        return result;
      }
      return const [];
    }
  }

  /// Fetches episodes for the Home screen:
  /// - If multiple categories exist, picks up to [count] random categories
  ///   and returns the latest episode from each (filling any remaining slots
  ///   from the latest episodes overall if fewer than [count] categories exist).
  /// - Otherwise returns the latest [count] episodes.
  Future<List<PodcastEpisode>> fetchHomeEpisodes({int count = 3}) async {
    final allEpisodes = await fetchEpisodes(latestFirst: true);
    final featured = allEpisodes.where((episode) => episode.isFeatured).toList();
    if (featured.isEmpty) return selectHomeEpisodes(allEpisodes, count: count);
    final prioritized = featured.take(count).toList();
    if (prioritized.length >= count) return prioritized;
    final featuredIds = prioritized.map((episode) => episode.id).toSet();
    final remaining = selectHomeEpisodes(
      allEpisodes.where((episode) => !featuredIds.contains(episode.id)).toList(),
      count: count - prioritized.length,
    );
    return [...prioritized, ...remaining];
  }

  static List<PodcastEpisode> selectHomeEpisodes(
    List<PodcastEpisode> episodes, {
    int count = 3,
  }) {
    if (episodes.isEmpty || count <= 0) return const [];

    final sorted = List<PodcastEpisode>.from(episodes)..sort(_compareByLatest);
    final grouped = <String, List<PodcastEpisode>>{};
    for (final ep in sorted) {
      final cat = ep.category.trim().isEmpty ? 'تعليمي' : ep.category.trim();
      grouped.putIfAbsent(cat, () => []).add(ep);
    }

    if (grouped.length > 1) {
      final categories = grouped.keys.toList()..shuffle(Random());
      final selected = <PodcastEpisode>[];
      final selectedIds = <String>{};

      for (final cat in categories.take(count)) {
        final latestInCat = grouped[cat]!.first;
        selected.add(latestInCat);
        selectedIds.add(latestInCat.id);
      }

      if (selected.length < count) {
        for (final ep in sorted) {
          if (selected.length >= count) break;
          if (selectedIds.add(ep.id)) {
            selected.add(ep);
          }
        }
      }
      return selected;
    }

    return sorted.take(count).toList();
  }

  static int _compareByLatest(PodcastEpisode a, PodcastEpisode b) {
    final aTime = a.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bTime = b.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return bTime.compareTo(aTime);
  }

  /// Fetches a single podcast episode by its unique id, prioritizing local secure cache
  /// to minimize redundant Supabase network requests.
  Future<PodcastEpisode?> fetchEpisodeById(String id) async {
    try {
      final cached = await PodcastCacheService.instance.getEpisode(id);
      if (cached != null) {
        return cached;
      }

      final row = await _client
          .from('podcasts')
          .select()
          .eq('id', id)
          .maybeSingle();

      if (row != null) {
        final resolved = await _resolveRowMedia(Map<String, dynamic>.from(row));
        final episode = PodcastEpisode.fromMap(resolved);
        unawaited(PodcastCacheService.instance.saveEpisode(episode));
        return episode;
      }
    } catch (e, stack) {
      debugPrint(
        '[PodcastsRepository] Error fetching podcast episode ($id): $e\n$stack',
      );
      return await PodcastCacheService.instance.getEpisode(id);
    }
    return null;
  }

  Future<Map<String, String>> fetchPodcastIdsByExam() async {
    try {
      final rows = await _client
          .from('podcasts')
          .select('id, exams')
          .eq('is_published', true);
      final podcastIdsByExam = <String, String>{};

      for (final row in rows.whereType<Map>()) {
        final podcastId = row['id']?.toString();
        final rawExams = row['exams'];
        if (podcastId == null || rawExams is! List) continue;

        for (final rawExam in rawExams.whereType<Map>()) {
          final examId =
              (rawExam['id'] ?? rawExam['exam_id'] ?? rawExam['examId'])
                  ?.toString()
                  .trim();
          if (examId != null && examId.isNotEmpty) {
            podcastIdsByExam.putIfAbsent(examId, () => podcastId);
          }
        }
      }

      return podcastIdsByExam;
    } catch (error, stackTrace) {
      debugPrint(
        '[PodcastsRepository] Error fetching podcast exam links: '
        '$error\n$stackTrace',
      );
      rethrow;
    }
  }

  /// Fetches all distinct categories of published podcasts from Supabase.
  Future<List<String>> fetchCategories() async {
    try {
      final rows = await _client
          .from('podcasts')
          .select('category')
          .eq('is_published', true);

      final categories = <String>{};
      for (final r in rows) {
        final cat = r['category']?.toString();
        if (cat != null && cat.trim().isNotEmpty) {
          categories.add(cat.trim());
        }
      }
      return categories.toList();
    } catch (e) {
      debugPrint('[PodcastsRepository] Error fetching categories: $e');
      return const [];
    }
  }

  /// Resolves media fields safely without breaking full public URLs.
  Future<Map<String, dynamic>> _resolveRowMedia(
    Map<String, dynamic> row,
  ) async {
    final copy = Map<String, dynamic>.from(row);

    copy['audio_url'] = await _resolveMediaUrl(
      (copy['storage_path']?.toString().trim().isNotEmpty == true)
          ? copy['storage_path'].toString()
          : copy['audio_url']?.toString(),
      defaultBucket: 'podcasts',
    );

    if (copy['cover_url'] != null) {
      copy['cover_url'] = await _resolveMediaUrl(
        copy['cover_url']?.toString(),
        defaultBucket: 'podcasts',
      );
    }

    if (copy['audio_timestamps_url'] != null) {
      copy['audio_timestamps_url'] = await _resolveMediaUrl(
        copy['audio_timestamps_url']?.toString(),
        defaultBucket: 'podcasts',
      );
    }

    if (copy['text_file_url'] != null) {
      copy['text_file_url'] = await _resolveMediaUrl(
        copy['text_file_url']?.toString(),
        defaultBucket: 'podcasts',
      );
    }

    if (copy['pdf_url'] != null) {
      copy['pdf_url'] = await _resolveMediaUrl(
        copy['pdf_url']?.toString(),
        defaultBucket: 'podcasts',
      );
    }

    final pdfList = copy['pdf_attachments'] ?? copy['pdfs'] ?? copy['pdf_urls'];
    if (pdfList is List) {
      final resolvedPdfs = await Future.wait(
        pdfList.map((item) async {
          if (item is Map) {
            final m = Map<String, dynamic>.from(item);
            final rawUrl = (m['url'] ?? m['pdf_url'] ?? m['pdfUrl'])
                ?.toString();
            if (rawUrl != null) {
              m['url'] = await _resolveMediaUrl(
                rawUrl,
                defaultBucket: 'podcasts',
              );
            }
            return m;
          } else if (item is String) {
            return await _resolveMediaUrl(item, defaultBucket: 'podcasts');
          }
          return item;
        }),
      );
      if (copy['pdf_attachments'] != null)
        copy['pdf_attachments'] = resolvedPdfs;
      if (copy['pdfs'] != null) copy['pdfs'] = resolvedPdfs;
      if (copy['pdf_urls'] != null) copy['pdf_urls'] = resolvedPdfs;
    }

    final segments = copy['video_segments'];
    if (segments is List) {
      copy['video_segments'] = await Future.wait(
        segments.map((seg) async {
          if (seg is Map) {
            final segCopy = Map<String, dynamic>.from(seg);
            segCopy['video_url'] = await _resolveMediaUrl(
              segCopy['video_url']?.toString(),
              defaultBucket: 'podcasts',
            );
            if (segCopy['thumbnail_url'] != null) {
              segCopy['thumbnail_url'] = await _resolveMediaUrl(
                segCopy['thumbnail_url']?.toString(),
                defaultBucket: 'podcasts',
              );
            }
            return segCopy;
          }
          return seg;
        }),
      );
    }

    return copy;
  }

  /// Resolves URLs and paths:
  /// - If already an http/https URL, preserves it and ensures spaces are encoded (%20).
  /// - If a relative path, generates signed/public URL from storage.
  Future<String> _resolveMediaUrl(
    String? value, {
    String defaultBucket = 'podcasts',
  }) async {
    if (value == null || value.trim().isEmpty) return '';
    final trimmed = value.trim();

    // 1. If it's already a full HTTP/HTTPS URL, preserve it untouched!
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed.replaceAll(' ', '%20');
    }

    // 2. Relative storage path
    var clean = trimmed.replaceFirst(RegExp(r'^/+'), '');
    String bucket = defaultBucket;
    String objectPath = clean;

    if (clean.startsWith('novel-audio/')) {
      bucket = 'novel-audio';
      objectPath = clean.substring('novel-audio/'.length);
    } else if (clean.startsWith('podcasts/')) {
      bucket = 'podcasts';
      objectPath = clean.substring('podcasts/'.length);
    }

    return _client.storage.from(bucket).getPublicUrl(objectPath);
  }
}
