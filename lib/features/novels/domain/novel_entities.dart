import 'novel_word_normalizer.dart';

class Novel {
  const Novel({
    required this.id,
    required this.title,
    required this.description,
    required this.level,
    required this.coverUrl,
    required this.isFree,
    required this.chapters,
    this.chapterCount,
    this.availableLevels = const [],
    this.wordDictionary = const {},
    this.characters = const [],
    this.characterRelationships = const [],
    this.audioUrl,
    this.audioTimestampsUrl,
    this.audioRevision = 1,
    this.videoUrl,
    this.videoSegments = const [],
    this.summaryPdfUrl,
    this.summaryTitle,
    this.novelTextFileUrl,
    this.readerPdfPath,
    this.readerPdfPageOffsets = const [],
    this.hideChapterTab = false,
    this.resources = const [],
  });

  final String id;
  final String title;
  final String description;
  final String level;
  final String? coverUrl;
  final bool isFree;
  final List<NovelChapter> chapters;
  final int? chapterCount;
  final List<String> availableLevels;
  int get displayedChapterCount => chapterCount ?? chapters.length;
  final Map<String, NovelWord> wordDictionary;
  final List<NovelCharacter> characters;
  final List<NovelCharacterRelationship> characterRelationships;
  final String? audioUrl;
  final String? audioTimestampsUrl;
  final int audioRevision;
  final String? videoUrl;
  final List<NovelVideoSegment> videoSegments;
  final String? summaryPdfUrl;
  final String? summaryTitle;

  /// Optional URL for the canonical full novel text. When present, chapter
  /// text is parsed from this file and the database keeps only metadata and
  /// translations/questions/audio configuration.
  final String? novelTextFileUrl;
  final String? readerPdfPath;
  final List<int> readerPdfPageOffsets;
  final bool hideChapterTab;
  final List<NovelStudyResource> resources;

