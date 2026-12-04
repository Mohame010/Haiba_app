import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/network/internet_connection_mixin.dart';
import '../domain/novel_audio_timestamps.dart';
import '../../core/helpers/app_logger.dart';

NovelAudioTimingData _decodeAndParseNovelTimingPayload(
  ({String body, String chapterText}) input,
) {
  return parseNovelAudioTimings(
    jsonDecode(input.body),
    chapterText: input.chapterText,
  );
}

List<NovelAudioChapterRange> _decodeNovelAudioChapterRanges(
  ({String body, List<String> chapterTexts}) input,
) {
  return parseNovelAudioChapterRanges(
    jsonDecode(input.body),
    chapterTexts: input.chapterTexts,
  );
}

class NovelSpeechAudio {
  const NovelSpeechAudio({
    required this.path,
    required this.duration,
    required this.wordTimestamps,
    this.sourceAudioStart = Duration.zero,
    this.sourceAudioEnd,
    this.sourceAudioDuration,
  });

  final String path;
  final Duration duration;
  final List<WordTimestamp> wordTimestamps;
  final Duration sourceAudioStart;
  final Duration? sourceAudioEnd;
  final Duration? sourceAudioDuration;
}

class MediaPipeNovelAudioService with InternetConnectionMixin {
  MediaPipeNovelAudioService({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, Future<http.Response>> _serverDownloads = {};
  final Map<String, Future<void>> _filePreparations = {};
  final Map<String, Future<NovelSpeechAudio?>> _preparations = {};
  bool _disposed = false;
  String? _lastPreGeneratedAudioError;

  String? get lastPreGeneratedAudioError => _lastPreGeneratedAudioError;

  Future<List<NovelAudioChapterRange>> loadNovelAudioChapterRanges({
    required String timestampsUrl,
    required List<String> chapterTexts,
    required int assetRevision,
  }) async {
    _checkNotDisposed();
    final supportDirectory = await getApplicationSupportDirectory();
    final cacheDirectory = Directory(
      '${supportDirectory.path}${Platform.pathSeparator}novel_audio_cache',
    );
    await cacheDirectory.create(recursive: true);
    final timestampsHash = _urlHash('$timestampsUrl|$assetRevision');
    final timestampsFile = File(
      '${cacheDirectory.path}${Platform.pathSeparator}novel_timestamps_$timestampsHash.json',
    );
    await _ensureDownloadedFile(timestampsUrl, timestampsFile);
    final body = await timestampsFile.readAsString();
    return Isolate.run(
      () => _decodeNovelAudioChapterRanges((
        body: body,
        chapterTexts: chapterTexts,
      )),
    );
  }

  /// Downloads and caches pre-generated audio from the server.
  ///
  /// Returns [NovelSpeechAudio] with timestamps if both the audio file and
  /// timestamps JSON are successfully downloaded (or already cached).
  /// Returns `null` on failure and exposes the cause through
  /// [lastPreGeneratedAudioError]. A configured recording must not silently
  /// fall back to on-device TTS.
  Future<NovelSpeechAudio?> downloadPreGeneratedAudio({
    required String audioUrl,
    required String timestampsUrl,
    required String cacheId,
    required String chapterText,
    int assetRevision = 1,
  }) {
    final existing = _preparations[cacheId];
    if (existing != null) return existing;
    late Future<NovelSpeechAudio?> preparation;
    preparation = _downloadPreGeneratedAudio(
      audioUrl: audioUrl,
      timestampsUrl: timestampsUrl,
      cacheId: cacheId,
      chapterText: chapterText,
      assetRevision: assetRevision,
    ).whenComplete(() {
      if (identical(_preparations[cacheId], preparation)) {
        _preparations.remove(cacheId);
      }
    });
    _preparations[cacheId] = preparation;
    return preparation;
  }

  Future<NovelSpeechAudio?> _downloadPreGeneratedAudio({
    required String audioUrl,
    required String timestampsUrl,
    required String cacheId,
    required String chapterText,
    required int assetRevision,
  }) async {
    _checkNotDisposed();
    final stopwatch = Stopwatch()..start();
    _lastPreGeneratedAudioError = null;
    AppLogger.log(
      'Chapter preparation started: $cacheId; text=${chapterText.length} chars.',
      name: 'NOVEL_AUDIO',
    );
    // 1. Check local cache first.
    final cached = await loadCached(
      cacheId,
      audioUrl: audioUrl,
      timestampsUrl: timestampsUrl,
      assetRevision: assetRevision,
    );
    if (cached != null) {
      AppLogger.log(
        'Chapter cache hit: $cacheId; ${cached.wordTimestamps.length} timestamps, '
        '${cached.duration.inSeconds}s; ${stopwatch.elapsedMilliseconds}ms.',
        name: 'NOVEL_AUDIO',
      );
      return cached;
    }
    AppLogger.log('Chapter cache miss: $cacheId; downloading audio + timing JSON.', name: 'NOVEL_AUDIO');

    try {
      final supportDirectory = await getApplicationSupportDirectory();
      final safeId = cacheId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final cacheDirectory = Directory(
        '${supportDirectory.path}${Platform.pathSeparator}novel_audio_cache',
      );
      await cacheDirectory.create(recursive: true);
      final audioHash = _urlHash('$audioUrl|$assetRevision');
      final timestampsHash = _urlHash('$timestampsUrl|$assetRevision');
      final extension = _audioFileExtension(audioUrl);
      final audioFile = File(
        '${cacheDirectory.path}${Platform.pathSeparator}novel_asset_$audioHash$extension',
      );
      final timestampsFile = File(
        '${cacheDirectory.path}${Platform.pathSeparator}novel_timestamps_$timestampsHash.json',
      );
      final metadataFile = File(
        '${cacheDirectory.path}${Platform.pathSeparator}novel_timing_$safeId.json',
      );

      await Future.wait([
        _ensureDownloadedFile(audioUrl, audioFile),
        _ensureDownloadedFile(timestampsUrl, timestampsFile),
      ]);
      AppLogger.log(
        'Chapter files ready: $cacheId; audio=${await audioFile.length()} bytes, '
        'timestamps=${await timestampsFile.length()} bytes; ${stopwatch.elapsedMilliseconds}ms.',
        name: 'NOVEL_AUDIO',
      );

      // 3. Parse timestamps first to validate the format.
      AppLogger.log(
        'Validating timing JSON for $cacheId against ${chapterText.length} chapter characters.',
        name: 'NOVEL_AUDIO',
      );
      final timingBody = await timestampsFile.readAsString();
      final timingChapterText = chapterText;
      final timingData = await Isolate.run(
        () => _decodeAndParseNovelTimingPayload((
          body: timingBody,
          chapterText: timingChapterText,
        )),
      );
      AppLogger.log(
        'Timing JSON validated: $cacheId; ${timingData.words.length} words, '
        '${timingData.durationMs}ms audio duration; ${stopwatch.elapsedMilliseconds}ms.',
        name: 'NOVEL_AUDIO',
      );
      final timestamps = [
        for (final item in timingData.words)
          WordTimestamp(
            word: item.word,
            start: item.sourceStart,
            end: item.sourceEnd,
            startSeconds: item.startSeconds,
            endSeconds: item.endSeconds,
          ),
      ];

      // 4. Store chapter-specific timing metadata; audio and raw time-map
      // assets are shared by URL and revision across full-book chapters.
      final tempSuffix =
          '${DateTime.now().microsecondsSinceEpoch}_${identityHashCode(this)}';
      final metadataTemp = File('${metadataFile.path}.$tempSuffix.part');
      await metadataTemp.writeAsString(
        jsonEncode({
          'audioUrl': audioUrl,
          'timestampsUrl': timestampsUrl,
          'assetRevision': assetRevision,
          'durationMs': timingData.durationMs,
          'sourceAudioStartMs': timingData.sourceAudioStartMs,
          'sourceAudioEndMs': timingData.sourceAudioEndMs,
          'sourceAudioDurationMs': timingData.sourceAudioDurationMs,
          'timestamps': [for (final item in timingData.words) item.toMap()],
        }),
        flush: true,
      );
      if (await metadataFile.exists()) await metadataFile.delete();
      await metadataTemp.rename(metadataFile.path);

      AppLogger.log(
        'Chapter prepared and cached: $cacheId; ${stopwatch.elapsedMilliseconds}ms total.',
        name: 'NOVEL_AUDIO',
      );

      return NovelSpeechAudio(
        path: audioFile.path,
        duration: Duration(milliseconds: timingData.durationMs),
        wordTimestamps: timestamps,
        sourceAudioStart: Duration(milliseconds: timingData.sourceAudioStartMs),
        sourceAudioEnd: Duration(milliseconds: timingData.sourceAudioEndMs),
        sourceAudioDuration: Duration(
          milliseconds: timingData.sourceAudioDurationMs,
        ),
      );
    } catch (error) {
      _lastPreGeneratedAudioError = error.toString();
      AppLogger.log(
        'Chapter preparation failed: $cacheId; ${stopwatch.elapsedMilliseconds}ms.',
        name: 'NOVEL_AUDIO',
        error: error,
      );
      return null;
    }
  }

  Future<http.Response> _downloadOnce(String url) {
    final existing = _serverDownloads[url];
    if (existing != null) return existing;
    late Future<http.Response> request;
    request = runWithInternetConnection(
      () => _client.get(Uri.parse(url)),
    ).whenComplete(() {
      if (identical(_serverDownloads[url], request)) {
        _serverDownloads.remove(url);
      }
    });
    _serverDownloads[url] = request;
    return request;
  }

  Future<void> _ensureDownloadedFile(String url, File target) {
    final existing = _filePreparations[target.path];
    if (existing != null) return existing;
    late Future<void> preparation;
    preparation = _writeDownloadedFile(url, target).whenComplete(() {
      if (identical(_filePreparations[target.path], preparation)) {
        _filePreparations.remove(target.path);
      }
    });
    _filePreparations[target.path] = preparation;
    return preparation;
  }

  Future<void> _writeDownloadedFile(String url, File target) async {
    if (await target.exists()) {
      if (await target.length() > 0) return;
      await target.delete();
    }
    final response = await _downloadOnce(url);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'تعذر تنزيل ملف الرواية (${response.statusCode})',
        uri: Uri.tryParse(url),
      );
    }

    final temporary = File(
      '${target.path}.${DateTime.now().microsecondsSinceEpoch}.part',
    );
    try {
      await temporary.writeAsBytes(response.bodyBytes, flush: true);
      if (await target.exists() && await target.length() > 0) {
        await temporary.delete();
      } else {
        if (await target.exists()) await target.delete();
        await temporary.rename(target.path);
      }
    } catch (_) {
      if (await temporary.exists()) await temporary.delete();
      rethrow;
    }
  }

