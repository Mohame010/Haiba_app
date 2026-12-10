import 'package:hive_ce_flutter/hive_flutter.dart';

class NovelReaderPreferences {
  const NovelReaderPreferences({
    required this.fontSize,
    required this.pageColor,
    required this.textColor,
    this.backgroundPath,
    this.chapterPositions = const <String, int>{},
    this.chapterBookmarks = const <String, List<int>>{},
    this.chapterSyncOffsets = const <String, int>{},
    this.mixerOffsetX,
    this.mixerOffsetY,
    this.highlightColor = 0xFFFFE28A,
    this.englishFontSize = 19,
    this.arabicFontSize = 18,
    this.playbackRate = 1,
    this.wordPlaybackRate = 1,
    this.readerVoiceId = 'lucas',
    this.lastChapterId,
    this.selectedEditionLevel,
    this.readerTtsModelId,
  });

  final double fontSize;
  final int pageColor;
  final int textColor;
  final String? backgroundPath;
  final Map<String, int> chapterPositions;
  final Map<String, List<int>> chapterBookmarks;
  final Map<String, int> chapterSyncOffsets;
  final double? mixerOffsetX;
  final double? mixerOffsetY;
  final int highlightColor;
  final double englishFontSize;
  final double arabicFontSize;
  final double playbackRate;
  final double wordPlaybackRate;
  final String readerVoiceId;
  final String? lastChapterId;
  final String? selectedEditionLevel;
  final String? readerTtsModelId;

  factory NovelReaderPreferences.fromMap(Map map) => NovelReaderPreferences(
    fontSize: (map['fontSize'] as num?)?.toDouble() ?? 19,
    pageColor: (map['pageColor'] as num?)?.toInt() ?? 0xffFFFDF7,
    textColor: (map['textColor'] as num?)?.toInt() ?? 0xff17202A,
    backgroundPath: map['backgroundPath'] as String?,
    chapterPositions: {
      for (final entry in (map['chapterPositions'] as Map? ?? const {}).entries)
        entry.key.toString(): (entry.value as num?)?.toInt() ?? 0,
    },
    chapterBookmarks: {
      for (final entry in (map['chapterBookmarks'] as Map? ?? const {}).entries)
        entry.key.toString(): (entry.value as List? ?? const [])
            .whereType<num>()
            .map((value) => value.toInt())
            .toList(),
    },
    chapterSyncOffsets: {
      for (final entry
          in (map['chapterSyncOffsets'] as Map? ?? const {}).entries)
        entry.key.toString(): (entry.value as num?)?.toInt() ?? 0,
    },
    mixerOffsetX: (map['mixerOffsetX'] as num?)?.toDouble(),
    mixerOffsetY: (map['mixerOffsetY'] as num?)?.toDouble(),
    highlightColor: (map['highlightColor'] as num?)?.toInt() ?? 0xFFFFE28A,
    englishFontSize:
        (map['englishFontSize'] as num?)?.toDouble() ??
        (map['fontSize'] as num?)?.toDouble() ??
        19,
    arabicFontSize:
        (map['arabicFontSize'] as num?)?.toDouble() ??
        (map['fontSize'] as num?)?.toDouble() ??
        18,
    playbackRate: (map['playbackRate'] as num?)?.toDouble() ?? 1,
    wordPlaybackRate: (map['wordPlaybackRate'] as num?)?.toDouble() ?? 1,
    readerVoiceId: map['readerVoiceId']?.toString() ?? 'lucas',
    lastChapterId: map['lastChapterId']?.toString(),
    selectedEditionLevel: map['selectedEditionLevel']?.toString(),
    readerTtsModelId: map['readerTtsModelId']?.toString(),
  );

  Map<String, Object?> toMap() => {
    'fontSize': fontSize,
    'pageColor': pageColor,
    'textColor': textColor,
    'backgroundPath': backgroundPath,
    'chapterPositions': chapterPositions,
    'chapterBookmarks': chapterBookmarks,
    'chapterSyncOffsets': chapterSyncOffsets,
    'mixerOffsetX': mixerOffsetX,
    'mixerOffsetY': mixerOffsetY,
    'highlightColor': highlightColor,
    'englishFontSize': englishFontSize,
    'arabicFontSize': arabicFontSize,
    'playbackRate': playbackRate,
    'wordPlaybackRate': wordPlaybackRate,
    'readerVoiceId': readerVoiceId,
    'lastChapterId': lastChapterId,
    'selectedEditionLevel': selectedEditionLevel,
    'readerTtsModelId': readerTtsModelId,
  };
}

class NovelReaderPreferencesStore {
  static const _boxName = 'novel_reader_preferences';
  static const _firstMinuteCelebratedKey = '__hayba_first_minute_celebrated__';
  static const _milestoneSecondsKey = '__hayba_milestone_listening_seconds__';
  static const _milestoneRewardedSecondsKey =
      '__hayba_milestone_rewarded_listening_seconds__';

  Future<NovelReaderPreferences?> load(String novelId) async {
    final box = await _openBox();
    final raw = box.get(novelId);
    if (raw is! Map) return null;
    return NovelReaderPreferences.fromMap(raw);
  }

  Future<void> save(String novelId, NovelReaderPreferences settings) async {
    final box = await _openBox();
    await box.put(novelId, settings.toMap());
  }

  Future<({bool celebrated, int seconds, int rewardedSeconds})>
  loadListeningMilestone({String? scope}) async {
    final box = await _openBox();
    final celebratedKey = _scopedKey(_firstMinuteCelebratedKey, scope);
    final secondsKey = _scopedKey(_milestoneSecondsKey, scope);
    final rewardedSecondsKey = _scopedKey(_milestoneRewardedSecondsKey, scope);
    final celebrated = box.get(celebratedKey) == true;
    final seconds = (box.get(secondsKey) as num?)?.toInt() ?? 0;
    final rewardedSeconds = (box.get(rewardedSecondsKey) as num?)?.toInt() ?? 0;
    return (
      celebrated: celebrated,
      seconds: seconds,
      rewardedSeconds: rewardedSeconds,
    );
  }

  Future<void> saveListeningMilestone({
    required bool celebrated,
    required int seconds,
    required int rewardedSeconds,
    String? scope,
  }) async {
    final box = await _openBox();
    await box.put(_scopedKey(_firstMinuteCelebratedKey, scope), celebrated);
    await box.put(_scopedKey(_milestoneSecondsKey, scope), seconds);
    await box.put(
      _scopedKey(_milestoneRewardedSecondsKey, scope),
      rewardedSeconds,
    );
  }

  String _scopedKey(String key, String? scope) =>
      scope == null ? key : '$key:$scope';

  Future<Box<dynamic>> _openBox() async {
    if (Hive.isBoxOpen(_boxName)) return Hive.box<dynamic>(_boxName);
    return Hive.openBox<dynamic>(_boxName);
  }
}
