import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DeviceIntegrityService {
  static const _channel = MethodChannel('q360education/device_integrity');

  static Future<bool> isTrusted() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('isTrusted') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