  Future<NovelSpeechAudio> synthesize(
    String text, {
    required String fileId,
    String voiceId = 'lucas',
  }) {
    throw UnsupportedError(
      'تم إيقاف القراءة الصوتية المحلية؛ استخدم تسجيل الفصل من السيرفر.',
    );
  }

  Future<NovelSpeechAudio> synthesizeWord({
    required String word,
    String voiceId = 'lucas',
  }) async {
    throw UnsupportedError(
      'تم إيقاف نطق الكلمات المحلي؛ استخدم صوت الكلمة من مصدر خارجي.',
    );
  }

  Future<NovelSpeechAudio?> loadCached(
    String fileId, {
    String? audioUrl,
    String? timestampsUrl,
    int assetRevision = 1,
  }) async {
    _checkNotDisposed();
    final supportDirectory = await getApplicationSupportDirectory();
    final safeFileId = fileId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final cacheDirectory = Directory(
      '${supportDirectory.path}${Platform.pathSeparator}novel_audio_cache',
    );
    if (!await cacheDirectory.exists()) return null;
    if (audioUrl != null && timestampsUrl != null) {
      final safeId = fileId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final assetHash = _urlHash('$audioUrl|$assetRevision');
      final extension = _audioFileExtension(audioUrl);
      final audioFile = File(
        '${cacheDirectory.path}${Platform.pathSeparator}novel_asset_$assetHash$extension',
      );
      final timestampsHash = _urlHash('$timestampsUrl|$assetRevision');
      final timestampsFile = File(
        '${cacheDirectory.path}${Platform.pathSeparator}novel_timestamps_$timestampsHash.json',
      );
      final metadataFile = File(
        '${cacheDirectory.path}${Platform.pathSeparator}novel_timing_$safeId.json',
      );
      if (await audioFile.exists() && await metadataFile.exists()) {
        try {
          final metadata = jsonDecode(await metadataFile.readAsString());
          if (metadata is Map &&
              await timestampsFile.exists() &&
              metadata['audioUrl'] == audioUrl &&
              metadata['timestampsUrl'] == timestampsUrl &&
              metadata['assetRevision'] == assetRevision) {
            return await _readCachedAudio(audioFile, metadataFile);
          }
        } catch (_) {
          // Ignore an invalid cache entry and download fresh assets.
        }
      }
      return null;
    }
    final prefix =
        '${cacheDirectory.path}${Platform.pathSeparator}novel_voice_$safeFileId.';
    File? file;
    await for (final entity in cacheDirectory.list()) {
      if (entity is File &&
          entity.path.startsWith(prefix) &&
          !entity.path.endsWith('.json') &&
          await File('${entity.path}.json').exists()) {
        file = entity;
        break;
      }
    }
    if (file == null) return null;
    return _readCachedAudio(file, File('${file.path}.json'));
  }

