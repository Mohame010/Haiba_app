import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/feature_quota_service.dart';

class OcrQuotaStatus {
  const OcrQuotaStatus({
    required this.allowed,
    required this.hasSubscription,
    required this.pagesUsed,
    required this.dailyLimit,
    required this.remaining,
    required this.unlimited,
  });

  final bool allowed;
  final bool hasSubscription;
  final int pagesUsed;
  final int? dailyLimit;
  final int? remaining;
  final bool unlimited;

  factory OcrQuotaStatus.fromMap(Map<String, dynamic> map) {
    int? parseNullableInt(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toInt();
      return int.tryParse(v.toString());
    }

    return OcrQuotaStatus(
      allowed: map['allowed'] != false,
      hasSubscription: map['has_subscription'] == true,
      pagesUsed: parseNullableInt(map['pages_used']) ?? 0,
      dailyLimit: parseNullableInt(map['daily_limit']),
      remaining: parseNullableInt(map['remaining']),
      unlimited: map['unlimited'] == true,
    );
  }
}

/// Manages the user's free daily OCR quota (images & scanned PDF pages)
/// synced with Supabase `get_ocr_quota_status` / `consume_ocr_quota` and
/// backed by a local daily fallback when offline.
class OcrQuotaService {
  OcrQuotaService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  static const int defaultFreeDailyLimit = 15;
  final SupabaseClient _client;

  Future<OcrQuotaStatus> getStatus() async {
    try {
      if (_client.auth.currentUser != null) {
        final res = await _client.rpc('get_ocr_quota_status');
        if (res is Map) {
          final status = OcrQuotaStatus.fromMap(Map<String, dynamic>.from(res));
          return OcrQuotaStatus(
            allowed: status.unlimited || (status.remaining ?? 0) > 0,
            hasSubscription: status.hasSubscription,
            pagesUsed: status.pagesUsed,
            dailyLimit: status.dailyLimit,
            remaining: status.remaining,
            unlimited: status.unlimited,
          );
        }
      }
    } catch (e) {
      debugPrint('[OcrQuotaService] RPC get_ocr_quota_status fallback: $e');
    }
    final local = await FeatureQuotaService.instance.getStatus(
      LimitedFeature.ocr,
    );
    return OcrQuotaStatus(
      allowed: local.allowed,
      hasSubscription: local.hasSubscription,
      pagesUsed: local.used,
      dailyLimit: local.limit,
      remaining: local.remaining,
      unlimited: local.hasSubscription,
    );
  }

  Future<OcrQuotaStatus> consumePages(int pages) async {
    if (pages < 1 || pages > 50) {
      throw ArgumentError.value(pages, 'pages', 'Must be between 1 and 50');
    }
    if (_client.auth.currentUser != null) {
      try {
        final res = await _client.rpc(
          'consume_ocr_quota',
          params: {'p_pages': pages},
        );
        return OcrQuotaStatus.fromMap(Map<String, dynamic>.from(res as Map));
      } catch (error) {
        debugPrint('[OcrQuotaService] consume_ocr_quota failed: $error');
        return const OcrQuotaStatus(
          allowed: false,
          hasSubscription: false,
          pagesUsed: 0,
          dailyLimit: 0,
          remaining: 0,
          unlimited: false,
        );
      }
    }
    final local = await FeatureQuotaService.instance.consume(
      LimitedFeature.ocr,
      amount: pages,
    );
    return OcrQuotaStatus(
      allowed: local.allowed,
      hasSubscription: local.hasSubscription,
      pagesUsed: local.used,
      dailyLimit: local.limit,
      remaining: local.remaining,
      unlimited: local.hasSubscription,
    );
  }

  Future<File> _localQuotaFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/ocr_daily_quota.json');
  }

  String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  Future<OcrQuotaStatus> _getLocalFallbackStatus() async {
    try {
      final file = await _localQuotaFile();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map && decoded['date'] == _todayKey()) {
          final used = (decoded['used'] as num?)?.toInt() ?? 0;
          final rem = (defaultFreeDailyLimit - used).clamp(
            0,
            defaultFreeDailyLimit,
          );
          return OcrQuotaStatus(
            allowed: rem > 0,
            hasSubscription: false,
            pagesUsed: used,
            dailyLimit: defaultFreeDailyLimit,
            remaining: rem,
            unlimited: false,
          );
        }
      }
    } catch (_) {}
    return const OcrQuotaStatus(
      allowed: true,
      hasSubscription: false,
      pagesUsed: 0,
      dailyLimit: defaultFreeDailyLimit,
      remaining: defaultFreeDailyLimit,
      unlimited: false,
    );
  }

  Future<OcrQuotaStatus> _consumeLocalFallback(int pages) async {
    final current = await _getLocalFallbackStatus();
    final allowed = (current.pagesUsed + pages) <= defaultFreeDailyLimit;
    final newUsed = allowed ? (current.pagesUsed + pages) : current.pagesUsed;
    if (allowed) {
      try {
        final file = await _localQuotaFile();
        await file.writeAsString(
          jsonEncode({'date': _todayKey(), 'used': newUsed}),
          flush: true,
        );
      } catch (_) {}
    }
    final rem = (defaultFreeDailyLimit - newUsed).clamp(
      0,
      defaultFreeDailyLimit,
    );
    return OcrQuotaStatus(
      allowed: allowed,
      hasSubscription: false,
      pagesUsed: newUsed,
      dailyLimit: defaultFreeDailyLimit,
      remaining: rem,
      unlimited: false,
    );
  }
}