  factory Novel.fromMap(Map<String, dynamic> map) {
    final dictionary = <String, NovelWord>{};
    final rawDictionary = map['word_dictionary'];
    if (rawDictionary is Map) {
      for (final entry in rawDictionary.entries) {
        if (entry.value is! Map) continue;
        final word = NovelWord.fromMap(
          Map<String, dynamic>.from(entry.value as Map),
          entry.key.toString(),
        );
        final normalized = normalizeNovelWord(entry.key.toString());
        if (normalized.isNotEmpty) dictionary[normalized] = word;
      }
    }
    final chapters =
        ((map['novel_chapters'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (item) => NovelChapter.fromMap(Map<String, dynamic>.from(item)),
            )
            .toList()
          ..sort((first, second) => first.order.compareTo(second.order)));
    final characters =
        ((map['novel_characters'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (item) => NovelCharacter.fromMap(Map<String, dynamic>.from(item)),
            )
            .toList()
          ..sort(
            (first, second) => first.sortOrder.compareTo(second.sortOrder),
          ));
    final characterRelationships =
        ((map['novel_character_relationships'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (item) => NovelCharacterRelationship.fromMap(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList()
          ..sort(
            (first, second) => first.sortOrder.compareTo(second.sortOrder),
          ));
    final resources =
        (((map['novel_resources'] ?? map['resources']) as List? ?? const [])
            .whereType<Map>()
            .map(
              (item) =>
                  NovelStudyResource.fromMap(Map<String, dynamic>.from(item)),
            )
            .where((item) => item.url.isNotEmpty)
            .toList()
          ..sort(
            (first, second) => first.sortOrder.compareTo(second.sortOrder),
          ));
    return Novel(
      id: map['id'].toString(),
      title: map['title']?.toString() ?? 'رواية بدون عنوان',
      description: map['description']?.toString() ?? '',
      level: map['level']?.toString() ?? 'beginner',
      coverUrl: map['cover_url']?.toString(),
      isFree: map['is_free'] == true,
      wordDictionary: dictionary,
      characters: characters,
      characterRelationships: characterRelationships,
      audioUrl: map['audio_url']?.toString(),
      audioTimestampsUrl: map['audio_timestamps_url']?.toString(),
      audioRevision: (map['audio_revision'] as num?)?.toInt() ?? 1,
      videoUrl: map['video_url']?.toString(),
      videoSegments: NovelVideoSegment.parseList(
        map['video_segments'] ?? map['video_url'],
        defaultVideoUrl: map['video_url']?.toString(),
      ),
      summaryPdfUrl: map['summary_pdf_url']?.toString(),
      summaryTitle: map['summary_title']?.toString(),
      novelTextFileUrl: (map['novel_text_file_url'] ?? map['text_file_url'])
          ?.toString(),
      readerPdfPath: map['reader_pdf_path']?.toString(),
      readerPdfPageOffsets:
          (map['reader_pdf_page_offsets'] as List? ?? const [])
              .whereType<num>()
              .map((value) => value.toInt())
              .toList(growable: false),
      hideChapterTab: map['hide_chapter_tab'] == true,
      resources: resources,
      chapters: chapters,
      chapterCount: (map['chapter_count'] as num?)?.toInt(),
      availableLevels: (map['_available_levels'] as List? ?? const [])
          .map((value) => value.toString())
          .where((value) => value.trim().isNotEmpty)
          .toList(growable: false),
    );
  }
}

class NovelCharacter {
  const NovelCharacter({
    required this.id,
    required this.name,
    required this.roleSummary,
    required this.sortOrder,
    this.biography = '',
    this.originalName,
  });

  final String id;
  final String name;
  final String? originalName;
  final String roleSummary;
  final int sortOrder;
  final String biography;

  factory NovelCharacter.fromMap(Map<String, dynamic> map) {
    final name = map['name']?.toString().trim() ?? '';
    return NovelCharacter(
      id: map['id']?.toString() ?? name,
      name: name,
      originalName: map['original_name']?.toString(),
      roleSummary: map['role_summary']?.toString() ?? '',
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      biography: map['biography']?.toString() ?? '',
    );
  }
}

class NovelCharacterRelationship {
  const NovelCharacterRelationship({
    required this.id,
    required this.sourceCharacterId,
    required this.targetCharacterId,
    required this.relationshipLabel,
    required this.impactSummary,
    required this.sortOrder,
  });

  final String id;
  final String sourceCharacterId;
  final String targetCharacterId;
  final String relationshipLabel;
  final String impactSummary;
  final int sortOrder;

  factory NovelCharacterRelationship.fromMap(Map<String, dynamic> map) =>
      NovelCharacterRelationship(
        id: map['id']?.toString() ?? '',
        sourceCharacterId: map['source_character_id']?.toString() ?? '',
        targetCharacterId: map['target_character_id']?.toString() ?? '',
        relationshipLabel: map['relationship_label']?.toString() ?? '',
        impactSummary: map['impact_summary']?.toString() ?? '',
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      );
}

class NovelChapter {
  const NovelChapter({
    required this.id,
    required this.title,
    required this.order,
    required this.text,
    required this.translation,
    required this.audioUrl,
    this.audioTimestampsUrl,
    this.audioRevision = 1,
    this.recordedAudioConfigured = false,
    this.recordedAudioError,
    this.audioStoragePath,
    this.audioTimestampsStoragePath,
    this.videoUrl,
    this.videoSegments = const [],
    this.summaryPoints = const [],
    this.summaryPdfUrl,
    this.questions = const [],
  });

  final String id;
  final String title;
  final int order;
  final String text;
  final String translation;
  final String? audioUrl;
  final String? audioTimestampsUrl;
  final int audioRevision;
  final bool recordedAudioConfigured;
  final String? recordedAudioError;
  final String? audioStoragePath;
  final String? audioTimestampsStoragePath;
  final String? videoUrl;
  final List<NovelVideoSegment> videoSegments;
  final List<String> summaryPoints;
  final String? summaryPdfUrl;
  final List<NovelChapterQuestion> questions;

  /// Whether this chapter has pre-generated audio + timestamps available
  /// on the server, ready for instant playback.
  bool get hasPreGeneratedAudio => audioUrl != null && audioUrl!.isNotEmpty;

  bool get hasTextSynchronization => audioTimestampsUrl?.isNotEmpty == true;

  bool get hasRecordedAudioConfigured =>
      recordedAudioConfigured ||
      hasPreGeneratedAudio ||
      audioStoragePath?.isNotEmpty == true;

  NovelChapter copyWith({
    String? audioUrl,
    String? audioTimestampsUrl,
    List<NovelChapterQuestion>? questions,
  }) => NovelChapter(
    id: id,
    title: title,
    order: order,
    text: text,
    translation: translation,
    audioUrl: audioUrl ?? this.audioUrl,
    audioTimestampsUrl: audioTimestampsUrl ?? this.audioTimestampsUrl,
    audioRevision: audioRevision,
    recordedAudioConfigured: recordedAudioConfigured,
    recordedAudioError: recordedAudioError,
    audioStoragePath: audioStoragePath,
    audioTimestampsStoragePath: audioTimestampsStoragePath,
    videoUrl: videoUrl,
    videoSegments: videoSegments,
    summaryPoints: summaryPoints,
    summaryPdfUrl: summaryPdfUrl,
    questions: questions ?? this.questions,
  );

  factory NovelChapter.fromMap(Map<String, dynamic> map) {
    final rawPoints = map['summary_points'] ?? map['summary'];
    final summaryPoints = switch (rawPoints) {
      List() =>
        rawPoints
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false),
      String() =>
        rawPoints
            .split('\n')
            .map((e) => e.replaceFirst(RegExp(r'^[-*•]\s*'), '').trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false),
      _ => const <String>[],
    };
    final questions =
        (((map['novel_chapter_questions'] ?? map['questions']) as List? ??
                const [])
            .whereType<Map>()
            .map(
              (item) =>
                  NovelChapterQuestion.fromMap(Map<String, dynamic>.from(item)),
            )
            .where((q) => q.question.isNotEmpty && q.options.isNotEmpty)
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)));
    return NovelChapter(
      id: map['id'].toString(),
      title: map['title']?.toString() ?? 'Chapter',
      order: (map['sort_order'] as num?)?.toInt() ?? 0,
      text: map['text']?.toString() ?? '',
      translation: map['translation']?.toString() ?? '',
      audioUrl: map['audio_url']?.toString(),
      audioTimestampsUrl: map['audio_timestamps_url']?.toString(),
      audioRevision: (map['audio_revision'] as num?)?.toInt() ?? 1,
      recordedAudioConfigured:
          map['recorded_audio_configured'] == true ||
          (map['audio_storage_path']?.toString().isNotEmpty ?? false),
      recordedAudioError: map['recorded_audio_error']?.toString(),
      audioStoragePath: map['audio_storage_path']?.toString(),
      audioTimestampsStoragePath: map['audio_timestamps_storage_path']
          ?.toString(),
      videoUrl: map['video_url']?.toString(),
      videoSegments: NovelVideoSegment.parseList(
        map['video_segments'] ?? map['video_url'],
        defaultVideoUrl: map['video_url']?.toString(),
      ),
      summaryPoints: summaryPoints,
      summaryPdfUrl: map['summary_pdf_url']?.toString(),
      questions: questions,
    );
  }
}

class NovelVideoSegment {
  const NovelVideoSegment({
    required this.startSeconds,
    required this.endSeconds,
    required this.videoUrl,
    this.title,
  });

  final double startSeconds;
  final double endSeconds;
  final String videoUrl;
  final String? title;

  bool isActiveAt(double seconds) {
    if (endSeconds <= startSeconds) return true;
    return seconds >= startSeconds && seconds < endSeconds;
  }

  factory NovelVideoSegment.fromMap(Map<String, dynamic> map) {
    final start =
        (map['start_seconds'] ?? map['startSeconds'] ?? map['start'] ?? 0.0);
    final end = (map['end_seconds'] ?? map['endSeconds'] ?? map['end'] ?? 0.0);
    return NovelVideoSegment(
      startSeconds: start is num
          ? start.toDouble()
          : double.tryParse(start.toString()) ?? 0.0,
      endSeconds: end is num
          ? end.toDouble()
          : double.tryParse(end.toString()) ?? 0.0,
      videoUrl: (map['video_url'] ?? map['videoUrl'] ?? map['url'] ?? '')
          .toString(),
      title: map['title']?.toString(),
    );
  }

  static List<NovelVideoSegment> parseList(
    dynamic raw, {
    String? defaultVideoUrl,
  }) {
    final segments = <NovelVideoSegment>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          segments.add(
            NovelVideoSegment.fromMap(Map<String, dynamic>.from(item)),
          );
        } else if (item is String && item.trim().isNotEmpty) {
          segments.add(
            NovelVideoSegment(
              startSeconds: 0,
              endSeconds: 0,
              videoUrl: item.trim(),
            ),
          );
        }
      }
    } else if (raw is Map) {
      segments.add(NovelVideoSegment.fromMap(Map<String, dynamic>.from(raw)));
    } else if (raw is String && raw.trim().isNotEmpty) {
      segments.add(
        NovelVideoSegment(startSeconds: 0, endSeconds: 0, videoUrl: raw.trim()),
      );
    }