  Future<NovelSpeechAudio?> _readCachedAudio(
    File file,
    File metadataFile,
  ) async {
    if (!await file.exists() || !await metadataFile.exists()) return null;
    try {
      final metadata = jsonDecode(await metadataFile.readAsString());
      final timestamps = (metadata['timestamps'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (item) => WordTimestamp(
              word: item['word']?.toString() ?? '',
              start: (item['start'] as num?)?.toInt() ?? 0,
              end: (item['end'] as num?)?.toInt() ?? 0,
              startSeconds: (item['startSeconds'] as num?)?.toDouble() ?? 0,
              endSeconds: (item['endSeconds'] as num?)?.toDouble() ?? 0,
            ),
          )
          .toList();
      return NovelSpeechAudio(
        path: file.path,
        duration: Duration(
          milliseconds: (metadata['durationMs'] as num).toInt(),
        ),
        wordTimestamps: timestamps,
        sourceAudioStart: Duration(
          milliseconds: (metadata['sourceAudioStartMs'] as num?)?.toInt() ?? 0,
        ),
        sourceAudioEnd: metadata['sourceAudioEndMs'] is num
            ? Duration(
                milliseconds: (metadata['sourceAudioEndMs'] as num).toInt(),
              )
            : null,
        sourceAudioDuration: Duration(
          milliseconds:
              (metadata['sourceAudioDurationMs'] as num?)?.toInt() ??
              (metadata['sourceAudioEndMs'] as num?)?.toInt() ??
              (metadata['durationMs'] as num).toInt(),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<NovelSpeechAudio> extractWordClip({
    required NovelSpeechAudio sourceAudio,
    required String fileId,
    required double startSeconds,
    required double endSeconds,
  }) async {
    _checkNotDisposed();
    final cached = await loadCached(fileId);
    if (cached != null) return cached;
    if (!startSeconds.isFinite ||
        !endSeconds.isFinite ||
        startSeconds < 0 ||
        endSeconds <= startSeconds ||
        endSeconds >
            sourceAudio.duration.inMicroseconds /
                Duration.microsecondsPerSecond) {
      throw RangeError('توقيت مقطع الكلمة خارج مدة صوت الرواية.');
    }

    final supportDirectory = await getApplicationSupportDirectory();
    final safeFileId = fileId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final cacheDirectory = Directory(
      '${supportDirectory.path}${Platform.pathSeparator}novel_audio_cache',
    );
    await cacheDirectory.create(recursive: true);
    final outputFile = File(
      '${cacheDirectory.path}${Platform.pathSeparator}'
      'novel_voice_$safeFileId.wav',
    );
    final metadataFile = File('${outputFile.path}.json');
    final sourceBytes = await File(sourceAudio.path).readAsBytes();
    final clipBytes = await Isolate.run(
      () => extractNovelSpeechWavSegment(
        sourceBytes,
        startSeconds: startSeconds,
        endSeconds: endSeconds,
      ),
    );
    await outputFile.writeAsBytes(clipBytes, flush: true);

    final header = ByteData.sublistView(clipBytes);
    final duration = Duration(
      microseconds:
          (header.getUint32(40, Endian.little) /
                  header.getUint32(28, Endian.little) *
                  Duration.microsecondsPerSecond)
              .round(),
    );
    await metadataFile.writeAsString(
      jsonEncode({
        'durationMs': duration.inMilliseconds,
        'sourceAudioDurationMs': duration.inMilliseconds,
        'timestamps': const <Object>[],
      }),
      flush: true,
    );
    return NovelSpeechAudio(
      path: outputFile.path,
      duration: duration,
      wordTimestamps: const [],
    );
  }

  void _checkNotDisposed() {
    if (_disposed) throw StateError('خدمة الصوت أُغلقت.');
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _client.close();
    _serverDownloads.clear();
    _filePreparations.clear();
  }
}

String _urlHash(String value) =>
    sha256.convert(utf8.encode(value)).toString().substring(0, 32);

String _audioFileExtension(String url) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  for (final extension in const ['.mp3', '.m4a', '.mp4', '.wav']) {
    if (path.endsWith(extension)) return extension;
  }
  return '.audio';
}

Uint8List extractNovelSpeechWavSegment(
  Uint8List wav, {
  required double startSeconds,
  required double endSeconds,
}) {
  if (!startSeconds.isFinite ||
      !endSeconds.isFinite ||
      startSeconds < 0 ||
      endSeconds <= startSeconds) {
    throw RangeError('توقيت مقطع الكلمة غير صالح.');
  }
  if (wav.length < 44 ||
      String.fromCharCodes(wav.sublist(0, 4)) != 'RIFF' ||
      String.fromCharCodes(wav.sublist(8, 12)) != 'WAVE' ||
      String.fromCharCodes(wav.sublist(12, 16)) != 'fmt ' ||
      String.fromCharCodes(wav.sublist(36, 40)) != 'data') {
    throw const FormatException('ملف صوت الرواية ليس WAV صالحًا.');
  }

  final header = ByteData.sublistView(wav);
  final format = header.getUint16(20, Endian.little);
  final channels = header.getUint16(22, Endian.little);
  final sampleRate = header.getUint32(24, Endian.little);
  final blockAlign = header.getUint16(32, Endian.little);
  final bitsPerSample = header.getUint16(34, Endian.little);
  final dataLength = header.getUint32(40, Endian.little);
  if (format != 1 ||
      channels != 1 ||
      bitsPerSample != 16 ||
      blockAlign != 2 ||
      sampleRate == 0 ||
      header.getUint32(28, Endian.little) != sampleRate * blockAlign ||
      dataLength > wav.length - 44) {
    throw const FormatException('صيغة صوت الرواية غير مدعومة لقصّ الكلمة.');
  }

  final totalSamples = dataLength ~/ blockAlign;
  final firstSample = (startSeconds * sampleRate).floor().clamp(
    0,
    totalSamples,
  );
  final lastSample = (endSeconds * sampleRate).ceil().clamp(
    firstSample,
    totalSamples,
  );
  if (lastSample <= firstSample) {
    throw const FormatException('مقطع الكلمة فارغ.');
  }

  final firstByte = 44 + firstSample * blockAlign;
  final clipLength = (lastSample - firstSample) * blockAlign;
  final clip = Uint8List(44 + clipLength);
  clip.setRange(0, 44, wav);
  clip.setRange(44, clip.length, wav, firstByte);
  final clipHeader = ByteData.sublistView(clip);
  clipHeader.setUint32(4, 36 + clipLength, Endian.little);
  clipHeader.setUint32(28, sampleRate * blockAlign, Endian.little);
  clipHeader.setUint32(40, clipLength, Endian.little);
  return clip;
}

Uint8List encodeNovelSpeechWav(Float32List samples, int sampleRate) {
  final dataLength = samples.length * 2;
  final bytes = Uint8List(44 + dataLength);
  final header = ByteData.sublistView(bytes);
  void writeAscii(int offset, String value) {
    for (var index = 0; index < value.length; index++) {
      bytes[offset + index] = value.codeUnitAt(index);
    }
  }

  writeAscii(0, 'RIFF');
  header.setUint32(4, 36 + dataLength, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  writeAscii(36, 'data');
  header.setUint32(40, dataLength, Endian.little);
  for (var index = 0; index < samples.length; index++) {
    final pcm = (samples[index].clamp(-1, 1) * 32767).round();
    header.setInt16(44 + index * 2, pcm, Endian.little);
  }
  return bytes;
}

Uint8List encodeCompactNovelWordWav(Float32List samples, int sampleRate) {
  const targetRate = 12000;
  if (sampleRate <= targetRate) {
    return encodeNovelSpeechWav(samples, sampleRate);
  }
  final ratio = sampleRate / targetRate;
  final compact = Float32List((samples.length / ratio).ceil());
  for (var index = 0; index < compact.length; index++) {
    final start = (index * ratio).floor();
    final end = math.min(((index + 1) * ratio).ceil(), samples.length);
    var sum = 0.0;
    for (var source = start; source < end; source++) {
      sum += samples[source];
    }
    compact[index] = end > start ? sum / (end - start) : 0;
  }
  return encodeNovelSpeechWav8Bit(compact, targetRate);
}

Uint8List encodeNovelSpeechWav8Bit(Float32List samples, int sampleRate) {
  final dataLength = samples.length;
  final bytes = Uint8List(44 + dataLength);
  final header = ByteData.sublistView(bytes);
  void writeAscii(int offset, String value) {
    for (var index = 0; index < value.length; index++) {
      bytes[offset + index] = value.codeUnitAt(index);
    }
  }

  writeAscii(0, 'RIFF');
  header.setUint32(4, 36 + dataLength, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate, Endian.little);
  header.setUint16(32, 1, Endian.little);
  header.setUint16(34, 8, Endian.little);
  writeAscii(36, 'data');
  header.setUint32(40, dataLength, Endian.little);
  for (var index = 0; index < samples.length; index++) {
    final normalized = samples[index].clamp(-1.0, 1.0).toDouble();
    bytes[44 + index] = ((normalized + 1) * 127.5)
        .round()
        .clamp(0, 255)
        .toInt();
  }
  return bytes;
}
