import 'dart:convert';
import 'dart:math' as math;

import 'package:hive_ce_flutter/hive_flutter.dart';

import '../../study/data/ai_assistant_service.dart';
import '../domain/novel_entities.dart';
import '../domain/novel_word_normalizer.dart';

enum VocabularyQuestionKind {
  listenType, // سامعني ؟ - اسمع واكتب الكلمة بالإنجليزية
  listenChoose, // سامعني ؟ - اسمع واختر الكلمة الصحيحة
  listenMeaning, // سامعني ؟ - اسمع واكتب معناها بالعربية
  contextMeaning, // الكلمة في جملة - حدد معناها
  writeSentence; // استخدم الكلمة في جملة من عندك وصححها

  String get badgeLabel {
    switch (this) {
      case VocabularyQuestionKind.listenType:
      case VocabularyQuestionKind.listenChoose:
      case VocabularyQuestionKind.listenMeaning:
        return 'لعبة سامعني ؟ 🎧';
      case VocabularyQuestionKind.contextMeaning:
        return 'الكلمة في سياق 📖';
      case VocabularyQuestionKind.writeSentence:
        return 'تحدي الجملة ✍️';
    }
  }

  String get stageTitle {
    switch (this) {
      case VocabularyQuestionKind.listenType:
        return 'اسمع الكلمة واكتبها بالإنجليزية';
      case VocabularyQuestionKind.listenChoose:
        return 'اسمع الكلمة واختر الكلمة الصحيحة';
      case VocabularyQuestionKind.listenMeaning:
        return 'اسمع الكلمة واكتب معناها بالعربية';
      case VocabularyQuestionKind.contextMeaning:
        return 'اقرأ الجملة وحدد معنى الكلمة المظللة';
      case VocabularyQuestionKind.writeSentence:
        return 'ضع الكلمة في جملة إنجليزية مفيدة';
    }
  }

  static VocabularyQuestionKind fromName(String? raw) {
    for (final value in VocabularyQuestionKind.values) {
      if (value.name == raw) return value;
    }
    return VocabularyQuestionKind.listenChoose;
  }
}

class VocabularyInteractiveQuestion {
  const VocabularyInteractiveQuestion({
    required this.id,
    required this.kind,
    required this.word,
    required this.arabicMeaning,
    this.phonetic = '',
    this.promptArabic = '',
    this.sentence = '',
    this.options = const [],
    this.correctIndex = 0,
    this.acceptedAnswers = const [],
    this.explanation = '',
  });

  final String id;
  final VocabularyQuestionKind kind;
  final String word;
  final String arabicMeaning;
  final String phonetic;
  final String promptArabic;
  final String sentence;
  final List<String> options;
  final int correctIndex;
  final List<String> acceptedAnswers;
  final String explanation;

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind.name,
        'word': word,
        'arabic_meaning': arabicMeaning,
        'phonetic': phonetic,
        'prompt_arabic': promptArabic,
        'sentence': sentence,
        'options': options,
        'correct_index': correctIndex,
        'accepted_answers': acceptedAnswers,
        'explanation': explanation,
      };

  factory VocabularyInteractiveQuestion.fromMap(Map<String, dynamic> map) {
    final rawOptions = map['options'];
    final rawAccepted = map['accepted_answers'];
    return VocabularyInteractiveQuestion(
      id: map['id']?.toString() ?? '',
      kind: VocabularyQuestionKind.fromName(map['kind']?.toString()),
      word: map['word']?.toString() ?? '',
      arabicMeaning: map['arabic_meaning']?.toString() ?? '',
      phonetic: map['phonetic']?.toString() ?? '',
      promptArabic: map['prompt_arabic']?.toString() ?? '',
      sentence: map['sentence']?.toString() ?? '',
      options: rawOptions is List
          ? rawOptions.map((e) => e.toString()).toList(growable: false)
          : const [],
      correctIndex: (map['correct_index'] as num?)?.toInt() ?? 0,
      acceptedAnswers: rawAccepted is List
          ? rawAccepted.map((e) => e.toString()).toList(growable: false)
          : const [],
      explanation: map['explanation']?.toString() ?? '',
    );
  }
}

