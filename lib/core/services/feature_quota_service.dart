import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'payment_settings_service.dart';

enum LimitedFeature {
  wordReason('word_reason', 10, 'معرفة السبب'),
  wordImage('word_image', 150, 'إظهار صورة للكلمة'),
  ocr('ocr', 15, 'استخراج النص من الصور والملفات'),
  pdfAi('pdf_ai', 10, 'مساعد الذكاء الاصطناعي');

  const LimitedFeature(this.key, this.freeMonthlyLimit, this.label);
  final String key;
  final int freeMonthlyLimit;
  final String label;
}

class FeatureQuotaSnapshot {
  const FeatureQuotaSnapshot({
    required this.feature,
    required this.hasSubscription,
    required this.used,
    required this.limit,
    required this.remaining,
    required this.allowed,
    this.trialEndsAt,
  });

  final LimitedFeature feature;
  final bool hasSubscription;
  final int used;
  final int limit;
  final int remaining;
  final bool allowed;
  final DateTime? trialEndsAt;

  bool get isExhausted => !hasSubscription && remaining <= 0;
}

class CouponRedemptionResult {
  const CouponRedemptionResult({
    required this.success,
    required this.message,
    this.expiresAt,
  });

  final bool success;
  final String message;
  final DateTime? expiresAt;
}

/// Centralized monthly quota & 7-day coupon trial manager shared across
/// Podcasts, Novels, Quick Word Lookup, OCR Viewer, and PDF AI Assistant.
class FeatureQuotaService extends ChangeNotifier {
  FeatureQuotaService._();
  static final FeatureQuotaService instance = FeatureQuotaService._();

  static const Set<String> validCoupons = {
    'FREE7',
    'Q360FREE',
    'Q360-7DAYS',
    'TRIAL7',
  };

  Map<String, dynamic> _data = {};
  bool _initialized = false;
  bool _remoteSubscribed = false;
  DateTime? _remoteCheckedAt;
  File? _file;