    if (segments.isEmpty &&
        defaultVideoUrl != null &&
        defaultVideoUrl.trim().isNotEmpty) {
      segments.add(
        NovelVideoSegment(
          startSeconds: 0,
          endSeconds: 0,
          videoUrl: defaultVideoUrl.trim(),
        ),
      );
    }
    return segments;
  }
}

class NovelWord {
  const NovelWord({
    required this.word,
    required this.arabicMeaning,
    required this.contextMeaning,
    required this.transcription,
    this.ukTranscription = '',
    this.usTranscription = '',
    this.novelTitle,
    this.chapterNumber,
    this.audioUrl,
    this.partOfSpeech,
    this.meanings = const {},
  });

  final String word;
  final String arabicMeaning;
  final String contextMeaning;
  final String transcription;
  final String ukTranscription;
  final String usTranscription;
  final String? novelTitle;
  final int? chapterNumber;
  final String? audioUrl;
  final String? partOfSpeech;
  final Map<String, List<String>> meanings;

  factory NovelWord.fromMap(Map<String, dynamic> map, String fallback) =>
      NovelWord(
        word: map['word']?.toString() ?? fallback,
        arabicMeaning:
            map['arabic_meaning']?.toString() ?? 'اضغط لمعرفة المعنى',
        contextMeaning: map['context_meaning']?.toString() ?? '',
        transcription: map['transcription']?.toString() ?? '',
        ukTranscription: map['uk_transcription']?.toString() ?? '',
        usTranscription: map['us_transcription']?.toString() ?? '',
        novelTitle: map['novel_title']?.toString(),
        chapterNumber: (map['chapter_number'] as num?)?.toInt(),
        audioUrl: map['audio_url']?.toString(),
        partOfSpeech: map['part_of_speech']?.toString(),
        meanings: _parseNovelWordMeanings(map['meanings']),
      );

