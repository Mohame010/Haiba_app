import 'package:flutter/services.dart';

/// Reference-counted protection keeps nested protected routes secure.
class ScreenProtectionService {
  ScreenProtectionService._();

  static const _channel = MethodChannel('q360education/screen_protection');
  static int _holders = 0;
  static int _captureAllowed = 0;

  static Future<void> _sync() async {
    try {
      await _channel.invokeMethod<void>(
        _holders > 0 && _captureAllowed == 0 ? 'enable' : 'disable',
      );
    } catch (_) {}
  }

  static Future<void> acquire() async {
    _holders++;
    if (_holders == 1) await _sync();
  }

  static Future<void> release() async {
    if (_holders > 0) _holders--;
    if (_holders == 0) await _sync();
  }

  /// Temporarily permit capture for a PDF route, even when its parent route
  /// holds screen protection. Call [restoreProtection] on route disposal.
  static Future<void> allowCapture() async {
    _captureAllowed++;
    if (_captureAllowed == 1) await _sync();
  }

  static Future<void> restoreProtection() async {
    if (_captureAllowed > 0) _captureAllowed--;
    if (_captureAllowed == 0) await _sync();
  }
}