class VocabularyExamRecord {
  const VocabularyExamRecord({
    required this.id,
    required this.title,
    required this.language,
    required this.createdAt,
    required this.questions,
    this.lastScore,
    this.bestScore,
    this.attemptsCount = 0,
    this.lastAttemptAt,
  });

  final String id;
  final String title;
  final String language;
  final DateTime createdAt;
  final List<VocabularyInteractiveQuestion> questions;
  final int? lastScore;
  final int? bestScore;
  final int attemptsCount;
  final DateTime? lastAttemptAt;

  int get totalQuestions => questions.length;

  VocabularyExamRecord copyWith({
    int? lastScore,
    int? bestScore,
    int? attemptsCount,
    DateTime? lastAttemptAt,
  }) {
    return VocabularyExamRecord(
      id: id,
      title: title,
      language: language,
      createdAt: createdAt,
      questions: questions,
      lastScore: lastScore ?? this.lastScore,
      bestScore: bestScore ?? this.bestScore,
      attemptsCount: attemptsCount ?? this.attemptsCount,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'language': language,
        'created_at': createdAt.toUtc().toIso8601String(),
        'questions': [for (final q in questions) q.toMap()],
        'last_score': lastScore,
        'best_score': bestScore,
        'attempts_count': attemptsCount,
        'last_attempt_at': lastAttemptAt?.toUtc().toIso8601String(),
      };

  factory VocabularyExamRecord.fromMap(Map<String, dynamic> map) {
    final rawQuestions = map['questions'];
    final questions = rawQuestions is List
        ? rawQuestions
            .whereType<Map>()
            .map(
              (item) => VocabularyInteractiveQuestion.fromMap(
                Map<String, dynamic>.from(item),
              ),
            )
            .where((q) => q.word.isNotEmpty)
            .toList(growable: false)
        : const <VocabularyInteractiveQuestion>[];

    return VocabularyExamRecord(
      id: map['id']?.toString() ?? '',
      title: map['title']?.toString() ?? 'امتحان الكلمات الذكي',
      language: map['language']?.toString() ?? 'ar',
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '')?.toLocal() ??
              DateTime.now(),
      questions: questions,
      lastScore: (map['last_score'] as num?)?.toInt(),
      bestScore: (map['best_score'] as num?)?.toInt(),
      attemptsCount: (map['attempts_count'] as num?)?.toInt() ?? 0,
      lastAttemptAt:
          DateTime.tryParse(map['last_attempt_at']?.toString() ?? '')
              ?.toLocal(),
    );
  }
}

class SentenceEvaluationResult {
  const SentenceEvaluationResult({
    required this.isCorrect,
    required this.score,
    required this.correctedSentence,
    required this.feedbackArabic,
    this.grammarTipArabic = '',
  });

  final bool isCorrect;
  final int score;
  final String correctedSentence;
  final String feedbackArabic;
  final String grammarTipArabic;
}

/// Generates and stores vocabulary exams locally. Gemini is used when the
/// learner explicitly requests a new exam or sentence evaluation, with smart
/// offline fallbacks so training never stalls.
class VocabularyQuizService {
  VocabularyQuizService._();
  static final instance = VocabularyQuizService._();
  static const _boxName = 'account_vocabulary_quizzes_v1';

  Future<Box<dynamic>> _box() async {
    if (Hive.isBoxOpen(_boxName)) return Hive.box<dynamic>(_boxName);
    return Hive.openBox<dynamic>(_boxName);
  }

  String _key(String userId, String language) => '$userId::$language';
  String _historyKey(String userId) => '$userId::interactive_exams_v2';