  Map<String, dynamic> toMap() => {
    'word': word,
    'arabic_meaning': arabicMeaning,
    'context_meaning': contextMeaning,
    'transcription': transcription,
    if (ukTranscription.isNotEmpty) 'uk_transcription': ukTranscription,
    if (usTranscription.isNotEmpty) 'us_transcription': usTranscription,
    if (novelTitle != null) 'novel_title': novelTitle,
    if (chapterNumber != null) 'chapter_number': chapterNumber,
    if (audioUrl != null) 'audio_url': audioUrl,
    if (partOfSpeech != null) 'part_of_speech': partOfSpeech,
    if (meanings.isNotEmpty) 'meanings': meanings,
  };
}

Map<String, List<String>> _parseNovelWordMeanings(dynamic raw) {
  if (raw is! Map) return const {};
  return {
    for (final entry in raw.entries)
      if (entry.value is List)
        entry.key.toString(): (entry.value as List)
            .map((meaning) => meaning.toString())
            .where((meaning) => meaning.isNotEmpty)
            .toList(growable: false),
  };
}

class NovelSubscriptionPlan {
  const NovelSubscriptionPlan({
    required this.id,
    required this.name,
    required this.durationDays,
    required this.price,
    required this.currency,
    this.listeningLimitSeconds,
    this.listeningPeriod = 'unlimited',
    this.openNovelsLimit,
    this.openAllNovels = false,
    this.openPoetry = true,
    this.openPodcasts = true,
    this.podcastBackgroundPlayback = false,
    this.ocrDailyLimit,
    this.aiDailyLimit,
    this.isDiscount = false,
    this.oldPrice,
    this.discountLabel,
    this.unlimitedExams = true,
    this.giftCourseId,
    this.giftCourseTitle,
    this.giftCourseImage,
    this.description,
  });

