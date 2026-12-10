import 'dart:convert';
import '../../../novels/domain/novel_entities.dart';
import '../../../novels/domain/novel_word_normalizer.dart';

class PodcastVideoSegment {
  const PodcastVideoSegment({
    required this.id,
    required this.videoUrl,
    required this.startSeconds,
    required this.endSeconds,
    this.title,
    this.thumbnailUrl,
  });

  final String id;
  final String videoUrl;
  final double startSeconds;
  final double endSeconds;
  final String? title;
  final String? thumbnailUrl;

  bool isActiveAt(double currentSeconds) {
    if (endSeconds <= startSeconds) {
      return true;
    }
    return currentSeconds >= startSeconds && currentSeconds <= endSeconds;
  }

  factory PodcastVideoSegment.fromMap(Map<String, dynamic> map) {
    double parseDouble(dynamic val, [double fallback = 0.0]) {
      if (val == null) return fallback;
      if (val is num) return val.toDouble();
      return double.tryParse(val.toString()) ?? fallback;
    }

    final start = parseDouble(
      map['start_seconds'] ?? map['startSeconds'] ?? map['start'],
      0.0,
    );
    var end = parseDouble(
      map['end_seconds'] ?? map['endSeconds'] ?? map['end'],
      0.0,
    );
    if (end <= start) {
      end = 999999.0;
    }

    return PodcastVideoSegment(
      id: map['id']?.toString() ?? '',
      videoUrl:
          (map['video_url'] ?? map['videoUrl'] ?? map['url'])?.toString() ?? '',
      startSeconds: start,
      endSeconds: end,
      title: map['title']?.toString(),
      thumbnailUrl: (map['thumbnail_url'] ?? map['thumbnailUrl'])?.toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'video_url': videoUrl,
    'start_seconds': startSeconds,
    'end_seconds': endSeconds,
    'title': title,
    'thumbnail_url': thumbnailUrl,
  };
}

class PodcastPdfAttachment {
  const PodcastPdfAttachment({
    required this.id,
    required this.title,
    required this.url,
    this.description,
    this.isLocal = false,
  });

  final String id;
  final String title;
  final String url;
  final String? description;
  final bool isLocal;

  factory PodcastPdfAttachment.fromMap(
    Map<String, dynamic> map, [
    int index = 0,
  ]) {
    final rawUrl =
        (map['url'] ?? map['pdf_url'] ?? map['pdfUrl'] ?? map['file_url'])
            ?.toString()
            .trim() ??
        '';
    final rawTitle = (map['title'] ?? map['name'] ?? map['label'])
        ?.toString()
        .trim();
    return PodcastPdfAttachment(
      id: map['id']?.toString() ?? 'pdf-$index',
      title: (rawTitle != null && rawTitle.isNotEmpty)
          ? rawTitle
          : 'ملف PDF ${index + 1}',
      url: rawUrl,
      description: map['description']?.toString(),
      isLocal: map['is_local'] == true || map['isLocal'] == true,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'url': url,
    if (description != null) 'description': description,
    if (isLocal) 'is_local': isLocal,
  };
}

class PodcastExamAttachment {
  const PodcastExamAttachment({
    required this.id,
    required this.title,
    this.description,
  });

  final String id;
  final String title;
  final String? description;

  factory PodcastExamAttachment.fromMap(
    Map<String, dynamic> map, [
    int index = 0,
  ]) {
    final rawId =
        (map['id'] ?? map['exam_id'] ?? map['examId'])?.toString().trim() ?? '';
    final rawTitle = (map['title'] ?? map['name'] ?? map['label'])
        ?.toString()
        .trim();
    return PodcastExamAttachment(
      id: rawId,
      title: (rawTitle != null && rawTitle.isNotEmpty)
          ? rawTitle
          : 'اختبار الحلقة ${index + 1}',
      description: map['description']?.toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    if (description != null) 'description': description,
  };
}

class PodcastEpisode {
  const PodcastEpisode({
    required this.id,
    required this.title,
    required this.description,
    required this.host,
    required this.audioUrl,
    required this.durationSeconds,
    required this.text,
    required this.translation,
    this.coverUrl,
    this.audioTimestampsUrl,
    this.audioTimestampsData,
    this.videoSegments = const [],
    this.wordDictionary = const {},
    this.pdfAttachments = const [],
    this.exams = const [],
    this.speakerNames = const {},
    this.category = 'تطوير الذات واللغة',
    this.publishedAt,
    this.isFeatured = false,
    this.isAudiobook = false,
    this.textFileUrl,
    this.overview = '',
    this.topics = '',
    this.chapterSummaries = const [],
    this.level = '',
    this.levels = const [],
  });