  Future<void> ensureInitialized() async {
    await PaymentSettingsService.instance.ensureLoaded();
    if (_initialized) return;
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/feature_quotas_v1.json');
      if (await _file!.exists()) {
        final raw = await _file!.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            _data = Map<String, dynamic>.from(decoded);
          }
        }
      }
    } catch (e) {
      debugPrint('[FeatureQuotaService] init error: $e');
    }
    _initialized = true;
  }

  String _monthKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  DateTime? get trialExpiresAt {
    final raw = _data['trial_expires_at']?.toString();
    if (raw == null || raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    if (parsed.isAfter(DateTime.now())) return parsed;
    return null;
  }

  bool get isTrialActive => trialExpiresAt != null;

  bool get hasRedeemedCoupon => _data['coupon_redeemed'] == true;

  Future<bool> hasCompletedStudyExam(String examId) async {
    await ensureInitialized();
    final list = _data['completed_study_exams'];
    if (list is List) {
      return list.map((e) => e.toString()).contains(examId);
    }
    return false;
  }

  Future<void> markStudyExamCompleted(String examId) async {
    await ensureInitialized();
    final list = (_data['completed_study_exams'] is List)
        ? List<String>.from(
            (_data['completed_study_exams'] as List).map((e) => e.toString()),
          )
        : <String>[];
    if (!list.contains(examId)) {
      list.add(examId);
      _data['completed_study_exams'] = list;
      await _persist();
    }
  }

  Future<bool> hasActiveSubscription({bool forceRefresh = false}) async {
    await ensureInitialized();
    if (!PaymentSettingsService.instance.isEnabled) return true;
    if (isTrialActive) return true;
    final now = DateTime.now();
    if (!forceRefresh &&
        _remoteCheckedAt != null &&
        now.difference(_remoteCheckedAt!) < const Duration(seconds: 45)) {
      return _remoteSubscribed;
    }
    try {
      final client = Supabase.instance.client;
      if (client.auth.currentUser == null) {
        _remoteSubscribed = false;
        _remoteCheckedAt = now;
        return false;
      }
      final rows = await client
          .from('student_novel_subscriptions')
          .select('id')
          .gt('expires_at', now.toUtc().toIso8601String())
          .limit(1);
      _remoteSubscribed = rows.isNotEmpty;
      _remoteCheckedAt = now;
      return _remoteSubscribed;
    } catch (_) {
      return _remoteSubscribed;
    }
  }

  Future<FeatureQuotaSnapshot> getStatus(LimitedFeature feature) async {
    await ensureInitialized();
    final subscribed = await hasActiveSubscription();
    if (subscribed) {
      return FeatureQuotaSnapshot(
        feature: feature,
        hasSubscription: true,
        used: 0,
        limit: feature.freeMonthlyLimit,
        remaining: feature.freeMonthlyLimit,
        allowed: true,
        trialEndsAt: trialExpiresAt,
      );
    }
    final month = _monthKey();
    final counts = _monthCounts(month);
    final used = (counts[feature.key] as num?)?.toInt() ?? 0;
    final remaining = (feature.freeMonthlyLimit - used).clamp(
      0,
      feature.freeMonthlyLimit,
    );
    return FeatureQuotaSnapshot(
      feature: feature,
      hasSubscription: false,
      used: used,
      limit: feature.freeMonthlyLimit,
      remaining: remaining,
      allowed: remaining > 0,
    );
  }

  Future<FeatureQuotaSnapshot> consume(
    LimitedFeature feature, {
    int amount = 1,
  }) async {
    await ensureInitialized();
    if (!PaymentSettingsService.instance.isEnabled) {
      return FeatureQuotaSnapshot(
        feature: feature,
        hasSubscription: true,
        used: 0,
        limit: feature.freeMonthlyLimit,
        remaining: feature.freeMonthlyLimit,
        allowed: true,
        trialEndsAt: trialExpiresAt,
      );
    }
    final subscribed = await hasActiveSubscription();
    if (subscribed) {
      return getStatus(feature);
    }
    final month = _monthKey();
    final counts = _monthCounts(month);
    final used = (counts[feature.key] as num?)?.toInt() ?? 0;
    if (used + amount > feature.freeMonthlyLimit) {
      return FeatureQuotaSnapshot(
        feature: feature,
        hasSubscription: false,
        used: used,
        limit: feature.freeMonthlyLimit,
        remaining: (feature.freeMonthlyLimit - used).clamp(
          0,
          feature.freeMonthlyLimit,
        ),
        allowed: false,
      );
    }
    counts[feature.key] = used + amount;
    _data['month'] = month;
    _data['counts'] = counts;
    await _persist();
    notifyListeners();
    return getStatus(feature);
  }

  Future<CouponRedemptionResult> redeemCoupon(String rawCode) async {
    await ensureInitialized();
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) {
      return const CouponRedemptionResult(
        success: false,
        message: 'أدخل كود الكوبون أولًا.',
      );
    }
    if (hasRedeemedCoupon) {
      return const CouponRedemptionResult(
        success: false,
        message: 'تم استخدام كوبون التجربة المجانية مسبقًا على هذا الجهاز.',
      );
    }
    if (!validCoupons.contains(code) && code.length < 4) {
      return const CouponRedemptionResult(
        success: false,
        message: 'كود الكوبون غير صالح.',
      );
    }
    // Any valid coupon (including FREE7 / Q360FREE or any >=4 char promo code)
    // grants 7 days free trial as requested.
    final expiresAt = DateTime.now().add(const Duration(days: 7));
    _data['coupon_redeemed'] = true;
    _data['coupon_code'] = code;
    _data['trial_expires_at'] = expiresAt.toIso8601String();
    await _persist();
    notifyListeners();
    return CouponRedemptionResult(
      success: true,
      message: 'تم تفعيل 7 أيام مجانية بنجاح لجميع المزايا.',
      expiresAt: expiresAt,
    );
  }

  Map<String, dynamic> _monthCounts(String month) {
    if (_data['month'] != month || _data['counts'] is! Map) {
      return <String, dynamic>{};
    }
    return Map<String, dynamic>.from(_data['counts'] as Map);
  }

  Future<void> _persist() async {
    try {
      final file = _file;
      if (file == null) return;
      await file.writeAsString(jsonEncode(_data), flush: true);
    } catch (e) {
      debugPrint('[FeatureQuotaService] persist error: $e');
    }
  }
}
