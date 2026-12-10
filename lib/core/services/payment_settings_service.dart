import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Central switch for subscription/payment UI and limits.
class PaymentSettingsService {
  PaymentSettingsService._();

  static final PaymentSettingsService instance = PaymentSettingsService._();
  static const key = 'payments_enabled';

  final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);
  Future<void>? _loadFuture;

  bool get isEnabled => enabled.value;

  Future<bool> ensureLoaded({bool forceRefresh = false}) {
    if (forceRefresh) _loadFuture = null;
    return (_loadFuture ??= _load()).then((_) => enabled.value);
  }

  Future<void> _load() async {
    try {
      final row = await Supabase.instance.client
          .from('app_settings')
          .select('value')
          .eq('key', key)
          .maybeSingle()
          .timeout(const Duration(seconds: 4));
      final value = row?['value'];
      if (value is Map && value['enabled'] is bool) {
        enabled.value = value['enabled'] as bool;
      } else if (value is bool) {
        enabled.value = value;
      }
    } catch (error) {
      debugPrint('[PaymentSettingsService] load error: $error');
    }
  }
}
