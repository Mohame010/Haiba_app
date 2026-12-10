import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'tiny_voca_symbols.dart';

class _NpyArray {
  _NpyArray(this.shape, this.data);

  final List<int> shape;
  final Float32List data;
}

/// Pure-Dart implementation of `dizione`'s unknown-word neural G2P (`g2p.npz`).
///
/// Architecture: letter embeddings + slot offsets -> optional residual convs ->
/// 2-layer bidirectional GRU -> linear CTC output -> greedy decode.
class TinyVocaG2pModel {
  TinyVocaG2pModel._({
    required Map<String, int> letters,
    required List<String> symbols,
    required int slots,
    required int convs,
    required int layers,
    required Map<String, _NpyArray> weights,
  }) : _letters = letters,
       _symbols = symbols,
       _slots = slots,
       _convs = convs,
       _layers = layers,
       _weights = weights;

  final Map<String, int> _letters;
  final List<String> _symbols;
  final int _slots;
  final int _convs;
  final int _layers;
  final Map<String, _NpyArray> _weights;

  static Future<TinyVocaG2pModel> loadFromDirectory(Directory dir) async {
    final jsonFile = File('${dir.path}${Platform.pathSeparator}g2p.json');
    final npzFile = File('${dir.path}${Platform.pathSeparator}g2p.npz');
    final settings =
        jsonDecode(await jsonFile.readAsString()) as Map<String, dynamic>;
    final npzBytes = await npzFile.readAsBytes();
    final weights = _readNpz(npzBytes);

    final lettersStr = settings['letters'] as String;
    final letters = <String, int>{};
    for (var i = 0; i < lettersStr.length; i++) {
      letters[lettersStr[i]] = i + 1;
    }

    return TinyVocaG2pModel._(
      letters: letters,
      symbols: (settings['symbols'] as List).cast<String>(),
      slots: (settings['slots'] as num).toInt(),
      convs: (settings['convs'] as num).toInt(),
      layers: (settings['layers'] as num).toInt(),
      weights: weights,
    );
  }

  /// Predicts IPA phones with stress for an unknown English word.
  List<TinyVocaPhone> predictPhones(String word) {
    final cleaned = _spellable(word);
    if (cleaned.isEmpty) return const [];
    final arpa = _predictArpabet(cleaned);
    return convertArpabetToTinyVocaPhones(arpa);
  }

