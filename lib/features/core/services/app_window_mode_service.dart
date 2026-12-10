import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AppWindowModeService {
  AppWindowModeService._();

  static const _channel = MethodChannel('q360education/window_mode');

  static Future<bool> isRestrictedWindow() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    return await _channel.invokeMethod<bool>('isRestrictedWindow') ?? false;
  }
}