  final String id;
  final String title;
  final String description;
  final String host;
  final String audioUrl;
  final int durationSeconds;
  final String text;
  final String translation;
  final String? coverUrl;
  final String? audioTimestampsUrl;
  final dynamic audioTimestampsData;
  final List<PodcastVideoSegment> videoSegments;
  final Map<String, NovelWord> wordDictionary;
  final List<PodcastPdfAttachment> pdfAttachments;
  final List<PodcastExamAttachment> exams;
  final Map<String, String> speakerNames;
  final String category;
  final DateTime? publishedAt;
  final bool isFeatured;
  final bool isAudiobook;
  final String? textFileUrl;
  final String overview;
  final String topics;
  final List<Map<String, dynamic>> chapterSummaries;
  final String level;
  final List<String> levels;

  List<String> get contentLevels {
    final values = <String>{
      ...levels.map((value) => value.trim()).where((value) => value.isNotEmpty),
      if (level.trim().isNotEmpty) level.trim(),
    };
    return values.toList(growable: false);
  }

  String get levelLabel => contentLevels.join(' – ');

  String get durationFormatted {
    final minutes = durationSeconds ~/ 60;
    final seconds = durationSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  factory PodcastEpisode.fromMap(Map<String, dynamic> map) {
    int parseInt(dynamic val) {
      if (val == null) return 0;
      if (val is num) return val.toInt();
      return int.tryParse(val.toString()) ?? 0;
    }

    final duration = parseInt(
      map['duration_seconds'] ?? map['durationSeconds'],
    );

    List<String> parseLevels(dynamic raw) {
      if (raw is List) {
        return raw.map((value) => value.toString().trim())
            .where((value) => value.isNotEmpty).toSet().toList();
      }
      if (raw is String && raw.trim().isNotEmpty) {
        return raw.split(RegExp(r'[,;|]')).map((value) => value.trim())
            .where((value) => value.isNotEmpty).toSet().toList();
      }
      return const [];
    }

    List<Map<String, dynamic>> parseChapterSummaries(dynamic raw) {
      dynamic decoded = raw;
      if (raw is String && raw.trim().isNotEmpty) {
        try { decoded = jsonDecode(raw); } catch (_) { return const []; }
      }
      if (decoded is Map) {
        return decoded.entries.map((entry) => <String, dynamic>{
          'title': entry.key.toString(),
          'summary': entry.value is Map
              ? (entry.value['summary'] ?? entry.value['overview'] ?? '').toString()
              : entry.value.toString(),
        }).toList(growable: false);
      }
      if (decoded is! List) return const [];
      return decoded.whereType<Map>()
          .map((value) => Map<String, dynamic>.from(value))
          .toList(growable: false);
    }

    final dictionary = <String, NovelWord>{};
    final rawDict = map['word_dictionary'] ?? map['wordDictionary'];

    void parseDictionaryMap(Map entries) {
      for (final entry in entries.entries) {
        if (entry.value is! Map) continue;
        final rawVal = Map<String, dynamic>.from(entry.value as Map);
        final normalizedMap = <String, dynamic>{
          'word':
              rawVal['word']?.toString() ??
              rawVal['name']?.toString() ??
              entry.key.toString(),
          'arabic_meaning':
              rawVal['arabic_meaning'] ??
              rawVal['arabicMeaning'] ??
              rawVal['meaning'] ??
              'اضغط لمعرفة المعنى',
          'context_meaning':
              rawVal['context_meaning'] ?? rawVal['contextMeaning'] ?? '',
          'transcription': rawVal['transcription'] ?? rawVal['phonetic'] ?? '',
          'novel_title': rawVal['novel_title'] ?? rawVal['novelTitle'],
          'chapter_number': rawVal['chapter_number'] ?? rawVal['chapterNumber'],
          'audio_url': rawVal['audio_url'] ?? rawVal['audioUrl'],
          'part_of_speech': rawVal['part_of_speech'] ?? rawVal['partOfSpeech'],
        };
        final word = NovelWord.fromMap(normalizedMap, entry.key.toString());
        final normalized = normalizeNovelWord(entry.key.toString());
        if (normalized.isNotEmpty) dictionary[normalized] = word;
      }
    }

    if (rawDict is Map) {
      parseDictionaryMap(rawDict);
    } else if (rawDict is String && rawDict.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawDict);
        if (decoded is Map) {
          parseDictionaryMap(decoded);
        }
      } catch (_) {}
    }