  final String id;
  final String name;
  final int durationDays;
  final double price;
  final String currency;
  final int? listeningLimitSeconds;
  final String listeningPeriod;
  final int? openNovelsLimit;
  final bool openAllNovels;
  final bool openPoetry;
  final bool openPodcasts;
  final bool podcastBackgroundPlayback;
  final int? ocrDailyLimit;
  final int? aiDailyLimit;
  final bool isDiscount;
  final double? oldPrice;
  final String? discountLabel;
  final bool unlimitedExams;
  final String? giftCourseId;
  final String? giftCourseTitle;
  final String? giftCourseImage;
  final String? description;

  bool get isFree => price <= 0;

  bool get hasDiscount => isDiscount || (oldPrice != null && oldPrice! > price);

  bool get hasCourseGift =>
      (giftCourseTitle != null && giftCourseTitle!.trim().isNotEmpty) ||
      (giftCourseId != null && giftCourseId!.trim().isNotEmpty);

  factory NovelSubscriptionPlan.fromMap(Map<String, dynamic> map) {
    double? priceValue(dynamic value) => value is num
        ? value.toDouble()
        : double.tryParse(value?.toString() ?? '');
    final rawDiscount =
        map['is_discount'] == true || map['has_discount'] == true;
    final regularPrice = priceValue(map['price']) ?? 0;
    final discountedPrice =
        priceValue(map['new_price']) ?? priceValue(map['price_after']);
    final parsedPrice =
        rawDiscount &&
            discountedPrice != null &&
            discountedPrice > 0 &&
            discountedPrice < regularPrice
        ? discountedPrice
        : regularPrice;
    final parsedOldPrice =
        priceValue(map['old_price']) ?? priceValue(map['price_before']);
    final giftCourse = map['gift_course'] is Map
        ? Map<String, dynamic>.from(map['gift_course'] as Map)
        : null;
    final discountLabel =
        (map['discount_label'] ?? map['discount_name'] ?? map['offer_name'])
            ?.toString()
            .trim();
    return NovelSubscriptionPlan(
      id: map['id'].toString(),
      name: map['name']?.toString() ?? 'باقة روايات',
      durationDays: (map['duration_days'] as num?)?.toInt() ?? 30,
      price: parsedPrice,
      currency: map['currency']?.toString() ?? 'EGP',
      listeningLimitSeconds: (map['listening_limit_seconds'] as num?)?.toInt(),
      listeningPeriod: map['listening_period']?.toString() ?? 'unlimited',
      openNovelsLimit: (map['open_novels_limit'] as num?)?.toInt(),
      openAllNovels: map['open_all_novels'] == true,
      openPoetry: map['open_poetry'] != false,
      openPodcasts: map['open_podcasts'] != false,
      podcastBackgroundPlayback:
          map['podcast_background_playback'] == true ||
          map['allow_podcast_background'] == true,
      ocrDailyLimit: (map['ocr_daily_limit'] as num?)?.toInt(),
      aiDailyLimit: (map['ai_daily_limit'] as num?)?.toInt(),
      isDiscount:
          rawDiscount ||
          (parsedOldPrice != null && parsedOldPrice > parsedPrice),
      oldPrice: parsedOldPrice,
      discountLabel: discountLabel != null && discountLabel.isNotEmpty
          ? discountLabel
          : null,
      unlimitedExams: map['unlimited_exams'] != false,
      giftCourseId: (map['gift_course_id'] ?? giftCourse?['id'])
          ?.toString()
          .trim(),
      giftCourseTitle:
          (map['gift_course_title'] ??
                  map['course_gift_title'] ??
                  giftCourse?['title'])
              ?.toString()
              .trim(),
      giftCourseImage: (map['gift_course_image'] ?? giftCourse?['image_url'])
          ?.toString()
          .trim(),
      description: map['description']?.toString(),
    );
  }
}

enum NovelResourceType { pdf, image }

class NovelStudyResource {
  const NovelStudyResource({
    required this.id,
    required this.title,
    required this.url,
    required this.type,
    this.description = '',
    this.category = 'summary',
    this.sortOrder = 0,
  });

  final String id;
  final String title;
  final String description;
  final String url;
  final NovelResourceType type;
  final String category;
  final int sortOrder;