  String _spellable(String word) {
    final lower = word.toLowerCase();
    final buffer = StringBuffer();
    for (var i = 0; i < lower.length; i++) {
      final ch = lower[i];
      if (_letters.containsKey(ch)) {
        buffer.write(ch);
      }
    }
    var result = buffer.toString();
    while (result.startsWith("'")) {
      result = result.substring(1);
    }
    while (result.endsWith("'")) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  List<String> _predictArpabet(String word) {
    final ids = [for (var i = 0; i < word.length; i++) _letters[word[i]]!];
    final embed = _weights['embed__weight']!;
    final slot = _weights['slot']!;
    final width = embed.shape[1];
    final frames = ids.length * _slots;

    // x: [frames, width]
    var x = Float32List(frames * width);
    for (var i = 0; i < ids.length; i++) {
      final idOffset = ids[i] * width;
      for (var s = 0; s < _slots; s++) {
        final outOffset = (i * _slots + s) * width;
        final slotOffset = s * width;
        for (var c = 0; c < width; c++) {
          x[outOffset + c] =
              embed.data[idOffset + c] + slot.data[slotOffset + c];
        }
      }
    }

    var currentWidth = width;
    for (var b = 0; b < _convs; b++) {
      final normed = _layerNorm(
        x,
        frames,
        currentWidth,
        _weights['norms__${b}__weight']!.data,
        _weights['norms__${b}__bias']!.data,
      );
      final convOut = _conv1d(
        normed,
        frames,
        _weights['convs__${b}__weight']!,
        _weights['convs__${b}__bias']!.data,
      );
      for (var i = 0; i < x.length; i++) {
        final relu = convOut[i] > 0.0 ? convOut[i] : 0.0;
        x[i] = x[i] + relu;
      }
    }

    for (var layer = 0; layer < _layers; layer++) {
      final fwd = _gru(
        x,
        frames,
        currentWidth,
        _weights['gru__weight_ih_l$layer']!,
        _weights['gru__weight_hh_l$layer']!,
        _weights['gru__bias_ih_l$layer']!.data,
        _weights['gru__bias_hh_l$layer']!.data,
        reverse: false,
      );
      final bwd = _gru(
        x,
        frames,
        currentWidth,
        _weights['gru__weight_ih_l${layer}_reverse']!,
        _weights['gru__weight_hh_l${layer}_reverse']!,
        _weights['gru__bias_ih_l${layer}_reverse']!.data,
        _weights['gru__bias_hh_l${layer}_reverse']!.data,
        reverse: true,
      );
      final hidden = _weights['gru__weight_hh_l$layer']!.shape[1];
      final nextWidth = hidden * 2;
      final concat = Float32List(frames * nextWidth);
      for (var t = 0; t < frames; t++) {
        final fOff = t * hidden;
        final outOff = t * nextWidth;
        for (var h = 0; h < hidden; h++) {
          concat[outOff + h] = fwd[fOff + h];
          concat[outOff + hidden + h] = bwd[fOff + h];
        }
      }
      x = concat;
      currentWidth = nextWidth;
    }

    final outW = _weights['out__weight']!;
    final outB = _weights['out__bias']!.data;
    final numClasses = outW.shape[0];
    final out = <String>[];
    var previous = 0;

    for (var t = 0; t < frames; t++) {
      final xOff = t * currentWidth;
      var bestLabel = 0;
      var bestLogit = -double.infinity;
      for (var c = 0; c < numClasses; c++) {
        final wOff = c * currentWidth;
        var sum = outB[c];
        for (var k = 0; k < currentWidth; k++) {
          sum += x[xOff + k] * outW.data[wOff + k];
        }
        if (sum > bestLogit) {
          bestLogit = sum;
          bestLabel = c;
        }
      }
      if (bestLabel != previous && bestLabel != 0) {
        final idx = bestLabel - 1;
        if (idx >= 0 && idx < _symbols.length) {
          out.add(_symbols[idx]);
        }
      }
      previous = bestLabel;
    }
    return out;
  }

  static Float32List _layerNorm(
    Float32List x,
    int frames,
    int width,
    Float32List weight,
    Float32List bias,
  ) {
    final out = Float32List(x.length);
    for (var t = 0; t < frames; t++) {
      final off = t * width;
      var mean = 0.0;
      for (var c = 0; c < width; c++) {
        mean += x[off + c];
      }
      mean /= width;
      var variance = 0.0;
      for (var c = 0; c < width; c++) {
        final d = x[off + c] - mean;
        variance += d * d;
      }
      variance /= width;
      final invStd = 1.0 / math.sqrt(variance + 1e-5);
      for (var c = 0; c < width; c++) {
        out[off + c] = (x[off + c] - mean) * invStd * weight[c] + bias[c];
      }
    }
    return out;
  }

  static Float32List _conv1d(
    Float32List x,
    int frames,
    _NpyArray weight,
    Float32List bias,
  ) {
    final outCh = weight.shape[0];
    final inCh = weight.shape[1];
    final kernel = weight.shape[2];
    final pad = kernel ~/ 2;
    final out = Float32List(frames * outCh);
    for (var t = 0; t < frames; t++) {
      final outOff = t * outCh;
      for (var o = 0; o < outCh; o++) {
        var sum = bias[o];
        for (var k = 0; k < kernel; k++) {
          final srcT = t + k - pad;
          if (srcT < 0 || srcT >= frames) continue;
          final xOff = srcT * inCh;
          for (var i = 0; i < inCh; i++) {
            final wIdx = (o * inCh + i) * kernel + k;
            sum += x[xOff + i] * weight.data[wIdx];
          }
        }
        out[outOff + o] = sum;
      }
    }
    return out;
  }

  static Float32List _gru(
    Float32List x,
    int frames,
    int inSize,
    _NpyArray wIh,
    _NpyArray wHh,
    Float32List bIh,
    Float32List bHh, {
    required bool reverse,
  }) {
    final hidden = wHh.shape[1];
    final gates = hidden * 3;
    final state = Float32List(hidden);
    final out = Float32List(frames * hidden);
    final recurrent = Float32List(gates);
    final inputsT = Float32List(gates);

    for (var step = 0; step < frames; step++) {
      final t = reverse ? (frames - 1 - step) : step;
      final xOff = t * inSize;

      for (var g = 0; g < gates; g++) {
        var sumIn = bIh[g];
        final ihOff = g * inSize;
        for (var i = 0; i < inSize; i++) {
          sumIn += x[xOff + i] * wIh.data[ihOff + i];
        }
        inputsT[g] = sumIn;

        var sumRec = bHh[g];
        final hhOff = g * hidden;
        for (var h = 0; h < hidden; h++) {
          sumRec += state[h] * wHh.data[hhOff + h];
        }
        recurrent[g] = sumRec;
      }

      final outOff = t * hidden;
      for (var h = 0; h < hidden; h++) {
        final reset = _sigmoid(inputsT[h] + recurrent[h]);
        final update = _sigmoid(inputsT[hidden + h] + recurrent[hidden + h]);
        final candidate = _tanh(
          inputsT[2 * hidden + h] + reset * recurrent[2 * hidden + h],
        );
        final next = (1.0 - update) * candidate + update * state[h];
        state[h] = next;
        out[outOff + h] = next;
      }
    }
    return out;
  }

  static double _sigmoid(double x) {
    if (x < -40) return 0.0;
    if (x > 40) return 1.0;
    return 1.0 / (1.0 + math.exp(-x));
  }

  static double _tanh(double x) {
    if (x < -20) return -1.0;
    if (x > 20) return 1.0;
    final e2 = math.exp(2.0 * x);
    return (e2 - 1.0) / (e2 + 1.0);
  }
}

/// Reads an `.npz` (ZIP archive of `.npy` float32 arrays) without external deps.
Map<String, _NpyArray> _readNpz(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  // Locate End of Central Directory (0x06054b50)
  var eocdOffset = -1;
  final minOffset = math.max(0, bytes.length - 65557);
  for (var i = bytes.length - 22; i >= minOffset; i--) {
    if (data.getUint32(i, Endian.little) == 0x06054b50) {
      eocdOffset = i;
      break;
    }
  }
  if (eocdOffset < 0) {
    throw const FormatException('Invalid NPZ archive: missing EOCD.');
  }
  final entryCount = data.getUint16(eocdOffset + 10, Endian.little);
  var cdOffset = data.getUint32(eocdOffset + 16, Endian.little);

  final result = <String, _NpyArray>{};
  for (var i = 0; i < entryCount; i++) {
    if (data.getUint32(cdOffset, Endian.little) != 0x02014b50) {
      throw const FormatException('Invalid NPZ central directory entry.');
    }
    final method = data.getUint16(cdOffset + 10, Endian.little);
    final compressedSize = data.getUint32(cdOffset + 20, Endian.little);
    final nameLen = data.getUint16(cdOffset + 28, Endian.little);
    final extraLen = data.getUint16(cdOffset + 30, Endian.little);
    final commentLen = data.getUint16(cdOffset + 32, Endian.little);
    final localHeaderOffset = data.getUint32(cdOffset + 42, Endian.little);
    final name = utf8.decode(
      bytes.sublist(cdOffset + 46, cdOffset + 46 + nameLen),
    );
    cdOffset += 46 + nameLen + extraLen + commentLen;

    if (data.getUint32(localHeaderOffset, Endian.little) != 0x04034b50) {
      throw FormatException('Invalid NPZ local header for $name.');
    }
    final localNameLen = data.getUint16(localHeaderOffset + 26, Endian.little);
    final localExtraLen = data.getUint16(localHeaderOffset + 28, Endian.little);
    final payloadStart = localHeaderOffset + 30 + localNameLen + localExtraLen;
    final payload = bytes.sublist(payloadStart, payloadStart + compressedSize);

    final rawNpy = switch (method) {
      0 => payload,
      8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(payload)),
      _ => throw FormatException('Unsupported NPZ compression $method'),
    };

    final key = name.endsWith('.npy')
        ? name.substring(0, name.length - 4)
        : name;
    result[key] = _parseNpy(rawNpy);
  }
  return result;
}