    final segments = <PodcastVideoSegment>[];
    final rawSegments = map['video_segments'] ?? map['videoSegments'];
    final singleVideoUrl = (map['video_url'] ?? map['videoUrl'])?.toString();

    void addSegmentFromMap(Map item, int idx) {
      final segMap = Map<String, dynamic>.from(item);
      final vUrl =
          (segMap['video_url'] ?? segMap['videoUrl'] ?? segMap['url'])
              ?.toString() ??
          '';
      if (vUrl.trim().isEmpty) return;

      double parseD(dynamic v, double fallback) {
        if (v == null) return fallback;
        if (v is num) return v.toDouble();
        return double.tryParse(v.toString()) ?? fallback;
      }

      final startSec = parseD(
        segMap['start_seconds'] ?? segMap['startSeconds'] ?? segMap['start'],
        0.0,
      );
      var endSec = parseD(
        segMap['end_seconds'] ?? segMap['endSeconds'] ?? segMap['end'],
        0.0,
      );
      if (endSec <= startSec) {
        endSec = duration > 0 ? duration.toDouble() : 999999.0;
      }

      segments.add(
        PodcastVideoSegment(
          id: segMap['id']?.toString() ?? 'seg-$idx',
          videoUrl: vUrl.trim(),
          startSeconds: startSec,
          endSeconds: endSec,
          title: segMap['title']?.toString(),
          thumbnailUrl: (segMap['thumbnail_url'] ?? segMap['thumbnailUrl'])
              ?.toString(),
        ),
      );
    }

    if (rawSegments is List) {
      for (int i = 0; i < rawSegments.length; i++) {
        final item = rawSegments[i];
        if (item is Map) {
          addSegmentFromMap(item, i);
        } else if (item is String && item.trim().startsWith('http')) {
          segments.add(
            PodcastVideoSegment(
              id: 'seg-$i',
              videoUrl: item.trim(),
              startSeconds: 0,
              endSeconds: duration > 0 ? duration.toDouble() : 999999.0,
            ),
          );
        }
      }
    } else if (rawSegments is Map) {
      addSegmentFromMap(rawSegments, 0);
    } else if (rawSegments is String && rawSegments.trim().isNotEmpty) {
      final trimmed = rawSegments.trim();
      if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
        segments.add(
          PodcastVideoSegment(
            id: 'seg-0',
            videoUrl: trimmed,
            startSeconds: 0,
            endSeconds: duration > 0 ? duration.toDouble() : 999999.0,
          ),
        );
      } else {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is List) {
            for (int i = 0; i < decoded.length; i++) {
              if (decoded[i] is Map) addSegmentFromMap(decoded[i] as Map, i);
            }
          } else if (decoded is Map) {
            addSegmentFromMap(decoded, 0);
          }
        } catch (_) {}
      }
    }

    // Check singleVideoUrl fallback
    if (segments.isEmpty &&
        singleVideoUrl != null &&
        singleVideoUrl.trim().isNotEmpty) {
      segments.add(
        PodcastVideoSegment(
          id: 'seg-single',
          videoUrl: singleVideoUrl.trim(),
          startSeconds: 0,
          endSeconds: duration > 0 ? duration.toDouble() : 999999.0,
          title: 'فيديو الحلقة',
        ),
      );
    }