  factory NovelStudyResource.fromMap(Map<String, dynamic> map) {
    final rawType = (map['resource_type'] ?? map['type'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
    final url = (map['file_url'] ?? map['url'] ?? '').toString().trim();
    final isImage =
        rawType == 'image' ||
        rawType == 'img' ||
        url.toLowerCase().endsWith('.png') ||
        url.toLowerCase().endsWith('.jpg') ||
        url.toLowerCase().endsWith('.jpeg') ||
        url.toLowerCase().endsWith('.webp');
    return NovelStudyResource(
      id: map['id']?.toString() ?? url,
      title: map['title']?.toString().trim() ?? 'ملف مراجعة',
      description: map['description']?.toString().trim() ?? '',
      url: url,
      type: isImage ? NovelResourceType.image : NovelResourceType.pdf,
      category: map['category']?.toString().trim() ?? 'summary',
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class NovelChapterQuestion {
  const NovelChapterQuestion({
    required this.id,
    required this.chapterId,
    required this.question,
    required this.options,
    required this.correctIndex,
    this.explanation = '',
    this.evidenceText,
    this.questionType = 'mcq',
    this.sortOrder = 0,
  });

  final String id;
  final String chapterId;
  final String question;
  final List<String> options;
  final int correctIndex;
  final String explanation;
  final String? evidenceText;
  final String questionType;
  final int sortOrder;

  Map<String, String> get explanationSections {
    final sections = <String, String>{};
    final pattern = RegExp(
      r'(?:^|\|)\s*(ANSWER_AR|EXPLANATION_AR|EXPLANATION_EN)\s*:\s*'
      r'(.*?)(?=\s*\|\s*(?:ANSWER_AR|EXPLANATION_AR|EXPLANATION_EN)\s*:|$)',
      caseSensitive: false,
      dotAll: true,
    );
    for (final match in pattern.allMatches(explanation)) {
      final value = match.group(2)?.trim() ?? '';
      if (value.isNotEmpty) {
        sections[match.group(1)!.toUpperCase()] = value;
      }
    }
    if (sections.isEmpty && explanation.trim().isNotEmpty) {
      sections['EXPLANATION_AR'] = explanation.trim();
    }
    return sections;
  }

  factory NovelChapterQuestion.fromMap(Map<String, dynamic> map) {
    final rawOptions = map['options'];
    final options = rawOptions is List
        ? rawOptions.map((e) => e.toString()).toList(growable: false)
        : const <String>[];
    final correctRaw =
        (map['correct_index'] ?? map['correctIndex'] ?? 0) as num;
    final safeCorrect = options.isEmpty
        ? 0
        : correctRaw.toInt().clamp(0, options.length - 1);
    return NovelChapterQuestion(
      id: map['id']?.toString() ?? '',
      chapterId: map['chapter_id']?.toString() ?? '',
      question: map['question']?.toString().trim() ?? '',
      options: options,
      correctIndex: safeCorrect,
      explanation: map['explanation']?.toString().trim() ?? '',
      evidenceText: (map['evidence_text'] ?? map['evidence_quote'])
          ?.toString()
          .trim(),
      questionType: map['question_type']?.toString().trim() ?? 'mcq',
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class NovelChapterQuizResult {
  const NovelChapterQuizResult({
    required this.chapterId,
    required this.correctCount,
    required this.totalCount,
    required this.updatedAt,
    this.answers = const {},
  });

  final String chapterId;
  final int correctCount;
  final int totalCount;
  final DateTime updatedAt;
  final Map<String, int> answers;

  double get ratio => totalCount <= 0 ? 0 : correctCount / totalCount;

  Map<String, dynamic> toMap() => {
    'chapter_id': chapterId,
    'correct_count': correctCount,
    'total_count': totalCount,
    'updated_at': updatedAt.toIso8601String(),
    'answers': answers,
  };

  factory NovelChapterQuizResult.fromMap(Map<String, dynamic> map) =>
      NovelChapterQuizResult(
        chapterId: map['chapter_id']?.toString() ?? '',
        correctCount: (map['correct_count'] as num?)?.toInt() ?? 0,
        totalCount: (map['total_count'] as num?)?.toInt() ?? 0,
        updatedAt:
            DateTime.tryParse(map['updated_at']?.toString() ?? '') ??
            DateTime.now(),
        answers: {
          for (final entry in (map['answers'] as Map? ?? const {}).entries)
            entry.key.toString(): (entry.value as num?)?.toInt() ?? -1,
        },
      );
}
