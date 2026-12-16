import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A single recorded user-AI turn for a study document.
class StudyAiTurn {
  const StudyAiTurn({
    required this.question,
    required this.answer,
    required this.pages,
    required this.timestampIso,
  });

  final String question;
  final String answer;
  final List<int> pages;
  final String timestampIso;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'question': question,
        'answer': answer,
        'pages': pages,
        'timestamp': timestampIso,
      };

  static StudyAiTurn? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final q = raw['question']?.toString().trim() ?? '';
    final a = raw['answer']?.toString().trim() ?? '';
    if (q.isEmpty || a.isEmpty) return null;
    final pagesList = (raw['pages'] as List?)
            ?.map((e) => int.tryParse(e.toString()) ?? -1)
            .where((e) => e > 0)
            .toList() ??
        const <int>[];
    return StudyAiTurn(
      question: q,
      answer: a,
      pages: pagesList,
      timestampIso: raw['timestamp']?.toString() ?? '',
    );
  }
}

/// Persistent local cache and simple context-selection algorithm that records
/// every user request and AI reply per document so each fresh hidden Gemini
/// session responds as part of one continuous chat.
class StudyAiConversationCache {
  StudyAiConversationCache._();

  static final StudyAiConversationCache instance = StudyAiConversationCache._();
  static const int _maxTurnsPerDoc = 30;
  static const int _historyCharBudget = 3600;
  static const int _pagesCharBudget = 8400;

  File? _file;
  Map<String, List<StudyAiTurn>>? _memory;

  static String docKeyFor(String rawKey) {
    final normalized = rawKey.trim().isEmpty ? 'default_study_doc' : rawKey.trim();
    return md5.convert(utf8.encode(normalized)).toString();
  }

