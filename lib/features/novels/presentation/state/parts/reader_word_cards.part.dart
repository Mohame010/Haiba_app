part of '../novel_reader_state.dart';

extension _ReaderWordCards on NovelReaderState {
  Widget _buildWordLoadingCard(String word) => Directionality(
    textDirection: TextDirection.rtl,
    child: Shimmer.fromColors(
      baseColor: const Color(0xFFE8E8E8),
      highlightColor: Colors.white,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              word,
              style: const TextStyle(
                color: Color(0xff17202A),
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _wordShimmerBar(180, 20),
          const SizedBox(height: 8),
          _wordShimmerBar(120, 14),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: List.generate(
              4,
              (_) => const Padding(
                padding: EdgeInsetsDirectional.only(start: 12),
                child: CircleAvatar(radius: 18, backgroundColor: Colors.white),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _wordShimmerBar(double width, double height) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
    ),
  );

  Widget _buildWordErrorCard(
    String word,
    Object? error, {
    required VoidCallback onRetry,
  }) {
    final isNetworkIssue = _isNetworkError(error);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  word,
                  style: const TextStyle(
                    color: Color(0xff17202A),
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'IBM',
                  ),
                ),
              ),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isNetworkIssue
                      ? const Color(0xFFFFF7ED)
                      : const Color(0xFFFEF2F2),
                  shape: BoxShape.circle,
                ),
                child: NovelIcon(
                  isNetworkIssue
                      ? NovelIconKind.wifiOffRounded
                      : NovelIconKind.errorOutlineRounded,
                  size: 20,
                  color: isNetworkIssue
                      ? const Color(0xFFEA580C)
                      : const Color(0xFFDC2626),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: isNetworkIssue
                  ? const Color(0xFFFFFBEB)
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isNetworkIssue
                    ? const Color(0xFFFDE68A)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    NovelIcon(
                      isNetworkIssue
                          ? NovelIconKind.signalWifiBadRounded
                          : NovelIconKind.infoOutlineRounded,
                      size: 16,
                      color: isNetworkIssue
                          ? const Color(0xFFD97706)
                          : const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isNetworkIssue
                            ? 'يحتاج اتصال بالإنترنت'
                            : 'تعذر جلب معنى الكلمة',
                        style: TextStyle(
                          color: isNetworkIssue
                              ? const Color(0xFF9A3412)
                              : const Color(0xFF1E293B),
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          fontFamily: 'IBM',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  isNetworkIssue
                      ? 'يرجى التحقق من اتصال الشبكة والضغط على إعادة المحاولة.'
                      : 'حدث خطأ أثناء الاتصال بالقاموس. يرجى إعادة المحاولة.',
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 12,
                    fontFamily: 'IBM',
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: onRetry,
            icon: const NovelIcon(NovelIconKind.refreshRounded, size: 18),
            label: const Text(
              'إعادة المحاولة',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                fontFamily: 'IBM',
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF7C3AED),
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _isNetworkError(Object? error) {
    if (error == null) return true;
    final msg = error.toString().toLowerCase();
    return msg.contains('socket') ||
        msg.contains('لا يتوفر اتصال') ||
        msg.contains('network') ||
        msg.contains('connection') ||
        msg.contains('timeout') ||
        msg.contains('failed host lookup') ||
        msg.contains('offline') ||
        msg.contains('clientexception') ||
        msg.contains('handshake') ||
        msg.contains('http') ||
        msg.contains('os error') ||
        msg.contains('errno');
  }

  String _extractContextAround(int? start, int? end) {
    final content = _chapter?.text ?? '';
    if (content.isEmpty || start == null) return '';
    final s = math.max(0, start - 90);
    final e = math.min(content.length, (end ?? start) + 90);
    if (s >= e) return '';
    return content.substring(s, e).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Widget _buildWordCard(
    NovelWord word,
    Novel novel,
    BuildContext dialogContext, {
    required String selectedText,
    required int? sourceStart,
    required int? sourceEnd,
    String? contextOverride,
  }) {
    final contextText = contextOverride?.trim().isNotEmpty == true
        ? contextOverride!.trim()
        : _extractContextAround(sourceStart, sourceEnd);
    var speaking = false;
    var expandedSelectedText = false;
    final otherMeanings = [
      for (final entry in word.meanings.entries)
        if (entry.value
            .where((meaning) => meaning != word.arabicMeaning)
            .isNotEmpty)
          MapEntry(
            entry.key,
            entry.value
                .where((meaning) => meaning != word.arabicMeaning)
                .toList(growable: false),
          ),
    ];
    return StatefulBuilder(
      builder: (context, setCardState) => Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CompactExpandableText(
              text: selectedText,
              style: const TextStyle(
                color: Color(0xff17202A),
                fontSize: 22,
                fontWeight: FontWeight.w800,
                fontFamily: 'IBM',
                height: 1.25,
              ),
              actionColor: AppColors.primary,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.left,
              expanded: expandedSelectedText,
              onToggleExpanded: () => setCardState(
                () => expandedSelectedText = !expandedSelectedText,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'المعنى الشائع',
              style: TextStyle(
                color: Color(0xff64748B),
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFamily: 'IBM',
              ),
            ),
            Text(
              word.arabicMeaning,
              softWrap: true,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Color(0xff17202A),
                fontSize: 18,
                fontWeight: FontWeight.w700,
                fontFamily: 'IBM',
                height: 1.55,
              ),
            ),
            if (otherMeanings.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final entry in otherMeanings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text(
                    '${_meaningPartOfSpeechLabel(entry.key)}: '
                    '${entry.value.join('، ')}',
                    style: const TextStyle(
                      color: Color(0xff52606D),
                      fontSize: 13,
                      fontFamily: 'IBM',
                    ),
                  ),
                ),
            ],
            if (word.partOfSpeech != null && word.partOfSpeech!.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                'نوع الكلمة: ${_meaningPartOfSpeechLabel(word.partOfSpeech!)}',
                style: const TextStyle(
                  color: Color(0xff52606D),
                  fontSize: 13,
                  fontFamily: 'IBM',
                ),
              ),
            ] else if (word.contextMeaning.isNotEmpty &&
                word.contextMeaning != word.arabicMeaning) ...[
              const SizedBox(height: 3),
              Text(
                'في السياق: ${word.contextMeaning}',
                style: const TextStyle(
                  color: Color(0xff52606D),
                  fontSize: 13,
                  fontFamily: 'IBM',
                ),
              ),
            ],
            const SizedBox(height: 8),
            WordReasonContextCard(
              queryText: selectedText,
              sentenceContext: contextText,
              preloadedMeaning: word.arabicMeaning,
              onOpenAssistant: (answer) => _openNovelAiChat(
                selectedText: selectedText,
                sentence: contextText,
                initialAnswer: answer,
              ),
            ),
            const SizedBox(height: 8),
            WordOrSentenceTranscriptionSection(
              text: selectedText,
              ukPhonetic: word.ukTranscription,
              usPhonetic: word.usTranscription,
              fallbackPhonetic: word.transcription,
              initialAccent: _transcriptionAccent,
              onAccentChanged: (accent) => _transcriptionAccent = accent,
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'استمع',
                  onPressed: speaking
                      ? null
                      : () async {
                          setCardState(() => speaking = true);
                          var playbackStarted = false;
                          await _speakWord(
                            word.word,
                            sourceStart: sourceStart,
                            sourceEnd: sourceEnd,
                            onPlaybackStarted: () {
                              playbackStarted = true;
                              if (dialogContext.mounted) {
                                setCardState(() => speaking = false);
                              }
                            },
                          );
                          if (!playbackStarted && dialogContext.mounted) {
                            setCardState(() => speaking = false);
                          }
                        },
                  icon: speaking
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const NovelIcon(NovelIconKind.volumeUpRounded),
                ),
                PopupMenuButton<double>(
                  tooltip: 'سرعة نطق الكلمة',
                  initialValue: _wordPlaybackRate,
                  onSelected: _setWordPlaybackRate,
                  itemBuilder: (_) => [
                    for (final rate in [.5, .65, .75, .85, 1.0])
                      PopupMenuItem(
                        value: rate,
                        child: Text('${_formatPlaybackRate(rate)}x'),
                      ),
                  ],
                  child: SizedBox(
                    width: 44,
                    height: 48,
                    child: Center(
                      child: Text(
                        '${_formatPlaybackRate(_wordPlaybackRate)}x',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'حفظ الكلمة',
                  onPressed: () async {
                    await _repository.saveWord(
                      novelId: novel.id,
                      word: word,
                      novelTitle: novel.title,
                      chapterNumber: _chapter?.order ?? 0,
                    );
                    unawaited(_refreshSavedWordsCount());
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  },
                  icon: const NovelIcon(NovelIconKind.bookmarkAddRounded),
                ),
                IconButton(
                  tooltip: 'تمييز الكلمة',
                  onPressed: () async {
                    await _saveHighlight(word);
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  },
                  icon: const NovelIcon(NovelIconKind.highlightRounded),
                ),
                IconButton(
                  tooltip: 'ملاحظة',
                  onPressed: () => _editWordNote(word),
                  icon: const NovelIcon(NovelIconKind.stickyNote2Outlined),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openNovelAiChat({
    required String selectedText,
    required String sentence,
    required String initialAnswer,
  }) async {
    final novel = _novel;
    if (novel == null || !mounted) return;
    final contextText = [
      'Novel: ${novel.title}',
      'Word or phrase: $selectedText',
      'Initial explanation: ${initialAnswer.trim()}',
      'Sentence from the novel: ${sentence.trim()}',
      'Discussion request: Discuss this word or phrase more broadly. Explain '
          'its meaning, nuance, grammar, alternatives, and how the context '
          'would change with different wording. Invite follow-up questions.',
    ].join('\n');
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PdfAssistantChatScreen(
          initialAnswer: initialAnswer,
          studyContext: contextText,
          pageText: sentence,
          documentTitle: 'مناقشة الكلمة في الرواية مع الذكاء الاصطناعي',
        ),
      ),
    );
  }
}

String _meaningPartOfSpeechLabel(String partOfSpeech) =>
    switch (partOfSpeech.toLowerCase()) {
      'noun' => 'اسم',
      'verb' => 'فعل',
      'adjective' => 'صفة',
      'adverb' => 'حال',
      'pronoun' => 'ضمير',
      'preposition' => 'حرف جر',
      'conjunction' => 'حرف عطف',
      'interjection' => 'تعجب',
      _ => partOfSpeech,
    };