    DateTime? publishedDate;
    final dateRaw =
        map['created_at'] ?? map['createdAt'] ?? map['published_at'];
    if (dateRaw != null) {
      publishedDate = DateTime.tryParse(dateRaw.toString());
    }

    // Parse PDF attachments (supports pdf_attachments, pdfs, pdf_urls, pdf_url)
    final pdfAttachments = <PodcastPdfAttachment>[];
    final seenPdfUrls = <String>{};

    void addPdfAttachment(PodcastPdfAttachment att) {
      if (att.url.isEmpty || seenPdfUrls.contains(att.url)) return;
      seenPdfUrls.add(att.url);
      pdfAttachments.add(att);
    }

    void parsePdfRaw(dynamic raw) {
      if (raw == null) return;
      if (raw is String) {
        final trimmed = raw.trim();
        if (trimmed.isEmpty) return;
        if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
          try {
            parsePdfRaw(jsonDecode(trimmed));
            return;
          } catch (_) {}
        }
        addPdfAttachment(
          PodcastPdfAttachment(
            id: 'pdf-${pdfAttachments.length}',
            title: 'ملف PDF ${pdfAttachments.length + 1}',
            url: trimmed,
          ),
        );
      } else if (raw is List) {
        for (int i = 0; i < raw.length; i++) {
          final item = raw[i];
          if (item is Map) {
            addPdfAttachment(
              PodcastPdfAttachment.fromMap(
                Map<String, dynamic>.from(item),
                pdfAttachments.length,
              ),
            );
          } else if (item is String && item.trim().isNotEmpty) {
            addPdfAttachment(
              PodcastPdfAttachment(
                id: 'pdf-${pdfAttachments.length}',
                title: 'ملف PDF ${pdfAttachments.length + 1}',
                url: item.trim(),
              ),
            );
          }
        }
      } else if (raw is Map) {
        addPdfAttachment(
          PodcastPdfAttachment.fromMap(
            Map<String, dynamic>.from(raw),
            pdfAttachments.length,
          ),
        );
      }
    }

    parsePdfRaw(map['pdf_attachments'] ?? map['pdfAttachments']);
    parsePdfRaw(map['pdfs']);
    parsePdfRaw(map['pdf_urls'] ?? map['pdfUrls']);
    parsePdfRaw(map['pdf_url'] ?? map['pdfUrl']);

    // Parse Exam attachments (supports exams, exam_attachments, exam_id, quiz_id)
    final exams = <PodcastExamAttachment>[];
    final seenExamIds = <String>{};

    void addExamAttachment(PodcastExamAttachment att) {
      if (att.id.isEmpty || seenExamIds.contains(att.id)) return;
      seenExamIds.add(att.id);
      exams.add(att);
    }

    void parseExamRaw(dynamic raw) {
      if (raw == null) return;
      if (raw is String) {
        final trimmed = raw.trim();
        if (trimmed.isEmpty) return;
        if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
          try {
            parseExamRaw(jsonDecode(trimmed));
            return;
          } catch (_) {}
        }
        addExamAttachment(
          PodcastExamAttachment(
            id: trimmed,
            title: 'اختبار الحلقة ${exams.length + 1}',
          ),
        );
      } else if (raw is List) {
        for (int i = 0; i < raw.length; i++) {
          final item = raw[i];
          if (item is Map) {
            addExamAttachment(
              PodcastExamAttachment.fromMap(
                Map<String, dynamic>.from(item),
                exams.length,
              ),
            );
          } else if (item is String && item.trim().isNotEmpty) {
            addExamAttachment(
              PodcastExamAttachment(
                id: item.trim(),
                title: 'اختبار الحلقة ${exams.length + 1}',
              ),
            );
          }
        }
      } else if (raw is Map) {
        addExamAttachment(
          PodcastExamAttachment.fromMap(
            Map<String, dynamic>.from(raw),
            exams.length,
          ),
        );
      }
    }

    parseExamRaw(
      map['exams'] ?? map['exam_attachments'] ?? map['examAttachments'],
    );
    parseExamRaw(
      map['exam_id'] ?? map['examId'] ?? map['quiz_id'] ?? map['quizId'],
    );

    // Parse speaker names map (e.g. {"A": "Neil", "B": "Georgie"})
    final speakerNames = <String, String>{};
    final rawSpeakers =
        map['speaker_names'] ?? map['speakerNames'] ?? map['speakers'];
    if (rawSpeakers is Map) {
      for (final entry in rawSpeakers.entries) {
        final k = entry.key.toString().trim();
        final v = entry.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) speakerNames[k] = v;
      }
    } else if (rawSpeakers is String && rawSpeakers.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(rawSpeakers);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final k = entry.key.toString().trim();
            final v = entry.value?.toString().trim() ?? '';
            if (k.isNotEmpty && v.isNotEmpty) speakerNames[k] = v;
          }
        }
      } catch (_) {}
    }

    return PodcastEpisode(
      id: map['id']?.toString() ?? '',
      title: map['title']?.toString() ?? 'حلقة بدون عنوان',
      description: map['description']?.toString() ?? '',
      host: map['host']?.toString() ?? 'بودكاست Q360',
      audioUrl: (map['audio_url'] ?? map['audioUrl'])?.toString() ?? '',
      durationSeconds: duration,
      text: map['text']?.toString() ?? '',
      translation: map['translation']?.toString() ?? '',
      coverUrl: (map['cover_url'] ?? map['coverUrl'])?.toString(),
      audioTimestampsUrl:
          (map['audio_timestamps_url'] ?? map['audioTimestampsUrl'])
              ?.toString(),
      audioTimestampsData:
          map['audio_timestamps_data'] ?? map['audioTimestampsData'],
      videoSegments: segments,
      wordDictionary: dictionary,
      pdfAttachments: pdfAttachments,
      exams: exams,
      speakerNames: speakerNames,
      category: (map['category']?.toString().trim().isNotEmpty == true)
          ? map['category'].toString().trim()
          : 'تعليمي',
      publishedAt: publishedDate,
      isFeatured: map['is_featured'] == true || map['isFeatured'] == true,
      isAudiobook: map['is_audiobook'] == true ||
          map['isAudiobook'] == true || map['content_type'] == 'audiobook',
      textFileUrl: (map['text_file_url'] ?? map['textFileUrl'])?.toString(),
      overview: (map['overview'] ?? map['book_overview'] ?? map['about'])?.toString() ?? '',
      topics: (map['topics'] ?? map['what_it_covers'])?.toString() ?? '',
      chapterSummaries: parseChapterSummaries(
        map['chapter_summaries'] ?? map['chapterSummaries'],
      ),
      level: (map['level'] ?? '').toString(),
      levels: parseLevels(map['levels']),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'description': description,
    'host': host,
    'audio_url': audioUrl,
    'duration_seconds': durationSeconds,
    'text': text,
    'translation': translation,
    'cover_url': coverUrl,
    'audio_timestamps_url': audioTimestampsUrl,
    if (audioTimestampsData != null)
      'audio_timestamps_data': audioTimestampsData,
    'category': category,
    if (publishedAt != null) 'created_at': publishedAt!.toIso8601String(),
    'is_featured': isFeatured,
    'is_audiobook': isAudiobook,
    'content_type': isAudiobook ? 'audiobook' : 'podcast',
    'text_file_url': textFileUrl,
    'overview': overview,
    'topics': topics,
    'chapter_summaries': chapterSummaries,
    'level': level,
    'levels': contentLevels,
    'video_segments': videoSegments.map((s) => s.toMap()).toList(),
    'word_dictionary': wordDictionary.map((k, v) => MapEntry(k, v.toMap())),
    if (pdfAttachments.isNotEmpty)
      'pdf_attachments': pdfAttachments.map((p) => p.toMap()).toList(),
    if (exams.isNotEmpty) 'exams': exams.map((e) => e.toMap()).toList(),
    if (speakerNames.isNotEmpty) 'speaker_names': speakerNames,
  };
}