  Future<void> _ensureLoaded() async {
    if (_memory != null) return;
    _memory = <String, List<StudyAiTurn>>{};
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/study_ai_memory_v1.json');
      if (!await _file!.exists()) return;
      final raw = await _file!.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final key = entry.key.toString();
        final list = entry.value;
        if (list is! List) continue;
        final turns = list
            .map(StudyAiTurn.fromJson)
            .whereType<StudyAiTurn>()
            .toList();
        if (turns.isNotEmpty) {
          _memory![key] = turns;
        }
      }
    } catch (e, st) {
      debugPrint('[StudyAiConversationCache] Failed to load cache: $e\n$st');
    }
  }

  Future<void> _persist() async {
    try {
      if (_file == null) {
        final dir = await getApplicationSupportDirectory();
        _file = File('${dir.path}/study_ai_memory_v1.json');
      }
      final payload = <String, dynamic>{
        for (final entry in (_memory ?? const {}).entries)
          entry.key: entry.value.map((t) => t.toJson()).toList(),
      };
      await _file!.writeAsString(jsonEncode(payload), flush: true);
    } catch (e, st) {
      debugPrint('[StudyAiConversationCache] Failed to persist cache: $e\n$st');
    }
  }

  /// Returns all cached turns (oldest -> newest) for [docKey].
  Future<List<StudyAiTurn>> getTurns(String docKey) async {
    await _ensureLoaded();
    return List<StudyAiTurn>.unmodifiable(_memory![docKey] ?? const []);
  }

  /// Records a completed user request + AI response in the local cache.
  Future<void> recordTurn({
    required String docKey,
    required String question,
    required String answer,
    required List<int> pages1Based,
  }) async {
    final q = question.trim();
    final a = answer.trim();
    if (q.isEmpty || a.isEmpty) return;
    await _ensureLoaded();
    final list = List<StudyAiTurn>.from(_memory![docKey] ?? const []);
    list.add(
      StudyAiTurn(
        question: q,
        answer: a,
        pages: pages1Based.toList()..sort(),
        timestampIso: DateTime.now().toIso8601String(),
      ),
    );
    if (list.length > _maxTurnsPerDoc) {
      list.removeRange(0, list.length - _maxTurnsPerDoc);
    }
    _memory![docKey] = list;
    await _persist();
  }

  /// Looks up a previously cached answer for the exact same normalized question
  /// and page set (optional fast local cache hit).
  Future<String?> findExactCachedAnswer({
    required String docKey,
    required String question,
    required List<int> pages1Based,
  }) async {
    await _ensureLoaded();
    final turns = _memory![docKey];
    if (turns == null || turns.isEmpty) return null;
    final normQ = _normalize(question);
    final sortedPages = pages1Based.toList()..sort();
    for (var i = turns.length - 1; i >= 0; i--) {
      final t = turns[i];
      if (_normalize(t.question) != normQ) continue;
      if (_sameIntList(t.pages, sortedPages)) {
        return t.answer;
      }
    }
    return null;
  }

  /// Builds a structured prompt context combining:
  /// 1. Relevant & recent conversation turns (newest prioritized) so a brand-new
  ///    Gemini WebView session continues the chat seamlessly.
  /// 2. The selected PDF page(s) text within the character budget.
  Future<String> buildContinuousContext({
    required String docKey,
    required String currentQuestion,
    required String pagesContent,
    List<StudyAiTurn> inMemoryTurns = const [],
    String? initialReferenceAnswer,
  }) async {
    await _ensureLoaded();
    final cachedTurns = _memory![docKey] ?? const <StudyAiTurn>[];
    final combinedTurns = _mergeTurns(cachedTurns, inMemoryTurns);
    final selectedTurns = _selectRelevantTurns(
      turns: combinedTurns,
      currentQuestion: currentQuestion,
    );

    final buffer = StringBuffer();
    if (initialReferenceAnswer != null &&
        initialReferenceAnswer.trim().isNotEmpty) {
      buffer
        ..writeln('الإجابة المرجعية الأساسية:')
        ..writeln(_truncate(initialReferenceAnswer.trim(), 1200))
        ..writeln();
    }

    if (selectedTurns.isNotEmpty) {
      buffer.writeln(
        'سجل طلبات الطالب السابقة وردودك (اقرأها لتفهم السياق وتكمل معه وكأنكما في شات واحد مستمر):',
      );
      var usedChars = 0;
      for (final turn in selectedTurns) {
        final qShort = _truncate(turn.question, 350);
        final aShort = _truncate(turn.answer, 650);
        final block = 'الطالب: $qShort\nالمساعد: $aShort\n';
        if (usedChars + block.length > _historyCharBudget && usedChars > 0) {
          break;
        }
        buffer.write(block);
        usedChars += block.length;
      }
      buffer.writeln();
    }

    final trimmedPages = pagesContent.trim();
    if (trimmedPages.isNotEmpty) {
      buffer
        ..writeln('نص الصفحات المحددة من ملف الدراسة:')
        ..writeln(_truncate(trimmedPages, _pagesCharBudget));
    }
    return buffer.toString().trim();
  }

  static List<StudyAiTurn> _mergeTurns(
    List<StudyAiTurn> cached,
    List<StudyAiTurn> inMemory,
  ) {
    final merged = <StudyAiTurn>[...cached];
    for (final turn in inMemory) {
      final duplicate = merged.any(
        (m) =>
            _normalize(m.question) == _normalize(turn.question) &&
            _normalize(m.answer) == _normalize(turn.answer),
      );
      if (!duplicate) merged.add(turn);
    }
    return merged;
  }

  /// Simple recency + keyword-relevance selector:
  /// Always keeps the last 3 turns in chronological order, plus up to 3 earlier
  /// turns that share meaningful keywords with [currentQuestion].
  static List<StudyAiTurn> _selectRelevantTurns({
    required List<StudyAiTurn> turns,
    required String currentQuestion,
  }) {
    if (turns.isEmpty) return const [];
    if (turns.length <= 4) return turns;

    final recentStart = turns.length - 3;
    final earlier = turns.sublist(0, recentStart);
    final recent = turns.sublist(recentStart);

    final keywords = _keywordsOf(currentQuestion);
    final scoredEarlier = <({int index, int score, StudyAiTurn turn})>[];
    for (var i = 0; i < earlier.length; i++) {
      final t = earlier[i];
      var score = 0;
      if (keywords.isNotEmpty) {
        final hay = '${t.question} ${t.answer}'.toLowerCase();
        for (final kw in keywords) {
          if (hay.contains(kw)) score++;
        }
      }
      if (score > 0) {
        scoredEarlier.add((index: i, score: score, turn: t));
      }
    }
    scoredEarlier.sort((a, b) => b.score.compareTo(a.score));
    final pickedEarlier = scoredEarlier.take(3).toList()
      ..sort((a, b) => a.index.compareTo(b.index));

    return [
      ...pickedEarlier.map((e) => e.turn),
      ...recent,
    ];
  }

  static Set<String> _keywordsOf(String text) {
    return text
        .toLowerCase()
        .split(RegExp(r'[\s\?\؟\.\,\،\!\:\-\(\)]+'))
        .where((w) => w.length >= 3)
        .toSet();
  }

  static String _normalize(String s) =>
      s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

  static bool _sameIntList(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String _truncate(String s, int maxLen) {
    if (s.length <= maxLen) return s;
    return '${s.substring(0, maxLen)}...';
  }
}
