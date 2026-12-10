import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../domain/novel_audio_timestamps.dart';
import 'tiny_voca_tts_engine.dart';

class TtsIsolateInput {
  const TtsIsolateInput({
    required this.text,
    required this.voiceId,
    required this.fileId,
  });

  final String text;
  final String voiceId;
  final String fileId;
}

class TtsIsolateOutput {
  const TtsIsolateOutput({
    required this.wavBytes,
    required this.duration,
    required this.wordTimestamps,
  });

  final Uint8List wavBytes;
  final Duration duration;
  final List<WordTimestamp> wordTimestamps;
}

Future<TtsIsolateOutput> ttsSynthesizeInIsolate(TtsIsolateInput input) async {
  final engine = TinyVocaTtsEngine();
  try {
    final result = await engine.synthesize(
      input.text,
      voiceId: input.voiceId,
    );
    return TtsIsolateOutput(
      wavBytes: result.wavBytes,
      duration: result.duration,
      wordTimestamps: result.wordTimestamps,
    );
  } finally {
    await engine.dispose();
  }
}
