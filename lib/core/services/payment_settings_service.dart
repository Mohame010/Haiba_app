import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Central switch for subscription/payment UI and limits.
class PaymentSettingsService {
  PaymentSettingsService._();

  static final PaymentSettingsService instance = PaymentSettingsService._();
  static const key = 'payments_enabled';
  static const freePreviewKey = 'free_preview_enabled';

  final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);
  final ValueNotifier<bool> freePreviewEnabled = ValueNotifier<bool>(false);
  Future<void>? _loadFuture;
  DateTime? _loadedAt;

  bool get isEnabled => enabled.value;
  bool get isFreePreviewEnabled => freePreviewEnabled.value;

  /// For checkout labels only. The Edge Function makes the authoritative choice.
  Future<String> getActiveGateway() async {
    try {
      final row = await Supabase.instance.client
          .from('app_settings')
          .select('value')
          .eq('key', 'active_payment_gateway')
          .maybeSingle()
          .timeout(const Duration(seconds: 4));
      final value = row?['value'];
      final provider = value is Map ? value['provider']?.toString() : null;
      return provider == 'fawaterak' ? 'fawaterak' : 'kashier';
    } catch (_) {
      return 'kashier';
    }
  }

  Future<bool> ensureLoaded({bool forceRefresh = false}) {
    if (forceRefresh ||
        _loadedAt == null ||
        DateTime.now().difference(_loadedAt!) >= const Duration(seconds: 30)) {
      _loadedAt = DateTime.now();
      _loadFuture = _load();
    }
    return (_loadFuture ??= _load()).then((_) => enabled.value);
  }

  Future<void> _load() async {
    try {
      final rows = await Supabase.instance.client
          .from('app_settings')
          .select('key,value')
          .inFilter('key', [key, freePreviewKey])
          .timeout(const Duration(seconds: 4));
      bool setting(String name, bool fallback) {
        for (final row in rows) {
          if (row['key'] != name) continue;
          final value = row['value'];
          if (value is Map && value['enabled'] is bool) {
            return value['enabled'] as bool;
          }
          if (value is bool) return value;
        }
        return fallback;
      }

      final preview = setting(freePreviewKey, false);
      freePreviewEnabled.value = preview;
      enabled.value = setting(key, true) && !preview;
    } catch (error) {
      debugPrint('[PaymentSettingsService] load error: $error');
    }
  }
}
