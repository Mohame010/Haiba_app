import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../../core/helpers/app_logger.dart';
import '../../domain/novel_audio_timestamps.dart';
import 'tiny_voca_phonemizer.dart';
import 'tiny_voca_symbols.dart';

class TinyVocaSynthesisResult {
  const TinyVocaSynthesisResult({
    required this.wavBytes,
    required this.duration,
    required this.wordTimestamps,
  });

  final Uint8List wavBytes;
  final Duration duration;
  final List<WordTimestamp> wordTimestamps;
}

class _ModelAssetSpec {
  const _ModelAssetSpec({
    required this.localName,
    required this.remotePath,
    required this.approxBytes,
  });

  final String localName;
  final String remotePath;
  final int approxBytes;
}

/// Local ONNX Runtime TTS engine for `oddadmix/tiny-voca-english`.
///
/// Downloads and caches the model + phonemizer assets on first use, then
/// synthesizes 24 kHz mono WAV audio and exact word-level timestamps offline.
class TinyVocaTtsEngine {
  TinyVocaTtsEngine({http.Client? client}) : _client = client ?? http.Client();

  static const String _baseRepoUrl =
      'https://huggingface.co/oddadmix/tiny-voca-english/resolve/main';
  static const int sampleRate = 24000;

  static const List<String> _voices = [
    'a000', // 0: Assistant (F)
    'am6', // 1: Assistant (M)
    'nf2', // 2: News (F)
    'nm2', // 3: News (M)
    'sf1', // 4: Story (F)
    'sm3', // 5: Story (M)
    'pf4', // 6: Promo (F)
    'pm2', // 7: Promo (M)
  ];

  static const List<_ModelAssetSpec> _requiredAssets = [
    _ModelAssetSpec(
      localName: 'model.json',
      remotePath: 'onnx/model.json',
      approxBytes: 1102,
    ),
    _ModelAssetSpec(
      localName: 'g2p.json',
      remotePath: 'phonemizer/g2p.json',
      approxBytes: 834,
    ),
    _ModelAssetSpec(
      localName: 'g2p.npz',
      remotePath: 'phonemizer/g2p.npz',
      approxBytes: 1840104,
    ),
    _ModelAssetSpec(
      localName: 'lexicon.tsv',
      remotePath: 'phonemizer/lexicon.tsv',
      approxBytes: 3454357,
    ),
    _ModelAssetSpec(
      localName: 'model.onnx',
      remotePath: 'onnx/model.onnx',
      approxBytes: 21395588,
    ),
  ];

  final http.Client _client;
  OrtSession? _session;
  TinyVocaPhonemizer? _phonemizer;
  Future<void>? _initFuture;
  Future<void> _inferenceQueue = Future<void>.value();
  int _synthesisEpoch = 0;
  bool _disposed = false;

