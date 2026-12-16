import 'dart:convert';

import '../../../novels/domain/novel_entities.dart';
import '../../../novels/domain/novel_word_normalizer.dart';
import '../../../podcasts/domain/entities/podcast_entity.dart';

class EducationalVideoEntity {
  const EducationalVideoEntity({
    required this.id,
    required this.title,
    required this.description,
    required this.speakerName,
    required this.category,
    required this.videoUrl,
    this.thumbnailUrl,
    this.durationSeconds = 0,
    this.subtitleText = '',
    this.subtitleUrl,
    this.translationText = '',
    this.timestampsData,
    this.timestampsUrl,
    this.wordDictionary = const {},
    this.speakerNames = const {},
    this.isFeatured = false,
    this.createdAt,
    this.pdfAttachments = const [],
    this.exams = const [],
  });

  final String id;
  final String title;
  final String description;
  final String speakerName;
  final String category;
  final String videoUrl;
  final String? thumbnailUrl;
  final int durationSeconds;
  final String subtitleText;
  final String? subtitleUrl;
  final String translationText;
  final dynamic timestampsData;
  final String? timestampsUrl;
  final Map<String, NovelWord> wordDictionary;
  final Map<String, String> speakerNames;
  final bool isFeatured;
  final DateTime? createdAt;
  final List<PodcastPdfAttachment> pdfAttachments;
  final List<PodcastExamAttachment> exams;

  String get durationFormatted {
    final minutes = durationSeconds ~/ 60;
    final seconds = durationSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  EducationalVideoEntity copyWith({
    String? subtitleText,
    dynamic timestampsData,
    List<PodcastPdfAttachment>? pdfAttachments,
  }) {
    return EducationalVideoEntity(
      id: id,
      title: title,
      description: description,
      speakerName: speakerName,
      category: category,
      videoUrl: videoUrl,
      thumbnailUrl: thumbnailUrl,
      durationSeconds: durationSeconds,
      subtitleText: subtitleText ?? this.subtitleText,
      subtitleUrl: subtitleUrl,
      translationText: translationText,
      timestampsData: timestampsData ?? this.timestampsData,
      timestampsUrl: timestampsUrl,
      wordDictionary: wordDictionary,
      speakerNames: speakerNames,
      isFeatured: isFeatured,
      createdAt: createdAt,
      pdfAttachments: pdfAttachments ?? this.pdfAttachments,
      exams: exams,
    );
  }

  /// Adapts this educational video to [PodcastEpisode] so we can reuse
  /// [PodcastTeleprompterText] with its themes, animations, and word-tap sync.
  PodcastEpisode toPodcastEpisode() {
    return PodcastEpisode(
      id: 'edu_video_$id',
      title: title,
      description: description,
      host: speakerName,
      audioUrl: videoUrl,
      durationSeconds: durationSeconds,
      text: subtitleText,
      // Educational-video translations are regenerated with contextual Gemini
      // so a stale machine translation cannot suppress the background worker.
      translation: '',
      coverUrl: thumbnailUrl,
      audioTimestampsUrl: timestampsUrl,
      audioTimestampsData: timestampsData,
      wordDictionary: wordDictionary,
      speakerNames: speakerNames,
      category: category,
      publishedAt: createdAt,
      isFeatured: isFeatured,
    );
  }

  factory EducationalVideoEntity.fromMap(Map<String, dynamic> map) {
    int parseInt(dynamic val) {
      if (val == null) return 0;
      if (val is num) return val.toInt();
      return int.tryParse(val.toString()) ?? 0;
    }

    final dictionary = <String, NovelWord>{};
    final rawDict = map['word_dictionary'] ?? map['wordDictionary'];
    if (rawDict is Map) {
      for (final entry in rawDict.entries) {
        if (entry.value is! Map) continue;
        final rawVal = Map<String, dynamic>.from(entry.value as Map);
        final word = NovelWord.fromMap(rawVal, entry.key.toString());
        final norm = normalizeNovelWord(entry.key.toString());
        if (norm.isNotEmpty) dictionary[norm] = word;
      }
    } else if (rawDict is String && rawDict.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawDict);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.value is! Map) continue;
            final word = NovelWord.fromMap(
              Map<String, dynamic>.from(entry.value as Map),
              entry.key.toString(),
            );
            final norm = normalizeNovelWord(entry.key.toString());
            if (norm.isNotEmpty) dictionary[norm] = word;
          }
        }
      } catch (_) {}
    }

    final speakers = <String, String>{};
    final pdfRaw = map['pdf_attachments'] ?? map['pdfs'] ?? map['pdf_urls'];
    final pdfs = <PodcastPdfAttachment>[];
    if (pdfRaw is List) {
      for (var i = 0; i < pdfRaw.length; i++) {
        final item = pdfRaw[i];
        if (item is Map) {
          pdfs.add(
            PodcastPdfAttachment.fromMap(Map<String, dynamic>.from(item), i),
          );
        } else if (item is String && item.trim().isNotEmpty) {
          pdfs.add(
            PodcastPdfAttachment(
              id: 'pdf-$i',
              title: 'ملف PDF ${i + 1}',
              url: item.trim(),
            ),
          );
        }
      }
    }
    final examRaw = map['exams'];
    final exams = <PodcastExamAttachment>[];
    if (examRaw is List) {
      for (var i = 0; i < examRaw.length; i++) {
        if (examRaw[i] is Map) {
          exams.add(
            PodcastExamAttachment.fromMap(
              Map<String, dynamic>.from(examRaw[i]),
              i,
            ),
          );
        }
      }
    }
    final rawSpeakers = map['speaker_names'] ?? map['speakerNames'];
    if (rawSpeakers is Map) {
      for (final entry in rawSpeakers.entries) {
        speakers[entry.key.toString()] = entry.value?.toString() ?? '';
      }
    }

    return EducationalVideoEntity(
      id: map['id']?.toString() ?? '',
      title: map['title']?.toString() ?? 'فيديو تعليمي',
      description: map['description']?.toString() ?? '',
      speakerName: map['speaker_name']?.toString() ?? '',
      category: map['category']?.toString() ?? 'مقابلات تعليمية',
      videoUrl: map['video_url']?.toString() ?? '',
      thumbnailUrl: map['thumbnail_url']?.toString(),
      durationSeconds: parseInt(map['duration_seconds']),
      subtitleText: map['subtitle_text']?.toString() ?? '',
      subtitleUrl: map['subtitle_url']?.toString(),
      translationText: map['translation_text']?.toString() ?? '',
      timestampsData: map['timestamps_json'] ?? map['timestamps_data'],
      timestampsUrl: map['timestamps_url']?.toString(),
      wordDictionary: dictionary,
      speakerNames: speakers,
      isFeatured: map['is_featured'] == true,
      createdAt: DateTime.tryParse(map['created_at']?.toString() ?? ''),
      pdfAttachments: pdfs,
      exams: exams,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'description': description,
    'speaker_name': speakerName,
    'category': category,
    'video_url': videoUrl,
    'thumbnail_url': thumbnailUrl,
    'duration_seconds': durationSeconds,
    'subtitle_text': subtitleText,
    'subtitle_url': subtitleUrl,
    'translation_text': translationText,
    'timestamps_json': timestampsData,
    'timestamps_url': timestampsUrl,
    'speaker_names': speakerNames,
    'is_featured': isFeatured,
    'created_at': createdAt?.toIso8601String(),
    'pdf_attachments': pdfAttachments.map((pdf) => pdf.toMap()).toList(),
    'exams': exams.map((exam) => exam.toMap()).toList(),
  };
}