_NpyArray _parseNpy(Uint8List bytes) {
  if (bytes.length < 10 ||
      bytes[0] != 0x93 ||
      bytes[1] != 0x4E || // N
      bytes[2] != 0x55 || // U
      bytes[3] != 0x4D || // M
      bytes[4] != 0x50 || // P
      bytes[5] != 0x59) {
    throw const FormatException('Invalid NPY header.');
  }
  final major = bytes[6];
  final headerData = ByteData.sublistView(bytes);
  final int headerLen;
  final int headerStart;
  if (major == 1) {
    headerLen = headerData.getUint16(8, Endian.little);
    headerStart = 10;
  } else {
    headerLen = headerData.getUint32(8, Endian.little);
    headerStart = 12;
  }
  final headerStr = ascii.decode(
    bytes.sublist(headerStart, headerStart + headerLen),
  );
  final shapeMatch = RegExp(r"'shape':\s*\(([^)]*)\)").firstMatch(headerStr);
  final shape = <int>[];
  if (shapeMatch != null) {
    for (final part in shapeMatch.group(1)!.split(',')) {
      final trimmed = part.trim();
      if (trimmed.isNotEmpty) {
        shape.add(int.parse(trimmed));
      }
    }
  }
  final dataStart = headerStart + headerLen;
  final rawFloatBytes = bytes.sublist(dataStart);
  final floats = rawFloatBytes.buffer.asFloat32List(
    rawFloatBytes.offsetInBytes,
    rawFloatBytes.lengthInBytes ~/ 4,
  );
  return _NpyArray(shape, floats);
}