  Future<Directory> _modelDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory(
      '${support.path}${Platform.pathSeparator}novel_audio_cache'
      '${Platform.pathSeparator}tiny_voca_english',
    );
  }

  /// Ensures all `tiny-voca-english` model files are cached locally and the
  /// ONNX session + phonemizer are loaded.
  Future<void> ensureReady({void Function(double progress)? onProgress}) {
    if (_disposed) {
      return Future.error(StateError('TinyVocaTtsEngine is disposed'));
    }
    if (_session != null && _phonemizer != null) {
      return Future.value();
    }
    _initFuture ??= _initialize(onProgress: onProgress).catchError((error) {
      _initFuture = null;
      throw error;
    });
    return _initFuture!;
  }

  Future<void> _initialize({void Function(double progress)? onProgress}) async {
    final dir = await _modelDirectory();
    await dir.create(recursive: true);

    final missing = <_ModelAssetSpec>[];
    for (final spec in _requiredAssets) {
      final file = File(
        '${dir.path}${Platform.pathSeparator}${spec.localName}',
      );
      if (!await file.exists() || await file.length() == 0) {
        missing.add(spec);
      }
    }

    if (missing.isNotEmpty) {
      final totalApprox = missing.fold<int>(
        0,
        (sum, item) => sum + item.approxBytes,
      );
      var downloadedSoFar = 0;
      AppLogger.log(
        'Downloading tiny-voca-english (${missing.length} files, ~${(totalApprox / (1024 * 1024)).toStringAsFixed(1)} MB)...',
        name: 'NOVEL_AUDIO',
      );
      for (final spec in missing) {
        final target = File(
          '${dir.path}${Platform.pathSeparator}${spec.localName}',
        );
        await _downloadFile(
          '$_baseRepoUrl/${spec.remotePath}',
          target,
          onChunk: (bytes) {
            downloadedSoFar += bytes;
            if (onProgress != null && totalApprox > 0) {
              onProgress((downloadedSoFar / totalApprox).clamp(0.0, 0.99));
            }
          },
        );
      }
    }
    // Asset download is complete; model/session initialization still follows.
    onProgress?.call(1.0);

    final phonemizer = await TinyVocaPhonemizer.loadFromDirectory(dir);
    final ort = OnnxRuntime();
    final modelPath = '${dir.path}${Platform.pathSeparator}model.onnx';
    final session = await ort.createSession(
      modelPath,
      options: OrtSessionOptions(intraOpNumThreads: 1),
    );

    if (_disposed) {
      await session.close();
      return;
    }

    _phonemizer = phonemizer;
    _session = session;
    AppLogger.log(
      'tiny-voca-english ONNX session & phonemizer ready.',
      name: 'NOVEL_AUDIO',
    );
  }

  Future<void> _downloadFile(
    String url,
    File target, {
    required void Function(int bytes) onChunk,
  }) async {
    final temp = File(
      '${target.path}.${DateTime.now().microsecondsSinceEpoch}.part',
    );
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response = await _client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Failed to download $url (HTTP ${response.statusCode})',
          uri: Uri.tryParse(url),
        );
      }
      final sink = temp.openWrite();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          onChunk(chunk.length);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (await target.exists()) await target.delete();
      await temp.rename(target.path);
    } catch (_) {
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  int _resolveVoiceIndex(String voiceId) {
    final direct = _voices.indexOf(voiceId);
    if (direct >= 0) return direct;
    // Default voice is Story (M) ('sm3'); female reader voice maps to Story (F) ('sf1').
    if (voiceId == 'freya') return _voices.indexOf('sf1');
    return _voices.indexOf('sm3');
  }

  /// Synthesizes [text] into 24 kHz mono WAV bytes and exact [WordTimestamp]s.
  Future<TinyVocaSynthesisResult> synthesize(
    String text, {
    String voiceId = 'sm3',
    double speed = 1.0,
    void Function(double progress)? onModelDownloadProgress,
  }) async {
    final epoch = _synthesisEpoch;
    await ensureReady(onProgress: onModelDownloadProgress);
    if (_disposed || epoch != _synthesisEpoch) {
      throw StateError('TinyVoca synthesis cancelled');
    }
    final phonemizer = _phonemizer!;
    final session = _session!;
    final voiceIndex = _resolveVoiceIndex(voiceId);

    final utterances = phonemizer.phonemize(text);
    if (utterances.isEmpty) {
      throw StateError('No pronounceable English text in segment.');
    }

    final completer = Completer<TinyVocaSynthesisResult>();
    _inferenceQueue = _inferenceQueue.then((_) async {
      if (_disposed || epoch != _synthesisEpoch) {
        completer.completeError(StateError('TinyVoca synthesis cancelled'));
        return;
      }
      try {
        final result = await _runUtterances(
          session: session,
          utterances: utterances,
          voiceIndex: voiceIndex,
          speed: speed,
          isCancelled: () => _disposed || epoch != _synthesisEpoch,
        );
        completer.complete(result);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<TinyVocaSynthesisResult> _runUtterances({
    required OrtSession session,
    required List<TinyVocaTokenizedUtterance> utterances,
    required int voiceIndex,
    required double speed,
    required bool Function() isCancelled,
  }) async {
    const gapSamples = 2880; // 120 ms silence between sentences at 24 kHz
    final sampleChunks = <Float32List>[];
    var sampleCount = 0;
    var peak = 0.0;
    final wordTimestamps = <WordTimestamp>[];

    for (var u = 0; u < utterances.length; u++) {
      if (isCancelled()) throw StateError('TinyVoca synthesis cancelled');
      final utt = utterances[u];
      final tokenLen = utt.ids.length;

      final tokensVal = await OrtValue.fromList(Int64List.fromList(utt.ids), [
        1,
        tokenLen,
      ]);
      final stressVal = await OrtValue.fromList(
        Int64List.fromList(utt.stress),
        [1, tokenLen],
      );
      final voiceVal = await OrtValue.fromList(
        Int64List.fromList([voiceIndex]),
        [1],
      );
      final speedVal = await OrtValue.fromList(Float32List.fromList([speed]), [
        1,
      ]);
      final pitchShiftVal = await OrtValue.fromList(
        Float32List.fromList([0.0]),
        [1],
      );
      final pitchRangeVal = await OrtValue.fromList(
        // A narrower pitch range gives narration a calmer, story-like feel
        // with no additional inference work.
        Float32List.fromList([0.9]),
        [1],
      );

      Map<String, OrtValue>? outputs;
      try {
        outputs = await session.run({
          'tokens': tokensVal,
          'stress': stressVal,
          'voice': voiceVal,
          'speed': speedVal,
          'pitch_shift': pitchShiftVal,
          'pitch_range': pitchRangeVal,
        });
        if (isCancelled()) throw StateError('TinyVoca synthesis cancelled');

        final audioList = await outputs['audio']!.asFlattenedList();
        final durationsList = await outputs['durations']!.asFlattenedList();

        final offsetSeconds = sampleCount / sampleRate;
        final uttSamples = Float32List(audioList.length);
        for (var i = 0; i < audioList.length; i++) {
          final sample = (audioList[i] as num).toDouble();
          uttSamples[i] = sample;
          peak = math.max(peak, sample.abs());
        }
        final uttDurationSeconds = uttSamples.length / sampleRate;

        // Compute normalized cumulative token timings from model durations.
        final tokenDurations = [
          for (final d in durationsList) math.max(0.0, (d as num).toDouble()),
        ];
        final totalRawDuration = tokenDurations.fold<double>(
          0.0,
          (sum, d) => sum + d,
        );
        final scale = totalRawDuration > 0
            ? uttDurationSeconds / totalRawDuration
            : 0.0;

        final cumulative = List<double>.filled(tokenDurations.length + 1, 0.0);
        for (var i = 0; i < tokenDurations.length; i++) {
          cumulative[i + 1] = cumulative[i] + tokenDurations[i] * scale;
        }

        for (final span in utt.wordSpans) {
          if (span.tokenStart >= cumulative.length ||
              span.tokenEnd > cumulative.length ||
              span.tokenEnd <= span.tokenStart) {
            continue;
          }
          final startSec = offsetSeconds + cumulative[span.tokenStart];
          final endSec = math.max(
            startSec + 0.02,
            offsetSeconds + cumulative[span.tokenEnd],
          );
          wordTimestamps.add(
            WordTimestamp(
              word: span.word,
              start: span.sourceStart,
              end: span.sourceEnd,
              startSeconds: startSec,
              endSeconds: endSec,
            ),
          );
        }

        sampleChunks.add(uttSamples);
        sampleCount += uttSamples.length;
        if (u + 1 < utterances.length) {
          sampleChunks.add(Float32List(gapSamples));
          sampleCount += gapSamples;
        }
      } finally {
        await tokensVal.dispose();
        await stressVal.dispose();
        await voiceVal.dispose();
        await speedVal.dispose();
        await pitchShiftVal.dispose();
        await pitchRangeVal.dispose();
        if (outputs != null) {
          for (final val in outputs.values) {
            await val.dispose();
          }
        }
      }
    }

    // Peak-normalize to 0.9 like tiny-voca-english app.py
    final gain = peak > 0.0 ? 0.9 / peak : 1.0;

    final wavBytes = _encodeWav16BitMono(sampleChunks, sampleCount, gain: gain);
    final duration = Duration(
      microseconds: (sampleCount / sampleRate * 1000000).round(),
    );

    return TinyVocaSynthesisResult(
      wavBytes: wavBytes,
      duration: duration,
      wordTimestamps: wordTimestamps,
    );
  }

  Uint8List _encodeWav16BitMono(
    List<Float32List> chunks,
    int sampleCount, {
    required double gain,
  }) {
    final dataSize = sampleCount * 2;
    final bytes = Uint8List(44 + dataSize);
    final header = ByteData.sublistView(bytes);

    // RIFF header
    bytes.setAll(0, ascii.encode('RIFF'));
    header.setUint32(4, 36 + dataSize, Endian.little);
    bytes.setAll(8, ascii.encode('WAVE'));

    // fmt chunk
    bytes.setAll(12, ascii.encode('fmt '));
    header.setUint32(16, 16, Endian.little); // PCM
    header.setUint16(20, 1, Endian.little); // format = 1 (PCM)
    header.setUint16(22, 1, Endian.little); // mono
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little); // byteRate
    header.setUint16(32, 2, Endian.little); // blockAlign
    header.setUint16(34, 16, Endian.little); // bitsPerSample

    // data chunk
    bytes.setAll(36, ascii.encode('data'));
    header.setUint32(40, dataSize, Endian.little);

    var index = 0;
    for (final chunk in chunks) {
      for (final sample in chunk) {
        final scaled = (sample * gain * 32767.0).round().clamp(-32768, 32767);
        header.setInt16(44 + index * 2, scaled, Endian.little);
        index++;
      }
    }
    return bytes;
  }

  Future<void> dispose() async {
    _disposed = true;
    _synthesisEpoch++;
    try {
      await _inferenceQueue;
      await _initFuture;
    } catch (_) {
      // Failed initialization has no session to release.
    }
    final session = _session;
    _session = null;
    if (session != null) {
      await session.close();
    }
    _phonemizer = null;
  }

  void cancelPendingSynthesis() => _synthesisEpoch++;
}