  Future<List<VocabularyExamRecord>> loadExams({
    required String userId,
  }) async {
    if (userId.trim().isEmpty) return const [];
    final box = await _box();
    final raw = box.get(_historyKey(userId));
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final records = decoded
          .whereType<Map>()
          .map(
            (item) =>
                VocabularyExamRecord.fromMap(Map<String, dynamic>.from(item)),
          )
          .where((exam) => exam.questions.isNotEmpty)
          .toList();
      records.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return records;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveExamsList(
    String userId,
    List<VocabularyExamRecord> exams,
  ) async {
    final box = await _box();
    await box.put(
      _historyKey(userId),
      jsonEncode([for (final e in exams) e.toMap()]),
    );
  }

  Future<void> deleteExam({
    required String userId,
    required String examId,
  }) async {
    final exams = await loadExams(userId: userId);
    exams.removeWhere((e) => e.id == examId);
    await _saveExamsList(userId, exams);
  }

  Future<({bool firstAttempt, int points, VocabularyExamRecord? updated})>
      saveExamResult({
    required String userId,
    required String examId,
    required int correctCount,
    required int totalCount,
  }) async {
    final exams = await loadExams(userId: userId);
    final idx = exams.indexWhere((e) => e.id == examId);
    if (idx == -1) {
      return (firstAttempt: false, points: 0, updated: null);
    }
    final existing = exams[idx];
    final firstAttempt = existing.attemptsCount == 0;
    final points = firstAttempt ? correctCount * 10 : 0;
    final nextBest = math.max(existing.bestScore ?? 0, correctCount);
    final updated = existing.copyWith(
      lastScore: correctCount,
      bestScore: nextBest,
      attemptsCount: existing.attemptsCount + 1,
      lastAttemptAt: DateTime.now(),
    );
    exams[idx] = updated;
    await _saveExamsList(userId, exams);
    return (firstAttempt: firstAttempt, points: points, updated: updated);
  }

  /// Generates a multi-stage interactive exam:
  /// 1) "سامعني ؟" Listen & Type English word
  /// 2) "سامعني ؟" Listen & Choose word
  /// 3) "سامعني ؟" Listen & Type Arabic meaning
  /// 4) Context sentence meaning MCQ
  /// 5) Write your own sentence (evaluated by AI)
  Future<VocabularyExamRecord> generateInteractiveExam({
    required String userId,
    required List<NovelWord> words,
    String language = 'ar',
    void Function(String status)? onStatusChanged,
  }) async {
    final cleanWords = <NovelWord>[];
    final seen = <String>{};
    for (final w in words) {
      final norm = normalizeNovelWord(w.word);
      if (norm.isEmpty || seen.contains(norm)) continue;
      if (w.arabicMeaning.trim().isEmpty ||
          w.arabicMeaning.contains('جاري البحث')) {
        continue;
      }
      seen.add(norm);
      cleanWords.add(w);
      if (cleanWords.length >= 25) break;
    }

    if (cleanWords.length < 2) {
      throw StateError('احفظ كلمتين على الأقل في القاموس لإنشاء امتحان.');
    }

    onStatusChanged?.call('جاري تحليل كلماتك المحفوظة وتصميم الأسئلة...');

    final rng = math.Random();
    final shuffled = List<NovelWord>.from(cleanWords)..shuffle(rng);
    final selected = shuffled.take(15).toList(growable: false);

    // Try enriching sentences with Gemini AI for contextMeaning questions.
    Map<String, String> aiSentences = {};
    try {
      onStatusChanged?.call('الذكاء الاصطناعي يصيغ جملاً سياقية شيقة لكلماتك...');
      aiSentences = await _generateContextSentencesWithAi(selected)
          .timeout(const Duration(seconds: 22));
    } catch (_) {
      // Graceful fallback: local context templates.
    }

    onStatusChanged?.call('جاري تجهيز تحديات "سامعني ؟" وتحدي الجمل...');

    final questions = <VocabularyInteractiveQuestion>[];
    final allWordsPool = cleanWords;

    // Distribute across all 5 engaging training stages
    final stageCycle = [
      VocabularyQuestionKind.listenChoose,
      VocabularyQuestionKind.listenType,
      VocabularyQuestionKind.listenMeaning,
      VocabularyQuestionKind.contextMeaning,
      VocabularyQuestionKind.writeSentence,
    ];

    // Cap writeSentence to max 2-3 questions so the quiz stays snappy & fun
    var writeSentenceCount = 0;

    for (var i = 0; i < selected.length; i++) {
      final w = selected[i];
      var kind = stageCycle[i % stageCycle.length];
      if (kind == VocabularyQuestionKind.writeSentence) {
        if (writeSentenceCount >= 2) {
          kind = VocabularyQuestionKind.contextMeaning;
        } else {
          writeSentenceCount++;
        }
      }

      final qId = 'vq_${DateTime.now().millisecondsSinceEpoch}_$i';
      final normWord = w.word.trim();
      final meaning = w.arabicMeaning.trim();
      final acceptedArabic = _extractAcceptedArabicMeanings(w);

      switch (kind) {
        case VocabularyQuestionKind.listenType:
          questions.add(
            VocabularyInteractiveQuestion(
              id: qId,
              kind: kind,
              word: normWord,
              arabicMeaning: meaning,
              phonetic: w.transcription,
              promptArabic:
                  'اضغط على زر الصوت واستمع جيدًا ثم اكتب الكلمة بالإنجليزية:',
              acceptedAnswers: [normWord.toLowerCase()],
              explanation: 'الكلمة الصحيحة هي "$normWord" ومعناها: $meaning',
            ),
          );
          break;

        case VocabularyQuestionKind.listenChoose:
          final distractors = _pickWordDistractors(w, allWordsPool, rng);
          final opts = [normWord, ...distractors]..shuffle(rng);
          questions.add(
            VocabularyInteractiveQuestion(
              id: qId,
              kind: kind,
              word: normWord,
              arabicMeaning: meaning,
              phonetic: w.transcription,
              promptArabic: 'استمع للنطق واختر الكلمة المطابقة للصوت:',
              options: opts,
              correctIndex: opts.indexOf(normWord),
              explanation: 'الكلمة المنطوقة هي "$normWord" وتعني "$meaning".',
            ),
          );
          break;

        case VocabularyQuestionKind.listenMeaning:
          questions.add(
            VocabularyInteractiveQuestion(
              id: qId,
              kind: kind,
              word: normWord,
              arabicMeaning: meaning,
              phonetic: w.transcription,
              promptArabic: 'استمع للكلمة جيدًا واكتب معناها بالعربية:',
              acceptedAnswers: acceptedArabic,
              explanation: 'معنى "$normWord" هو: $meaning',
            ),
          );
          break;

        case VocabularyQuestionKind.contextMeaning:
          final sentence = aiSentences[normalizeNovelWord(normWord)] ??
              _fallbackSentence(w);
          final meaningDistractors =
              _pickMeaningDistractors(w, allWordsPool, rng);
          final opts = [meaning, ...meaningDistractors]..shuffle(rng);
          questions.add(
            VocabularyInteractiveQuestion(
              id: qId,
              kind: kind,
              word: normWord,
              arabicMeaning: meaning,
              phonetic: w.transcription,
              promptArabic: 'ما معنى الكلمة المظللة في هذه الجملة؟',
              sentence: sentence,
              options: opts,
              correctIndex: opts.indexOf(meaning),
              explanation:
                  'في هذه الجملة تعني "$normWord": $meaning.',
            ),
          );
          break;

        case VocabularyQuestionKind.writeSentence:
          questions.add(
            VocabularyInteractiveQuestion(
              id: qId,
              kind: kind,
              word: normWord,
              arabicMeaning: meaning,
              phonetic: w.transcription,
              promptArabic:
                  'اكتب جملة إنجليزية صحيحة تستخدم فيها كلمة "$normWord" وسنصححها لك فورًا:',
              explanation: 'المعنى المقصود: $meaning',
            ),
          );
          break;
      }
    }

    final now = DateTime.now();
    final examNumber = (await loadExams(userId: userId)).length + 1;
    final exam = VocabularyExamRecord(
      id: 'exam_${now.millisecondsSinceEpoch}',
      title: 'امتحان الكلمات #$examNumber (${questions.length} أسئلة)',
      language: language,
      createdAt: now,
      questions: questions,
    );

    final existing = await loadExams(userId: userId);
    final updated = [exam, ...existing].take(30).toList(growable: false);
    await _saveExamsList(userId, updated);
    return exam;
  }

  Future<Map<String, String>> _generateContextSentencesWithAi(
    List<NovelWord> words,
  ) async {
    final wordList = words.map((w) => '${w.word} (${w.arabicMeaning})').join(', ');
    final prompt =
        'Write one short, clear, natural English sentence (8-14 words) for each word below, '
        'showing its exact meaning. Return ONLY a JSON object mapping each lowercase word to its sentence.\n'
        'Words: $wordList';
    final ai = AiAssistantService();
    try {
      final raw = await ai.ask(prompt, wordList, allowEnglish: true);
      final cleaned = raw
          .replaceAll('```json', '')
          .replaceAll('```', '')
          .trim();
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start == -1 || end <= start) return {};
      final decoded = jsonDecode(cleaned.substring(start, end + 1));
      if (decoded is! Map) return {};
      final map = <String, String>{};
      for (final entry in decoded.entries) {
        final k = normalizeNovelWord(entry.key.toString());
        final v = entry.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) {
          map[k] = v;
        }
      }
      return map;
    } finally {
      await ai.close();
    }
  }

  String _fallbackSentence(NovelWord word) {
    final w = word.word.trim();
    if (word.contextMeaning.trim().isNotEmpty &&
        word.contextMeaning.toLowerCase().contains(w.toLowerCase())) {
      return word.contextMeaning.trim();
    }
    return 'She tried to understand the true meaning of "$w" during the lesson.';
  }

  List<String> _pickWordDistractors(
    NovelWord target,
    List<NovelWord> pool,
    math.Random rng,
  ) {
    final targetNorm = normalizeNovelWord(target.word);
    final candidates = pool
        .where((w) => normalizeNovelWord(w.word) != targetNorm)
        .map((w) => w.word.trim())
        .toSet()
        .toList()
      ..shuffle(rng);
    final result = candidates.take(3).toList();
    const fallbackWords = ['harmony', 'journey', 'courage', 'wonder', 'silence'];
    for (final fb in fallbackWords) {
      if (result.length >= 3) break;
      if (fb != targetNorm && !result.contains(fb)) {
        result.add(fb);
      }
    }
    return result.take(3).toList(growable: false);
  }

  List<String> _pickMeaningDistractors(
    NovelWord target,
    List<NovelWord> pool,
    math.Random rng,
  ) {
    final targetMeaning = target.arabicMeaning.trim();
    final candidates = pool
        .map((w) => w.arabicMeaning.trim())
        .where(
          (m) =>
              m.isNotEmpty &&
              m != targetMeaning &&
              !m.contains('جاري البحث'),
        )
        .toSet()
        .toList()
      ..shuffle(rng);
    final result = candidates.take(3).toList();
    const fallbackMeanings = ['رحلة طويلة', 'شجاعة وإصرار', 'هدوء وسلام', 'اكتشاف جديد'];
    for (final fb in fallbackMeanings) {
      if (result.length >= 3) break;
      if (fb != targetMeaning && !result.contains(fb)) {
        result.add(fb);
      }
    }
    return result.take(3).toList(growable: false);
  }

  List<String> _extractAcceptedArabicMeanings(NovelWord word) {
    final set = <String>{};
    void addParts(String text) {
      for (final part in text.split(RegExp(r'[,،؛;/\-]+'))) {
        final clean = part.trim();
        if (clean.isNotEmpty) set.add(clean);
      }
    }

    addParts(word.arabicMeaning);
    for (final list in word.meanings.values) {
      for (final item in list) {
        addParts(item);
      }
    }
    return set.toList(growable: false);
  }

  /// Evaluates a learner's English sentence using Gemini AI with a fast
  /// heuristic fallback if offline or timed out.
  Future<SentenceEvaluationResult> evaluateUserSentence({
    required String targetWord,
    required String arabicMeaning,
    required String userSentence,
  }) async {
    final trimmed = userSentence.trim();
    if (trimmed.isEmpty) {
      return const SentenceEvaluationResult(
        isCorrect: false,
        score: 0,
        correctedSentence: '',
        feedbackArabic: 'اكتب جملة أولاً لتتمكن من تقييمها.',
      );
    }

    try {
      final prompt =
          'Evaluate the student\'s English sentence using the target word "$targetWord" (meaning: $arabicMeaning).\n'
          'Student sentence: "$trimmed"\n'
          'Return ONLY a JSON object with: '
          'isCorrect (boolean), score (0-100 int), correctedSentence (string), '
          'feedbackArabic (short encouraging feedback in Arabic), grammarTipArabic (short tip in Arabic).';
      final ai = AiAssistantService();
      try {
        final raw = await ai
            .ask(prompt, trimmed, allowEnglish: true)
            .timeout(const Duration(seconds: 18));
        final cleaned = raw
            .replaceAll('```json', '')
            .replaceAll('```', '')
            .trim();
        final start = cleaned.indexOf('{');
        final end = cleaned.lastIndexOf('}');
        if (start != -1 && end > start) {
          final decoded = jsonDecode(cleaned.substring(start, end + 1));
          if (decoded is Map) {
            return SentenceEvaluationResult(
              isCorrect: decoded['isCorrect'] == true,
              score: (decoded['score'] as num?)?.toInt() ?? 70,
              correctedSentence:
                  decoded['correctedSentence']?.toString().trim() ?? trimmed,
              feedbackArabic:
                  decoded['feedbackArabic']?.toString().trim() ??
                      'تم تقييم جملتك.',
              grammarTipArabic:
                  decoded['grammarTipArabic']?.toString().trim() ?? '',
            );
          }
        }
      } finally {
        await ai.close();
      }
    } catch (_) {
      // Fallback heuristic evaluation below
    }

    return _evaluateSentenceLocally(
      targetWord: targetWord,
      userSentence: trimmed,
    );
  }

  SentenceEvaluationResult _evaluateSentenceLocally({
    required String targetWord,
    required String userSentence,
  }) {
    final words = userSentence
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final lowerSentence = userSentence.toLowerCase();
    final lowerTarget = targetWord.toLowerCase().trim();
    final containsTarget = lowerSentence.contains(lowerTarget) ||
        (lowerTarget.length > 4 &&
            lowerSentence.contains(lowerTarget.substring(0, lowerTarget.length - 1)));

    var fixed = userSentence;
    if (fixed.isNotEmpty) {
      fixed = fixed[0].toUpperCase() + fixed.substring(1);
      if (!RegExp(r'[.!?]$').hasMatch(fixed)) {
        fixed = '$fixed.';
      }
    }

    if (!containsTarget) {
      return SentenceEvaluationResult(
        isCorrect: false,
        score: 30,
        correctedSentence: 'I learned how to use "$targetWord" in a clear sentence.',
        feedbackArabic: 'لم تستخدم الكلمة المطلوبة "$targetWord" داخل الجملة.',
        grammarTipArabic: 'تأكد من تضمين الكلمة نفسها أو تصريفها الصحيح في الجملة.',
      );
    }

    if (words.length < 3) {
      return SentenceEvaluationResult(
        isCorrect: false,
        score: 50,
        correctedSentence: fixed,
        feedbackArabic: 'جملة قصيرة جدًا! حاول تكوين جملة مكتملة من 4 كلمات على الأقل.',
        grammarTipArabic: 'الجملة الإنجليزية الكاملة تحتاج فاعل + فعل + تكملة واضحة.',
      );
    }

    final needsPunctuationFix = fixed != userSentence;
    return SentenceEvaluationResult(
      isCorrect: true,
      score: needsPunctuationFix ? 85 : 100,
      correctedSentence: fixed,
      feedbackArabic: needsPunctuationFix
          ? 'أحسنت! استخدام ممتاز للكلمة، مع تعديل بسيط في علامات الترقيم أو الحرف الأول.'
          : 'ممتاز جدًا! جملة صحيحة واستخدام رائع للكلمة.',
      grammarTipArabic: needsPunctuationFix
          ? 'ابدأ الجملة بحرف كبير (Capital) وأنهِها بنقطة.'
          : '',
    );
  }

  // Legacy methods preserved for compatibility
  Future<List<NovelChapterQuestion>> generate({
    required String userId,
    required List<NovelWord> words,
    required String language,
  }) async {
    final selected = words.take(50).toList(growable: false);
    if (selected.length < 2) {
      throw StateError('احفظ كلمتين على الأقل لإنشاء امتحان.');
    }
    final arabic = language == 'ar';
    final wordList = selected
        .map((word) => '${word.word} = ${word.arabicMeaning}')
        .join('\n');
    final prompt = arabic
        ? 'Create exactly ${selected.length.clamp(2, 50)} multiple-choice vocabulary questions in Arabic. '
            'Test the English words and meanings below. Return ONLY a JSON array with objects having '
            'question, options (4 strings), correctIndex (0-3), explanation.\n$wordList'
        : 'Create exactly ${selected.length.clamp(2, 50)} multiple-choice vocabulary questions in English. '
            'Test the words and meanings below. Return ONLY a JSON array with objects having '
            'question, options (4 strings), correctIndex (0-3), explanation.\n$wordList';
    final ai = AiAssistantService();
    try {
      final raw = await ai.ask(prompt, wordList, allowEnglish: true);
      final questions = AiAssistantService.parseQuizQuestions(
        raw,
        chapterId: 'vocabulary_${DateTime.now().millisecondsSinceEpoch}',
      );
      await _save(userId, language, questions);
      return questions;
    } finally {
      await ai.close();
    }
  }

  Future<void> _save(
    String userId,
    String language,
    List<NovelChapterQuestion> questions,
  ) async {
    final box = await _box();
    await box.put(
      _key(userId, language),
      jsonEncode({
        'language': language,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'questions': [
          for (final q in questions)
            {
              'id': q.id,
              'chapter_id': q.chapterId,
              'question': q.question,
              'options': q.options,
              'correct_index': q.correctIndex,
              'explanation': q.explanation,
              'sort_order': q.sortOrder,
            },
        ],
      }),
    );
  }

  Future<List<NovelChapterQuestion>> loadLatest({
    required String userId,
    required String language,
  }) async {
    final box = await _box();
    final raw = box.get(_key(userId, language));
    if (raw is! String) return const [];
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final rawQuestions = map['questions'];
      if (rawQuestions is! List) return const [];
      return rawQuestions
          .whereType<Map>()
          .map(
            (item) =>
                NovelChapterQuestion.fromMap(Map<String, dynamic>.from(item)),
          )
          .where((q) => q.question.isNotEmpty && q.options.length >= 2)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<({bool firstAttempt, int points})> saveResult({
    required String userId,
    required String language,
    required int correct,
    required int total,
  }) async {
    final box = await _box();
    final key = '${_key(userId, language)}::result';
    final first = box.get(key) == null;
    final points = first ? correct * 10 : 0;
    await box.put(
      key,
      jsonEncode({
        'correct': correct,
        'total': total,
        'points': points,
        'completed_at': DateTime.now().toUtc().toIso8601String(),
      }),
    );
    return (firstAttempt: first, points: points);
  }
}
