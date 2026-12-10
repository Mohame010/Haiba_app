import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/helpers/app_logger.dart';

enum NovelAmbientSound { none, rain, birds, birdsAlt, water, sea, fire, mix }

extension NovelAmbientSoundLabel on NovelAmbientSound {
  String get label => switch (this) {
    NovelAmbientSound.none => 'بدون صوت',
    NovelAmbientSound.rain => 'صوت المطر',
    NovelAmbientSound.birds => 'صوت العصافير',
    NovelAmbientSound.birdsAlt => 'صوت عصافير ٢',
    NovelAmbientSound.water => 'صوت المياه',
    NovelAmbientSound.sea => 'صوت البحر',
    NovelAmbientSound.fire => 'صوت النار',
    NovelAmbientSound.mix => 'مزيج أصوات الطبيعة',
  };
}

class NovelAmbienceService {
  static const _publicAudioRoot =
      'https://pub-6847f5e5e43c4566a4b69906e8666e85.r2.dev/';

  Future<bool> isCached(NovelAmbientSound sound) async {
    if (sound == NovelAmbientSound.none) return true;
    final sourceUrl = await _audioUrlFor(sound);
    final file = await _cacheFile(sound, sourceUrl);
    return file.exists();
  }

  Future<String> downloadExternalAudio(NovelAmbientSound sound) async {
    if (sound == NovelAmbientSound.none) {
      throw ArgumentError.value(sound, 'sound');
    }
    final sourceUrl = await _audioUrlFor(sound);
    final file = await _cacheFile(sound, sourceUrl);
    if (await file.exists()) {
      AppLogger.log(
        'Ambient cache hit: sound=${sound.name}, file=${file.path}',
        name: 'NOVEL_AMBIENCE',
      );
      return file.path;
    }

    AppLogger.log(
      'Ambient external download start: url=$sourceUrl, sound=${sound.name}',
      name: 'NOVEL_AMBIENCE',
    );

    try {
      final response = await http
          .get(Uri.parse(sourceUrl))
          .timeout(const Duration(seconds: 90));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Ambient audio request failed with HTTP ${response.statusCode}: '
          '$sourceUrl',
        );
      }
      final bytes = response.bodyBytes;
      if (bytes.isEmpty) {
        throw const FormatException('Ambient audio response was empty.');
      }
      await file.writeAsBytes(bytes, flush: true);
      AppLogger.log(
        'Ambient external download success: url=$sourceUrl, '
        'bytes=${bytes.length}, cache=${file.path}',
        name: 'NOVEL_AMBIENCE',
      );
      return file.path;
    } catch (error, stackTrace) {
      AppLogger.log(
        'Ambient external download failed: url=$sourceUrl, '
        'sound=${sound.name}',
        name: 'NOVEL_AMBIENCE',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<String> _audioUrlFor(NovelAmbientSound sound) async {
    final category = switch (sound) {
      NovelAmbientSound.birdsAlt => 'birds',
      _ => sound.name,
    };
    final order = sound == NovelAmbientSound.birdsAlt ? 1 : 0;
    try {
      final rows = await Supabase.instance.client
          .from('novel_ambience_tracks')
          .select('storage_path,title,category,sort_order')
          .eq('category', category)
          .eq('is_active', true)
          .order('sort_order')
          .range(order, order);
      final row = rows.isNotEmpty
          ? Map<String, dynamic>.from(rows.first as Map)
          : null;
      final configured = row?['storage_path']?.toString();
      if (configured != null && configured.trim().isNotEmpty) {
        final value = configured.trim();
        final parsed = Uri.tryParse(value);
        final normalized =
            parsed != null &&
                (parsed.scheme == 'http' || parsed.scheme == 'https')
            ? value
            : _externalUrlForPath(value);
        AppLogger.log(
          'Ambient row resolved: category=$category, order=$order, '
          'title=${row?['title']}, url=$normalized',
          name: 'NOVEL_AMBIENCE',
        );
        return normalized;
      }
      AppLogger.log(
        'No active ambient row found: category=$category, order=$order. '
        'Using fallback path.',
        name: 'NOVEL_AMBIENCE',
      );
    } catch (error, stackTrace) {
      AppLogger.log(
        'Ambient table lookup failed: table=novel_ambience_tracks, '
        'category=$category, order=$order. Using fallback path.',
        name: 'NOVEL_AMBIENCE',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return _externalUrlForPath(
      sound == NovelAmbientSound.birdsAlt
          ? 'ahmed-mon3m/ambience_tracks/birds_2.mp3'
          : 'ahmed-mon3m/ambience_tracks/${sound.name}.mp3',
    );
  }

  String _externalUrlForPath(String value) {
    var path = value.trim().replaceFirst(RegExp(r'^/+'), '');
    if (path.startsWith('novel-ambience/')) {
      path = path.substring('novel-ambience/'.length);
    }
    if (!path.contains('/')) path = 'ahmed-mon3m/ambience_tracks/$path';
    if (path.startsWith('ambience_tracks/')) path = 'ahmed-mon3m/$path';
    return Uri.parse(_publicAudioRoot).resolve(path).toString();
  }

  Future<String> createFile(NovelAmbientSound sound) async {
    if (sound == NovelAmbientSound.none) {
      throw ArgumentError.value(sound, 'sound', 'لا يوجد ملف لصوت الصمت.');
    }
    final sourceUrl = await _audioUrlFor(sound);
    final file = await _cacheFile(sound, sourceUrl);
    if (!await file.exists()) {
      throw StateError('هذا الصوت غير محمّل بعد. اضغط زر التحميل أولًا.');
    }
    return file.path;
  }

  Future<File> _cacheFile(NovelAmbientSound sound, String sourceUrl) async {
    final directory = await getApplicationSupportDirectory();
    final cache = Directory(
      '${directory.path}${Platform.pathSeparator}novel_ambience_cache',
    );
    await cache.create(recursive: true);
    final urlPath = Uri.tryParse(sourceUrl)?.path ?? '';
    final extension = urlPath.contains('.')
        ? urlPath.split('.').last.toLowerCase()
        : 'mp3';
    final safeExtension = RegExp(r'^[a-z0-9]{2,5}$').hasMatch(extension)
        ? extension
        : 'mp3';
    final fileName = sound == NovelAmbientSound.birdsAlt ? 'birds_2' : sound.name;
    return File(
      '${cache.path}${Platform.pathSeparator}$fileName.$safeExtension',
    );
  }
}

Uint8List _buildWave(NovelAmbientSound sound) {
  const sampleRate = 16000;
  const sampleCount = sampleRate * 12;
  final random = Random(1401 + sound.index);
  final samples = Float32List(sampleCount);
  final birdCalls = <(int, int, double, double)>[];
  if (sound == NovelAmbientSound.birds ||
      sound == NovelAmbientSound.birdsAlt ||
      sound == NovelAmbientSound.mix) {
    var start = 0;
    while (start < sampleCount) {
      start += sampleRate ~/ 3 + random.nextInt(sampleRate * 2);
      final duration = sampleRate ~/ 10 + random.nextInt(sampleRate ~/ 5);
      birdCalls.add((
        start,
        min(start + duration, sampleCount),
        1800 + random.nextDouble() * 1500,
        2100 + random.nextDouble() * 1800,
      ));
    }
  }

  var lowNoise = 0.0;
  var brownNoise = 0.0;
  var crackle = 0.0;
  var birdIndex = 0;
  for (var index = 0; index < sampleCount; index++) {
    final noise = random.nextDouble() * 2 - 1;
    lowNoise = lowNoise * .96 + noise * .04;
    brownNoise = (brownNoise + noise * .015).clamp(-1, 1);
    if (random.nextDouble() < .0008) crackle = .65;
    crackle *= .995;
    final time = index / sampleRate;
    final waves = .25 + .75 * (1 + sin(2 * pi * time / 8)) / 2;
    var chirp = 0.0;
    while (birdIndex < birdCalls.length && index >= birdCalls[birdIndex].$2) {
      birdIndex++;
    }
    if (birdIndex < birdCalls.length) {
      final call = birdCalls[birdIndex];
      if (index >= call.$1 && index < call.$2) {
        final elapsed = (index - call.$1) / sampleRate;
        final duration = (call.$2 - call.$1) / sampleRate;
        final phase =
            2 *
            pi *
            (call.$3 * elapsed +
                .5 * (call.$4 - call.$3) * elapsed * elapsed / duration);
        chirp = sin(phase) * sin(pi * elapsed / duration) * .28;
      }
    }

    final rain = lowNoise * .22 + (noise.abs() > .997 ? noise * .14 : 0);
    final water = brownNoise * .34 + lowNoise * .12;
    final sea = (brownNoise * .42 + lowNoise * .2) * waves;
    final fire = lowNoise * .19 + crackle;
    final sample = switch (sound) {
      NovelAmbientSound.rain => rain,
      NovelAmbientSound.birds => chirp + lowNoise * .025,
      NovelAmbientSound.birdsAlt => chirp * .8 + lowNoise * .02,
      NovelAmbientSound.water => water,
      NovelAmbientSound.sea => sea,
      NovelAmbientSound.fire => fire,
      NovelAmbientSound.mix =>
        rain * .35 + chirp * .6 + water * .25 + sea * .25 + fire * .25,
      NovelAmbientSound.none => 0.0,
    };
    samples[index] = sample.clamp(-.95, .95);
  }

  final dataLength = sampleCount * 2;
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
  for (var index = 0; index < sampleCount; index++) {
    header.setInt16(
      44 + index * 2,
      (samples[index] * 32767).round(),
      Endian.little,
    );
  }
  return bytes;
}
